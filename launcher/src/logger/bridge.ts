// Ayni sayfadaki uygulamalar arasinda tek GlitchTip istemcisi.
//
// web-launcher sayfanin sahibi: oyunun ve play-ui'nin index.js'lerini ayni
// sayfaya <script> olarak ekliyor. Her biri kendi Sentry'sini baslatsaydi
// her yakalanmamis hata 3 kez gider, kullanici/tur/breadcrumb ucE bolunurdu.
//
// Bu yuzden: launcher logger'i `host: true` ile baslatir ve kopruyu
// window.__RNG_LOGGER__ olarak yayinlar. Oyun ve play-ui init'te kopruyu
// bulursa kendi istemcisini baslatmaz, ona baglanir. Kopru yoksa (eski
// launcher, oyun tek basina acildi) kendi istemcisiyle calismaya devam eder.
//
// Sozlesme (v1) degisirse `v` artirilir; eski surumu tanimayan istemci
// kopruyu yok sayip kendi basina calisir.

import type { RemoteLevel } from './config';
import type { LoggerBackend } from './sentryApi';

export const BRIDGE_KEY = '__RNG_LOGGER__';

export interface LoggerBridge extends LoggerBackend {
    v: 1;
    /** Kopruyu yayinlayan uygulama (orn. "wrapper"). */
    owner: string;
    environment: string;
    /** Host'un esigi; istemciler de ayni esigi kullanir. */
    remoteLevel: RemoteLevel;
}

export function getBridge(): LoggerBridge | undefined {
    if (typeof window === 'undefined') return undefined;
    const b = (window as any)[BRIDGE_KEY];
    return b && b.v === 1 && typeof b.captureException === 'function' ? (b as LoggerBridge) : undefined;
}

export function exposeBridge(bridge: LoggerBridge): void {
    if (typeof window === 'undefined' || getBridge()) return;
    try {
        Object.defineProperty(window, BRIDGE_KEY, {
            value: Object.freeze({ ...bridge }),
            writable: false,
            configurable: false,
            enumerable: false,
        });
    } catch {
        /* noop */
    }
}
