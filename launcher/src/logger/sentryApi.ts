// Logger'in kullandigi Sentry API'si, degistirilebilir bir "backend" uzerinden.
//
//  - Normalde backend bu bundle'daki SDK'dir.
//  - Sayfada bir host logger (web-launcher) varsa backend onun window
//    uzerinden paylastigi kopruye (bridge) cevrilir: tum event'ler tek
//    istemciden, ortak scope ile (kullanici, tur, breadcrumb) gider.
//
// Namespace yeniden export edilmiyor ki bundler kullanilmayan SDK parcalarini
// atabilsin (tree-shaking).

import {
    addBreadcrumb as sdkAddBreadcrumb,
    addEventProcessor as sdkAddEventProcessor,
    captureException as sdkCaptureException,
    captureMessage as sdkCaptureMessage,
    setContext as sdkSetContext,
    setTag as sdkSetTag,
    setUser as sdkSetUser,
} from '@sentry/browser';

export interface LoggerBackend {
    addBreadcrumb: typeof sdkAddBreadcrumb;
    addEventProcessor: typeof sdkAddEventProcessor;
    captureException: typeof sdkCaptureException;
    captureMessage: typeof sdkCaptureMessage;
    setContext: typeof sdkSetContext;
    setTag: typeof sdkSetTag;
    setUser: typeof sdkSetUser;
}

const sdkBackend: LoggerBackend = {
    addBreadcrumb: sdkAddBreadcrumb,
    addEventProcessor: sdkAddEventProcessor,
    captureException: sdkCaptureException,
    captureMessage: sdkCaptureMessage,
    setContext: sdkSetContext,
    setTag: sdkSetTag,
    setUser: sdkSetUser,
};

let backend: LoggerBackend = sdkBackend;

export function useBackend(next: LoggerBackend): void {
    backend = next;
}

export function getSdkBackend(): LoggerBackend {
    return sdkBackend;
}

export const addBreadcrumb: LoggerBackend['addBreadcrumb'] = (...a) => backend.addBreadcrumb(...a);
export const addEventProcessor: LoggerBackend['addEventProcessor'] = (...a) => backend.addEventProcessor(...a);
export const captureException: LoggerBackend['captureException'] = (...a) => backend.captureException(...a);
export const captureMessage: LoggerBackend['captureMessage'] = (...a) => backend.captureMessage(...a);
export const setContext: LoggerBackend['setContext'] = (...a) => backend.setContext(...a);
export const setTag: LoggerBackend['setTag'] = (...a) => backend.setTag(...a);
export const setUser: LoggerBackend['setUser'] = (...a) => backend.setUser(...a);
