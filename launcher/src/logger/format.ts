// Log argumanlarini mesaja cevirme ve hassas veri temizleme yardimcilari.
// Hepsi saf fonksiyon; Sentry'ye bagimli degil.

const MAX_MESSAGE_LENGTH = 1000;
const MAX_JSON_LENGTH = 400;

/** URL'lerde ve metinlerde maskelenecek query parametreleri. */
const SENSITIVE_PARAMS = ['session', 'sessionid', 'token', 'access_token', 'auth', 'sentry_key', 'key', 'password'];
const SENSITIVE_PARAM_RE = new RegExp(`([?&#](?:${SENSITIVE_PARAMS.join('|')})=)[^&#\\s"']+`, 'gi');

// JSON icinde: "session":"abc" / "token": "abc"
const SENSITIVE_JSON_RE = new RegExp(`("(?:${SENSITIVE_PARAMS.join('|')})"\\s*:\\s*)"[^"]*"`, 'gi');

export function scrubText(text: string): string {
    return text.replace(SENSITIVE_PARAM_RE, '$1[Filtered]').replace(SENSITIVE_JSON_RE, '$1"[Filtered]"');
}

export function scrubUrl(url: string): string {
    return scrubText(url);
}

/** Gruplama icin: query'siz yol. */
export function urlPath(url: string): string {
    try {
        const u = new URL(url, typeof location !== 'undefined' ? location.href : undefined);
        return `${u.host}${u.pathname}`;
    } catch {
        return url.split(/[?#]/)[0];
    }
}

export function truncate(text: string, max = MAX_MESSAGE_LENGTH): string {
    return text.length > max ? `${text.slice(0, max)}…` : text;
}

export function isErrorLike(value: unknown): value is Error {
    if (value instanceof Error) return true;
    return (
        typeof value === 'object' &&
        value !== null &&
        typeof (value as Error).message === 'string' &&
        typeof (value as Error).stack === 'string'
    );
}

export function findError(args: readonly unknown[]): Error | undefined {
    for (const a of args) if (isErrorLike(a)) return a;
    return undefined;
}

function safeJson(value: unknown): string {
    try {
        const seen = new WeakSet<object>();
        const json = JSON.stringify(value, (key, v) => {
            if (typeof v === 'object' && v !== null) {
                if (seen.has(v)) return '[Circular]';
                seen.add(v);
                // Ic ice Pixi/DOM nesneleri devasa; ismini yazmak yeterli.
                const ctor = (v as object).constructor?.name;
                if (key !== '' && ctor && ctor !== 'Object' && ctor !== 'Array') return `[${ctor}]`;
            }
            if (typeof v === 'bigint') return v.toString();
            return v;
        });
        return truncate(json ?? String(value), MAX_JSON_LENGTH);
    } catch {
        return '[Unserializable]';
    }
}

/**
 * Argumanlari tek satir mesaja cevirir.
 * cheap=true iken nesneler serialize edilmez (debug seviyesi sicak yollarda
 * cagriliyor; her karede JSON.stringify yapmak FPS'e dokunur).
 */
export function formatArgs(args: readonly unknown[], cheap = false): string {
    const parts: string[] = [];
    for (const a of args) {
        if (typeof a === 'string') {
            // console'daki %c stil yer tutucularini at
            parts.push(a.replace(/%c/g, ''));
        } else if (a === null || a === undefined || typeof a === 'number' || typeof a === 'boolean') {
            parts.push(String(a));
        } else if (isErrorLike(a)) {
            parts.push(`${a.name}: ${a.message}`);
        } else if (cheap) {
            parts.push(Array.isArray(a) ? `[Array(${a.length})]` : `[${(a as object).constructor?.name ?? 'Object'}]`);
        } else {
            parts.push(safeJson(a));
        }
    }
    return truncate(scrubText(parts.join(' ').trim()));
}

/**
 * Ayni hata sablonunun degisen sayilarla ayri gruplara bolunmemesi icin
 * ("Player not found: 123" / "...: 456" -> tek grup).
 */
export function normalizeForFingerprint(text: string): string {
    return text
        .replace(/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/gi, '<uuid>')
        .replace(/\b[0-9a-f]{16,}\b/gi, '<hex>')
        .replace(/\d+(\.\d+)?/g, '<n>')
        .slice(0, 200);
}

/** Fingerprint icin ilk anlamli metin argumani. */
export function firstText(args: readonly unknown[]): string {
    for (const a of args) if (typeof a === 'string' && a.trim()) return a.replace(/%c/g, '').trim();
    const err = findError(args);
    return err ? err.message : '';
}
