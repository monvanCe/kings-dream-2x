// Merkezi logger. Oyunlardaki ve paketlerdeki tum loglar buradan gecer.
//
// Ortam       | console                 | GlitchTip'e EVENT giden
// ------------|-------------------------|-------------------------
// local (dev) | tum seviyeler (debug+)  | hicbiri (GlitchTip kapali)
// prestage    | kapali (?debug=1 ile acilir) | warn, error
// stage       | kapali (?debug=1 ile acilir) | warn, error
// production  | kapali, ACILAMAZ             | sadece error
//
// Esigin altindaki loglar breadcrumb olarak tutulur; ayri gonderilmez, yalnizca
// bir event olustugunda "oncesinde ne oldu" listesi (son 40 kayit, satir basina
// 200 karakter) olarak o event'e eklenir. debug seviyesi breadcrumb'a da
// girmez; sadece prestage/stage'de ?debug=1 acikken tutulur. Esik GAME_CONFIG.GLITCHTIP_LEVEL
// ya da VITE_GLITCHTIP_LEVEL ile ezilebilir.

import { attachRenderer as attachGpu, PixiAppLike } from './gpu';
import { debugFlagEnabled, isDevBuild, LoggerInitOptions, resolveConfig, ResolvedLoggerConfig } from './config';
import { findError, firstText, formatArgs, normalizeForFingerprint, truncate } from './format';
import { installResourceErrorTracking } from './resourceErrors';
import { exposeBridge, getBridge } from './bridge';
import { BREADCRUMB_MAX_LENGTH, initSentry, isSentryActive, markBridged } from './sentry';
import * as Sentry from './sentryApi';
import { getSdkBackend, useBackend } from './sentryApi';

export type LogLevel = 'debug' | 'info' | 'warn' | 'error';
export type ConsoleLevel = LogLevel | 'silent';

const LEVEL_ORDER: Record<ConsoleLevel, number> = { debug: 10, info: 20, warn: 30, error: 40, silent: 100 };

// Sentry.init console'u sarmalar (breadcrumb + captureConsole icin). Logger'in
// kendi ciktisi o sarmalayiciya girmesin diye ham fonksiyonlar modul yuklenirken
// saklaniyor; aksi halde her logger.error iki kez event olurdu.
const nativeConsole = {
    debug: console.debug.bind(console),
    log: console.log.bind(console),
    warn: console.warn.bind(console),
    error: console.error.bind(console),
};

const CONSOLE_STYLE: Record<LogLevel, string> = {
    debug: 'color: gray;',
    info: 'color: orange;',
    warn: 'color: #d9a400;',
    error: 'color: red;',
};

const SENTRY_LEVEL = { debug: 'debug', info: 'info', warn: 'warning', error: 'error' } as const;

/**
 * Canli ortamda console'un acilabildigi (?debug=1, localStorage,
 * debug.setActive, setConsoleLevel) ortamlar. Production ve taninmayan her
 * ortamda console KAPALI ve acilamaz.
 */
const DEBUGGABLE_ENVIRONMENTS = new Set(['prestage', 'stage']);

/** environment undefined = logger.init henuz cagrilmadi -> guvenli taraf: kapali. */
function consoleUnlockable(environment: string | undefined): boolean {
    if (isDevBuild()) return true;
    return environment !== undefined && DEBUGGABLE_ENVIRONMENTS.has(environment);
}

function defaultConsoleLevel(environment: string | undefined): ConsoleLevel {
    if (isDevBuild()) return 'debug';
    return consoleUnlockable(environment) && debugFlagEnabled() ? 'debug' : 'silent';
}

const state = {
    consoleLevel: defaultConsoleLevel(undefined),
    config: undefined as ResolvedLoggerConfig | undefined,
};

export class Logger {
    constructor(private readonly prefix?: string) {}

    /**
     * GlitchTip'i baslatir; main'de, her seyden once bir kez cagrilir.
     *
     *  - Sayfada host koprusu (web-launcher) varsa kendi istemcisini BASLATMAZ,
     *    kopruye baglanir: ortam ve esik host'tan gelir, global handler'lar ve
     *    kaynak hatasi takibi host'ta zaten kurulu.
     *  - options.host=true ise (launcher) istemciyi baslatir ve kopruyu yayinlar.
     *  - Ikisi de degilse (oyun tek basina acildi) kendi istemcisiyle calisir.
     */
    public init(options: LoggerInitOptions = {}): ResolvedLoggerConfig {
        if (state.config) return state.config;
        const bridge = options.host ? undefined : getBridge();

        let cfg: ResolvedLoggerConfig;
        if (bridge) {
            cfg = {
                ...resolveConfig({ ...options, environment: bridge.environment }),
                enabled: true,
                bridged: true,
                remoteLevel: bridge.remoteLevel,
            };
            useBackend(bridge);
            markBridged();
        } else {
            cfg = resolveConfig(options);
            if (cfg.enabled) {
                initSentry(cfg);
                installResourceErrorTracking();
                if (cfg.host) {
                    exposeBridge({
                        ...getSdkBackend(),
                        v: 1,
                        owner: cfg.game,
                        environment: cfg.environment,
                        remoteLevel: cfg.remoteLevel,
                    });
                }
            }
        }
        state.config = cfg;
        state.consoleLevel = defaultConsoleLevel(cfg.environment);

        if (cfg.enabled) {
            // Oyun "game"/"game.version"; digerleri kendi adiyla (launcher, launcher.version ...).
            // release alani GlitchTip listesinde/filtrelerinde gorunmuyor; surum ayrica tag olarak da gider.
            const key = cfg.source === 'game' ? 'game' : cfg.source;
            Sentry.setTag(key, cfg.game);
            if (cfg.version) Sentry.setTag(`${key}.version`, cfg.version);
            Sentry.setContext(key, { name: cfg.game, version: cfg.version, release: cfg.release });
            if (cfg.source === 'game') {
                const slug = typeof location !== 'undefined' ? new URLSearchParams(location.search).get('game') : null;
                if (slug) Sentry.setTag('game.slug', slug);
            }
            try {
                const device = localStorage.getItem('__DEVICE_TYPE__');
                if (device) Sentry.setTag('device.type', device);
            } catch {
                /* noop */
            }
        }
        if (state.consoleLevel !== 'silent') {
            const mode = !cfg.enabled ? 'off' : cfg.bridged ? `bridge(${bridge?.owner})` : cfg.host ? 'host' : 'on';
            nativeConsole.log(
                `%c[logger] ${cfg.game}${cfg.version ? `@${cfg.version}` : ''} env=${cfg.environment} glitchtip=${mode}${cfg.enabled ? ` (${cfg.remoteLevel}+)` : ''}`,
                'color: gray;',
            );
        }
        return cfg;
    }

    /** Pixi Application'i baglar: GPU bilgisi + context lost / device lost izleme. */
    public attachRenderer(app: PixiAppLike): void {
        if (!isSentryActive()) return;
        try {
            attachGpu(app);
        } catch (e) {
            nativeConsole.warn('[logger] attachRenderer failed', e);
        }
    }

    /** Onekli alt logger: logger.scope('AssetLoader').warn(...) -> "[AssetLoader] ..." */
    public scope(prefix: string): Logger {
        return new Logger(this.prefix ? `${this.prefix}:${prefix}` : prefix);
    }

    public debug(...args: unknown[]): void {
        this.emit('debug', args);
    }

    /** console.log karsiligi (info seviyesi). */
    public log(...args: unknown[]): void {
        this.emit('info', args);
    }

    public info(...args: unknown[]): void {
        this.emit('info', args);
    }

    public warn(...args: unknown[]): void {
        this.emit('warn', args);
    }

    public error(...args: unknown[]): void {
        this.emit('error', args);
    }

    /**
     * Beklenen ama izlenmesi gereken durumlar icin (orn. socket hata kodlari):
     * console'a warn yazar ve GlitchTip'e warning seviyesinde event gonderir.
     * fingerprintKey ayni olan event'ler tek grupta toplanir.
     */
    public report(message: string, fingerprintKey: string, extra?: Record<string, unknown>): void {
        this.writeConsole('warn', [message, ...(extra ? [extra] : [])]);
        if (!isSentryActive()) return;
        Sentry.captureMessage(this.prefix ? `[${this.prefix}] ${message}` : message, {
            level: 'warning',
            fingerprint: ['report', this.prefix ?? '', fingerprintKey],
            tags: this.tags(),
            extra,
        });
    }

    /** Dogrudan exception gonderimi (catch bloklari icin). */
    public captureException(error: unknown, extra?: Record<string, unknown>): void {
        this.writeConsole('error', [error, ...(extra ? [extra] : [])]);
        if (!isSentryActive()) return;
        Sentry.captureException(error, {
            tags: this.tags(),
            extra,
        });
    }

    /**
     * Oyuncu kimligi. Sonraki tum event'lere "user.id" olarak eklenir.
     * Oyuncu id'si + IP (sunucu tarafinda); isim ve session token gonderilmez.
     */
    public setUser(id: string | number | undefined | null): void {
        if (!isSentryActive()) return;
        // ip_address "{{auto}}": IP'yi GlitchTip istegin geldigi adresten (tunnel'in
        // X-Forwarded-For'u) cikarir. Isim ve session token gonderilmez.
        Sentry.setUser(id === undefined || id === null || id === '' ? null : { id: String(id), ip_address: '{{auto}}' });
    }

    /**
     * Su anki/son tur. Sonraki tum event'lere "round.id" tag'i + "round"
     * context'i eklenir; her yeni tur bir breadcrumb birakir, boylece hatadan
     * once hangi turlarin oynandigi da gorunur.
     */
    public setRound(roundId: string | number | undefined | null, action?: string): void {
        if (!isSentryActive() || roundId === undefined || roundId === null || roundId === '') return;
        const id = String(roundId);
        Sentry.setTag('round.id', id);
        if (action) Sentry.setTag('round.action', action);
        Sentry.setContext('round', { id, action });
        Sentry.addBreadcrumb({ category: 'round', level: 'info', message: `${action ?? 'round'} ${id}` });
    }

    public setTag(key: string, value: string | number | boolean | undefined): void {
        if (isSentryActive()) Sentry.setTag(key, value as any);
    }

    public setContext(name: string, context: Record<string, unknown> | null): void {
        if (isSentryActive()) Sentry.setContext(name, context);
    }

    /** debug.setActive(true) karsiligi. */
    /** Production'da (ve init oncesi canli build'de) etkisizdir. */
    public setConsoleLevel(level: ConsoleLevel): void {
        if (!consoleUnlockable(state.config?.environment)) return;
        state.consoleLevel = level;
    }

    public resetConsoleLevel(): void {
        state.consoleLevel = defaultConsoleLevel(state.config?.environment);
    }

    public get config(): ResolvedLoggerConfig | undefined {
        return state.config;
    }

    // ---------------------------------------------------------------------

    /** Bu logger'in yakaladigi event'lerin tag'leri: hangi uygulamadan, hangi modulden. */
    private tags(): Record<string, string> {
        const t: Record<string, string> = { source: state.config?.source ?? 'game' };
        if (this.prefix) t.logger = this.prefix;
        return t;
    }

    private writeConsole(level: LogLevel, args: readonly unknown[]): void {
        if (LEVEL_ORDER[level] < LEVEL_ORDER[state.consoleLevel]) return;
        const fn = level === 'info' ? nativeConsole.log : nativeConsole[level];
        const tag = `${this.prefix ? `[${this.prefix}] ` : ''}[${level.toUpperCase()}]`;
        fn(`%c${tag}`, CONSOLE_STYLE[level], ...args);
    }

    private emit(level: LogLevel, args: unknown[]): void {
        this.writeConsole(level, args);
        if (!isSentryActive()) return;

        const remoteLevel = state.config?.remoteLevel ?? 'error';
        const category = this.prefix ? `log.${this.prefix}` : 'log';

        if (LEVEL_ORDER[level] < LEVEL_ORDER[remoteLevel]) {
            // debug seviyesi (eski debug.log, spin basina onlarca satir) breadcrumb'i
            // bogmasin: sadece prestage/stage'de ?debug=1 acikken tutulur.
            if (level === 'debug' && state.consoleLevel !== 'debug') return;
            const crumb = truncate(formatArgs(args, level === 'debug'), BREADCRUMB_MAX_LENGTH);
            Sentry.addBreadcrumb({ category, level: SENTRY_LEVEL[level], message: crumb });
            return;
        }

        const message = formatArgs(args);

        const sentryLevel = SENTRY_LEVEL[level];
        const tags = this.tags();
        const err = findError(args);
        if (err) {
            Sentry.captureException(err, { level: sentryLevel, tags, extra: { logMessage: message } });
        } else {
            Sentry.captureMessage(this.prefix ? `[${this.prefix}] ${message}` : message, {
                level: sentryLevel,
                tags,
                fingerprint: ['log', level, this.prefix ?? '', normalizeForFingerprint(firstText(args))],
            });
        }
    }
}

export const logger = new Logger();
