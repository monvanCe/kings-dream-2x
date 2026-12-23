// Pixi v8 renderer'i icin GPU izleme.
//
//  - Cihazin GPU bilgisi (vendor/model, WebGL surumu, max texture, desteklenen
//    sikistirilmis texture formatlari — ktx2/basis transcode hedefi buna gore
//    secildigi icin onemli) her event'e context + tag olarak eklenir.
//  - WebGL: context lost / restored / creation error.
//  - WebGPU: device lost ve uncapturederror (validation, out-of-memory).
//  - Her event'e o anki renderer durumu eklenir (texture sayisi, cozunurluk,
//    context kayip mi).
//  - Pixi'nin shader derleme hatalari console.error ile yazilir; onlari
//    captureConsoleIntegration yakalar (bkz. sentry.ts).
//
// pixi.js'e tip bagimliligi yok; logger paketi pixi'siz de derlenebilsin diye
// renderer yapisal olarak okunuyor.

import * as Sentry from './sentryApi';
import { truncate } from './format';

export interface PixiAppLike {
    renderer: any;
    canvas?: HTMLCanvasElement;
}

const COMPRESSED_TEXTURE_EXTENSIONS = [
    'WEBGL_compressed_texture_astc',
    'WEBGL_compressed_texture_etc',
    'WEBGL_compressed_texture_etc1',
    'WEBGL_compressed_texture_s3tc',
    'WEBGL_compressed_texture_s3tc_srgb',
    'WEBGL_compressed_texture_pvrtc',
    'WEBKIT_WEBGL_compressed_texture_pvrtc',
    'EXT_texture_compression_bptc',
];

function collectWebGLInfo(gl: WebGLRenderingContext | WebGL2RenderingContext): Record<string, unknown> {
    const info: Record<string, unknown> = {};
    try {
        const dbg = gl.getExtension('WEBGL_debug_renderer_info');
        info.vendor = dbg ? gl.getParameter(dbg.UNMASKED_VENDOR_WEBGL) : gl.getParameter(gl.VENDOR);
        info.model = dbg ? gl.getParameter(dbg.UNMASKED_RENDERER_WEBGL) : gl.getParameter(gl.RENDERER);
        info.version = gl.getParameter(gl.VERSION);
        info.glsl = gl.getParameter(gl.SHADING_LANGUAGE_VERSION);
        info.maxTextureSize = gl.getParameter(gl.MAX_TEXTURE_SIZE);
        info.maxTextureUnits = gl.getParameter(gl.MAX_TEXTURE_IMAGE_UNITS);
        const exts = gl.getSupportedExtensions() ?? [];
        info.compressedFormats = COMPRESSED_TEXTURE_EXTENSIONS.filter((e) => exts.includes(e)).join(',') || 'none';
        const attrs = gl.getContextAttributes();
        if (attrs) {
            info.antialias = attrs.antialias;
            info.failIfMajorPerformanceCaveat = attrs.failIfMajorPerformanceCaveat;
        }
    } catch (e) {
        info.error = String(e);
    }
    return info;
}

function collectWebGPUInfo(gpu: any): Record<string, unknown> {
    const info: Record<string, unknown> = {};
    try {
        const a = gpu?.adapter?.info;
        if (a) {
            info.vendor = a.vendor;
            info.architecture = a.architecture;
            info.model = a.description || a.device;
        }
        const limits = gpu?.device?.limits;
        if (limits) info.maxTextureSize = limits.maxTextureDimension2D;
        const features: Set<string> | undefined = gpu?.device?.features;
        if (features) {
            info.compressedFormats = ['texture-compression-astc', 'texture-compression-etc2', 'texture-compression-bc']
                .filter((f) => features.has(f)).join(',') || 'none';
        }
    } catch (e) {
        info.error = String(e);
    }
    return info;
}

function rendererState(app: PixiAppLike): Record<string, unknown> {
    const r = app.renderer;
    const state: Record<string, unknown> = {};
    try {
        state.renderer = r?.name;
        state.resolution = r?.resolution;
        state.size = `${r?.width}x${r?.height}`;
        state.managedTextures = r?.texture?.managedTextures?.length;
        if (r?.gl) state.contextLost = r.gl.isContextLost();
        state.devicePixelRatio = window.devicePixelRatio;
    } catch {
        /* renderer yok edilmis olabilir */
    }
    return state;
}

let attached = false;

export function attachRenderer(app: PixiAppLike): void {
    if (attached || !app?.renderer) return;
    attached = true;

    const r = app.renderer;
    const kind: string = r.name ?? (r.gl ? 'webgl' : r.gpu ? 'webgpu' : 'unknown');
    const canvas: HTMLCanvasElement | undefined = app.canvas ?? r.canvas ?? r.view?.canvas;

    const info = kind === 'webgpu' ? collectWebGPUInfo(r.gpu) : r.gl ? collectWebGLInfo(r.gl) : {};

    Sentry.setContext('gpu', { renderer: kind, ...info });
    Sentry.setTag('gpu.renderer', kind);
    if (info.vendor) Sentry.setTag('gpu.vendor', truncate(String(info.vendor), 100));
    if (info.model) Sentry.setTag('gpu.model', truncate(String(info.model), 180));
    if (info.compressedFormats) Sentry.setTag('gpu.compressed', String(info.compressedFormats));

    Sentry.addEventProcessor((event) => {
        event.contexts = { ...event.contexts, gpu_state: rendererState(app) };
        return event;
    });

    Sentry.addBreadcrumb({ category: 'gpu', level: 'info', message: `Renderer ready: ${kind}`, data: info });

    if (canvas && kind !== 'webgpu') {
        let lostAt = 0;
        canvas.addEventListener('webglcontextlost', () => {
            lostAt = performance.now();
            Sentry.captureMessage('WebGL context lost', {
                level: 'error',
                fingerprint: ['gpu', 'webgl-context-lost'],
                tags: { 'error.kind': 'gpu' },
            });
        });
        canvas.addEventListener('webglcontextrestored', () => {
            Sentry.addBreadcrumb({
                category: 'gpu',
                level: 'warning',
                message: 'WebGL context restored',
                data: { afterMs: lostAt ? Math.round(performance.now() - lostAt) : undefined },
            });
        });
        canvas.addEventListener('webglcontextcreationerror', (ev: Event) => {
            Sentry.captureMessage(`WebGL context creation error: ${(ev as WebGLContextEvent).statusMessage || 'unknown'}`, {
                level: 'error',
                fingerprint: ['gpu', 'webgl-context-creation'],
                tags: { 'error.kind': 'gpu' },
            });
        });
    }

    const device = kind === 'webgpu' ? r.gpu?.device : undefined;
    if (device) {
        device.lost?.then((lost: { reason?: string; message?: string }) => {
            if (lost?.reason === 'destroyed') return; // bilincli destroy()
            Sentry.captureMessage(`WebGPU device lost: ${lost?.message || lost?.reason || 'unknown'}`, {
                level: 'error',
                fingerprint: ['gpu', 'webgpu-device-lost', String(lost?.reason)],
                tags: { 'error.kind': 'gpu' },
            });
        });
        device.addEventListener?.('uncapturederror', (ev: any) => {
            const err = ev?.error;
            const type: string = err?.constructor?.name ?? 'GPUError';
            Sentry.captureMessage(`WebGPU ${type}: ${truncate(String(err?.message ?? ''), 300)}`, {
                level: 'error',
                fingerprint: ['gpu', 'webgpu-uncaptured', type],
                tags: { 'error.kind': 'gpu' },
            });
        });
    }
}
