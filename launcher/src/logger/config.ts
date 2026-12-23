// Calisma zamani ayarlarinin cozumu.
//
// Oncelik sirasi (yukaridaki kazanir):
//   1. logger.init({...}) ile verilen deger
//   2. window.GAME_CONFIG (oyunu sunan sayfa enjekte eder; ayni build hem
//      stage hem prod'a gittigi icin ortam bilgisi BURADAN gelmeli)
//   3. Build-time env: VITE_GLITCHTIP_* (CI/CD variable; turbo.json'da tanimli)
//   4. Varsayilanlar

export interface LoggerInitOptions {
    /** package.json "name" (orn. "@slotclient/candy-rush"). */
    game?: string;
    /** package.json "version". */
    version?: string;
    /** GlitchTip DSN. Yoksa uzak raporlama kapali, logger sadece console'a yazar. */
    dsn?: string;
    /**
     * SDK tunnel adresi (ayni origin'de proxy yolu). null -> tunnel yok, DSN
     * host'una dogrudan gider (sadece WARP'li gelistirici makinesinde ise yarar).
     */
    tunnel?: string | null;
    environment?: string;
    /** Hata event'leri icin ornekleme orani (0..1). */
    sampleRate?: number;
    /** Gelistirme modunda (vite dev) da GlitchTip'e gonder. */
    enableInDev?: boolean;
    /**
     * true -> bu uygulama sayfanin sahibi (web-launcher): GlitchTip'i baslatir
     * ve kopruyu window.__RNG_LOGGER__ olarak yayinlar. Digerleri (oyun,
     * play-ui) kopruyu bulursa ona baglanir.
     */
    host?: boolean;
    /** Event'lerdeki "source" tag'i: game | launcher | ui ... Varsayilan "game". */
    source?: string;
}

export type RemoteLevel = 'info' | 'warn' | 'error';

export interface ResolvedLoggerConfig {
    enabled: boolean;
    /** true -> kendi istemcisi yok, host'un koprusunu kullaniyor. */
    bridged: boolean;
    host: boolean;
    source: string;
    /** Bu seviye ve ustu GlitchTip'e EVENT olarak gider; alti sadece breadcrumb. */
    remoteLevel: RemoteLevel;
    dsn?: string;
    tunnel?: string;
    environment: string;
    release?: string;
    game: string;
    version?: string;
    sampleRate: number;
}

/**
 * Oyun sayfasinin kendi domain'inde GlitchTip'e proxy'lenen onek.
 * Event'ler $CURRENT_DOMAIN/_e/api/<project>/envelope/?sentry_key=<key>
 * adresine POST edilir; nginx /_e/ altini oldugu gibi GlitchTip'e iletir.
 * Proje id ve key DSN'den gelir, nginx'te sabit deger tutulmaz.
 */
export const DEFAULT_TUNNEL_PREFIX = '/_e';

/** DSN'den (https://<key>@<host>/<project>) ayni-origin tunnel adresi uretir. */
export function tunnelFromDsn(dsn: string, prefix = DEFAULT_TUNNEL_PREFIX): string | null {
    try {
        const u = new URL(dsn);
        const project = u.pathname.replace(/^\/+|\/+$/g, '').split('/').pop();
        if (!u.username || !project) return null;
        const origin = typeof location !== 'undefined' ? location.origin : '';
        return `${origin}${prefix}/api/${project}/envelope/?sentry_key=${encodeURIComponent(u.username)}&sentry_version=7`;
    } catch {
        return null;
    }
}

interface RuntimeLogsConfig {
    BASE_URL?: string;
    IS_PRODUCTION?: boolean;
    ENVIRONMENT?: string;
    /** web-launcher'in yazdigi ortam adi (VITE_ENV). */
    ENV?: string;
    GLITCHTIP_DSN?: string;
    GLITCHTIP_TUNNEL?: string | null;
    GLITCHTIP_ENABLED?: boolean;
    /** Ortam varsayilanini ezer: "info" | "warn" | "error". */
    GLITCHTIP_LEVEL?: RemoteLevel;
}

/**
 * Ortama gore GlitchTip'e event olarak gidecek en dusuk seviye.
 *   development (local) -> GlitchTip'e gitmez, her sey console'a
 *   prestage            -> warning ve ustu
 *   stage               -> warning ve ustu
 *   production          -> sadece error
 * Taninmayan ortam (non-production vb.) stage gibi davranir.
 */
export function remoteLevelFor(environment: string): RemoteLevel {
    switch (environment) {
        case 'production':
            return 'error';
        default:
            return 'warn';
    }
}

function runtimeConfig(): RuntimeLogsConfig {
    if (typeof window === 'undefined') return {};
    return ((window as any).GAME_CONFIG ?? {}) as RuntimeLogsConfig;
}

function viteEnv(): Record<string, any> {
    try {
        return (import.meta as any).env ?? {};
    } catch {
        return {};
    }
}

function hostOf(url?: string): string {
    if (!url) return '';
    try {
        return new URL(url).hostname;
    } catch {
        return '';
    }
}

/** Farkli yazimlari tek ada indirger (prod -> production, staging -> stage ...). */
export function normalizeEnvironment(value: string | undefined): string | undefined {
    if (!value) return undefined;
    const v = String(value).trim().toLowerCase();
    if (!v) return undefined;
    if (v === 'prod' || v === 'production' || v === 'live') return 'production';
    if (v === 'prestage' || v === 'pre-stage' || v === 'preprod') return 'prestage';
    if (v === 'stage' || v === 'staging' || v === 'stg') return 'stage';
    if (v === 'dev' || v === 'development' || v === 'local') return 'development';
    return v;
}

export function detectEnvironment(rt: RuntimeLogsConfig, env: Record<string, any>): string {
    const explicit = normalizeEnvironment(rt.ENVIRONMENT) ?? normalizeEnvironment(rt.ENV);
    if (explicit) return explicit;
    if (env.DEV) return 'development';
    const hosts = `${hostOf(rt.BASE_URL)} ${typeof location !== 'undefined' ? location.hostname : ''}`.toLowerCase();
    if (/prestage|pregs/.test(hosts)) return 'prestage';
    if (/(^|[\s.-])(stage|stgs|stg)([.-]|\s|$)/.test(hosts)) return 'stage';
    if (rt.IS_PRODUCTION === false) return 'non-production';
    return 'production';
}

function gameSlugFromUrl(): string | undefined {
    if (typeof location === 'undefined') return undefined;
    return new URLSearchParams(location.search).get('game') ?? undefined;
}

export function resolveConfig(opts: LoggerInitOptions): ResolvedLoggerConfig {
    const rt = runtimeConfig();
    const env = viteEnv();

    const game = (opts.game ?? gameSlugFromUrl() ?? 'unknown').replace(/^@slotclient\//, '');
    // CI build'i VITE_GAME_VERSION verir (git tag'inden; stage'de package.json bayat
    // kalabildigi icin tek dogru kaynak o). Local'de package.json'a duser.
    const version: string | undefined = env.VITE_GAME_VERSION || opts.version;
    const dsn: string | undefined = opts.dsn ?? rt.GLITCHTIP_DSN ?? env.VITE_GLITCHTIP_DSN ?? undefined;

    const isDev = Boolean(env.DEV);
    const enableInDev = opts.enableInDev ?? String(env.VITE_GLITCHTIP_DEV ?? '') === 'true';

    let tunnel: string | null | undefined =
        opts.tunnel !== undefined ? opts.tunnel
            : rt.GLITCHTIP_TUNNEL !== undefined ? rt.GLITCHTIP_TUNNEL
                : env.VITE_GLITCHTIP_TUNNEL !== undefined ? env.VITE_GLITCHTIP_TUNNEL
                    : isDev ? null // vite dev server'da proxy yolu yok; WARP ile dogrudan
                        : dsn ? tunnelFromDsn(dsn) : null;
    if (tunnel === '' || tunnel === 'none') tunnel = null;

    const enabled =
        Boolean(dsn) &&
        rt.GLITCHTIP_ENABLED !== false &&
        (!isDev || enableInDev);

    const environment = opts.environment ?? detectEnvironment(rt, env);
    const levelOverride = rt.GLITCHTIP_LEVEL ?? env.VITE_GLITCHTIP_LEVEL;
    const remoteLevel: RemoteLevel =
        levelOverride === 'info' || levelOverride === 'warn' || levelOverride === 'error'
            ? levelOverride
            : remoteLevelFor(environment);

    return {
        enabled,
        bridged: false,
        host: Boolean(opts.host),
        source: opts.source ?? 'game',
        remoteLevel,
        dsn,
        tunnel: tunnel ?? undefined,
        environment,
        release: version ? `${game}@${version}` : undefined,
        game,
        version,
        sampleRate: opts.sampleRate ?? 1,
    };
}

/** ?debug=1 ya da localStorage "slotclient:debug" = "1" -> tum loglar console'a. */
export function debugFlagEnabled(): boolean {
    try {
        if (typeof location !== 'undefined') {
            const v = new URLSearchParams(location.search).get('debug');
            if (v === '1' || v === 'true') return true;
        }
        if (typeof localStorage !== 'undefined' && localStorage.getItem('slotclient:debug') === '1') return true;
    } catch {
        /* localStorage erisimi engellenmis olabilir (3rd-party iframe) */
    }
    return false;
}

export function isDevBuild(): boolean {
    return Boolean(viteEnv().DEV);
}
