// Sayfanin TEK GlitchTip istemcisi (host). main.js'te constants.js'ten hemen
// sonra import edilir: window.GAME_CONFIG (ENV) hazir olmali, oyun ve play-ui
// script'leri ise bundan SONRA yuklenir ve window.__RNG_LOGGER__ koprusune baglanir.
//
// Ayarlar (.env / WRAPPER_ENV_FILE_CONTENT):
//   VITE_GLITCHTIP_DSN   -> yoksa GlitchTip kapali, logger sadece console'a yazar
//   VITE_APP_VERSION     -> Dockerfile'da build-arg'dan gelir (git tag surumu)
// Ortam GAME_CONFIG.ENV'den (VITE_ENV) okunur.

import { logger } from '../logger/index.ts';
import { name as APP_NAME, version as PKG_VERSION } from '../../package.json';

logger.init({
  game: APP_NAME,
  version: import.meta.env.VITE_APP_VERSION || PKG_VERSION,
  host: true,
  source: 'launcher',
});

export { logger };
