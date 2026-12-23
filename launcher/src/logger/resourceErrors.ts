// Yuklenemeyen dosyalar.
//
// Uc kaynak birlikte calisir, her biri farkli bir boslugu kapatir:
//   1. window 'error' (capture fazi): DOM'a bagli <img>/<script>/<link>/<audio>
//      elemanlarinin yukleme hatalari (bubble etmez, capture ile yakalanir).
//      Ag hatasi (status 0, CORS, DNS) dahil.
//   2. PerformanceObserver 'resource': DOM'a eklenmemis Image() ve CSS
//      kaynaklarindan 4xx/5xx donenler (responseStatus; Chromium 109+).
//      fetch/XHR burada atlanir; onlari Sentry httpClientIntegration raporluyor.
//   3. Pixi Assets yukleme hatalari: AssetLoader icinde logger.error ile
//      (bundle adi baglamiyla) raporlanir — bkz. engine/utils/AssetLoader.ts.

import * as Sentry from './sentryApi';
import { scrubUrl, urlPath } from './format';

const reported = new Set<string>();

function report(url: string, kind: string, status?: number): void {
    if (!url) return;
    const path = urlPath(url);
    const key = `${kind}|${path}`;
    if (reported.has(key)) return;
    reported.add(key);

    Sentry.captureMessage(`Resource failed to load: ${path}`, {
        level: 'error',
        fingerprint: ['resource-error', kind, path],
        tags: {
            'error.kind': 'resource',
            'resource.kind': kind,
            'resource.status': status !== undefined ? String(status) : 'network',
        },
        extra: { url: scrubUrl(url) },
    });
}

const SKIP_INITIATORS = new Set(['fetch', 'xmlhttprequest', 'beacon', 'navigation']);

let installed = false;

export function installResourceErrorTracking(): void {
    if (installed || typeof window === 'undefined') return;
    installed = true;

    window.addEventListener(
        'error',
        (ev: Event) => {
            const target = ev.target as (HTMLElement & { src?: string; href?: string; currentSrc?: string }) | null;
            if (!target || (target as unknown) === window || !(target instanceof HTMLElement)) return;
            const url = target.currentSrc || target.src || target.href || '';
            report(url, target.tagName.toLowerCase());
        },
        true,
    );

    if (typeof PerformanceObserver === 'undefined') return;
    try {
        const po = new PerformanceObserver((list) => {
            for (const entry of list.getEntries() as PerformanceResourceTiming[]) {
                const status = (entry as PerformanceResourceTiming & { responseStatus?: number }).responseStatus;
                if (typeof status !== 'number' || status < 400) continue;
                if (SKIP_INITIATORS.has(entry.initiatorType)) continue;
                report(entry.name, entry.initiatorType, status);
            }
        });
        po.observe({ type: 'resource', buffered: true });
    } catch {
        /* eski tarayici */
    }
}
