function uiBase() {
  return (
    window.GAME_CONFIG.UI_BASE ||
    document.body.getAttribute('data-uipath') ||
  `${window.GAME_CONFIG.CDN_BASE_URL}/${window.GAME_CONFIG.UI_PATH}/latest`
  );
}

export const Paths = {
  game(gameId, gameVersion) {
    return `${window.GAME_CONFIG.CDN_BASE_URL}/${window.GAME_CONFIG.GAME_PATH}/${gameId}/${gameVersion}`;
  },

  gameScript(gameId, gameVersion) {
    return `${window.GAME_CONFIG.CDN_BASE_URL}/${window.GAME_CONFIG.GAME_PATH}/${gameId}/${gameVersion}/index.js`;
  },

  ui(uiVersion) {
    return `${window.GAME_CONFIG.CDN_BASE_URL}/${window.GAME_CONFIG.UI_PATH}/${uiVersion}`;
  },

  uiScript(uiVersion) {
    return `${window.GAME_CONFIG.CDN_BASE_URL}/${window.GAME_CONFIG.UI_PATH}/${uiVersion}/index.js`;
  },

  uiStyles(uiVersion) {
    return `${window.GAME_CONFIG.CDN_BASE_URL}/${window.GAME_CONFIG.UI_PATH}/${uiVersion}/index.css`;
  },

  /** Yerel smart-loading: kökteki game.js (IIFE, module değil). */
  standaloneGameScript() {
    return window.GAME_CONFIG.GAME_SCRIPT || '../game.js';
  },

  standaloneAssetBase() {
    if (window.GAME_CONFIG.ASSET_BASE != null) return window.GAME_CONFIG.ASSET_BASE;
    return '';
  },

  standaloneUiStyles() {
    return `${uiBase()}/index.css`;
  },

  standaloneUiScript() {
    return `${uiBase()}/index.js`;
  },
};