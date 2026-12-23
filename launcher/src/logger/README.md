# src/logger — KOPYA

Bu klasör `slotclient-monorepo/packages/logger/src` dosyalarının birebir kopyasıdır.
Değişikliği ORADA yap, sonra buraya kopyala; burada elle düzenleme yapma.

Launcher logger'ı `host: true` ile başlatır (bkz. `src/core/logger.js`):
sayfadaki tek GlitchTip istemcisi budur ve `window.__RNG_LOGGER__` köprüsünü
yayınlar. Oyun (slotclient) ve play-ui bu köprüye bağlanır; kendi istemcilerini
başlatmazlar. Ayrıntı: `bridge.ts`, slotclient `packages/logger/README.md`.
