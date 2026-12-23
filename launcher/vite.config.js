import { defineConfig } from 'vite';

export default defineConfig({
  base: './',
  build: {
    outDir: 'dist',
    emptyOutDir: true,
    // .map uretilir ama index.js'e referans konmaz; Dockerfile map'leri final
    // imajdan AYIRIR, CI GlitchTip'e yukler (_deployment/upload-sourcemaps.sh).
    sourcemap: 'hidden',
  },
});
