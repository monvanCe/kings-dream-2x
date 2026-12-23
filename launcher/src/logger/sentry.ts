// GlitchTip istemcisi (Sentry Browser SDK v8 — GlitchTip Sentry protokolunu konusur).
//
// v8 secildi: repo TypeScript 4.9.5 kullaniyor; v9+ resmi olarak TS 5 istiyor.

import {
    browserApiErrorsIntegration,
    captureConsoleIntegration,
    httpClientIntegration,
    init,
} from '@sentry/browser';
import type { Breadcrumb, ErrorEvent, Event, EventHint } from '@sentry/browser';
import type { ResolvedLoggerConfig } from './config';
import { scrubText, scrubUrl, truncate } from './format';

/** Event basina breadcrumb sayisi ve satir uzunlugu. */
export const MAX_BREADCRUMBS = 40;
export const BREADCRUMB_MAX_LENGTH = 200;

/** Ayni event bir sayfa oturumunda en fazla bu kadar gonderilir. */
const PER_KEY_LIMIT = 5;
/**
 * Seviye basina sayfa oturumu butcesi. Ayri tutuluyor ki prestage'deki info
 * event'leri butceyi bitirip asil hatalarin gonderilmesini engellemesin.
 */
const LEVEL_BUDGET: Record<'error' | 'warning' | 'info', number> = { error: 60, warning: 30, info: 50 };

/** Event seviyesi siralamasi; esigin altindakiler beforeSend'de dusurulur. */
const SEVERITY_ORDER: Record<string, number> = { debug: 10, log: 20, info: 20, warning: 30, error: 40, fatal: 50 };
const REMOTE_LEVEL_ORDER = { info: 20, warn: 30, error: 40 } as const;

const sentCounts = new Map<string, number>();
const levelSent = { error: 0, warning: 0, info: 0 };
let minSeverity: number = REMOTE_LEVEL_ORDER.error;

function budgetBucket(event: Event): keyof typeof levelSent {
    const o = SEVERITY_ORDER[event.level ?? 'error'] ?? 40;
    return o >= 40 ? 'error' : o >= 30 ? 'warning' : 'info';
}

function eventKey(event: Event): string {
    if (event.fingerprint?.length) return event.fingerprint.join('|');
    const ex = event.exception?.values?.[0];
    if (ex) return `${ex.type ?? ''}:${ex.value ?? ''}`;
    return event.message ?? 'unknown';
}

function filterAndLimit(event: ErrorEvent): ErrorEvent | null {
    // Ortam esigi: SDK'nin kendi yakaladiklari dahil her event buradan gecer.
    if ((SEVERITY_ORDER[event.level ?? 'error'] ?? 40) < minSeverity) return null;
    const bucket = budgetBucket(event);
    if (levelSent[bucket] >= LEVEL_BUDGET[bucket]) return null;
    const key = eventKey(event);
    const n = sentCounts.get(key) ?? 0;
    if (n >= PER_KEY_LIMIT) return null;
    sentCounts.set(key, n + 1);
    levelSent[bucket]++;
    return event;
}

function scrubEvent(event: ErrorEvent): ErrorEvent {
    if (event.message) event.message = scrubText(event.message);
    if (event.request) {
        if (event.request.url) event.request.url = scrubUrl(event.request.url);
        if (typeof event.request.query_string === 'string') {
            event.request.query_string = scrubText(`?${event.request.query_string}`).slice(1);
        }
        delete event.request.cookies;
    }
    for (const ex of event.exception?.values ?? []) {
        if (ex.value) ex.value = scrubText(ex.value);
    }
    for (const b of event.breadcrumbs ?? []) scrubBreadcrumbInPlace(b);
    return event;
}

function scrubBreadcrumbInPlace(b: Breadcrumb): void {
    if (b.message) b.message = scrubText(b.message);
    if (b.data) {
        for (const k of ['url', 'from', 'to']) {
            const v = (b.data as Record<string, unknown>)[k];
            if (typeof v === 'string') (b.data as Record<string, unknown>)[k] = scrubUrl(v);
        }
    }
}

const DROPPED_INTEGRATIONS = new Set([
    // Oturum (release health) verisi GlitchTip'te kullanilmiyor; trafik yaratmasin.
    'BrowserSession',
    // Asagida requestAnimationFrame sarmalamasi kapali haliyle yeniden ekleniyor.
    'BrowserApiErrors',
]);

let active = false;

export function isSentryActive(): boolean {
    return active;
}

/** Kendi istemcisi yok; host'un koprusu uzerinden calisiyor. */
export function markBridged(): void {
    active = true;
}

export function initSentry(cfg: ResolvedLoggerConfig): void {
    if (active || !cfg.enabled || !cfg.dsn) return;
    minSeverity = REMOTE_LEVEL_ORDER[cfg.remoteLevel];

    init({
        dsn: cfg.dsn,
        tunnel: cfg.tunnel,
        environment: cfg.environment,
        release: cfg.release,
        sampleRate: cfg.sampleRate,
        tracesSampleRate: 0,
        sendDefaultPii: false,
        maxBreadcrumbs: MAX_BREADCRUMBS,
        // Error nesnesi olmayan event'lere (logger.error("mesaj"), report) de stack ekle.
        attachStacktrace: true,
        normalizeDepth: 4,
        integrations: (defaults) => [
            ...defaults.filter((i) => !DROPPED_INTEGRATIONS.has(i.name)),
            // Pixi ticker her karede rAF kullanir; her callback'i try/catch ile
            // sarmak gereksiz yuk. rAF icindeki hatalar zaten window.onerror'a duser.
            browserApiErrorsIntegration({ requestAnimationFrame: false }),
            // Ucuncu parti kutuphanelerin (pixi shader hatalari, spine, howler)
            // console.error cagrilari event olur. Bizim logger'imiz console'un
            // sarmalanmamis halini kullandigi icin cift kayit olusmaz.
            captureConsoleIntegration({ levels: ['error'] }),
            // fetch/XHR 4xx-5xx: pixi asset'leri (ktx2, json, atlas), howler sesleri, API.
            httpClientIntegration({ failedRequestStatusCodes: [[400, 599]] }),
        ],
        ignoreErrors: [
            /ResizeObserver loop/i,
            // Safari'de sekme arka plana gecince iptal edilen istekler
            /^AbortError/,
        ],
        denyUrls: [
            /^chrome-extension:\/\//i,
            /^moz-extension:\/\//i,
            /^safari(-web)?-extension:\/\//i,
            /extensions\//i,
        ],
        beforeSend: (event: ErrorEvent, _hint: EventHint) => filterAndLimit(scrubEvent(event)),
        beforeBreadcrumb: (b: Breadcrumb) => {
            // 3. parti console.log/info/debug gurultusu: sadece warn/error kalsin
            if (b.category === 'console' && b.level !== 'warning' && b.level !== 'error') return null;
            scrubBreadcrumbInPlace(b);
            if (b.message) b.message = truncate(b.message, BREADCRUMB_MAX_LENGTH);
            return b;
        },
    });

    active = true;
}

