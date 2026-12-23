const existing = window.GAME_CONFIG || {};

window.GAME_CONFIG = {
  BASE_URL: existing.BASE_URL ?? 'https://pregs.rngengine.com',
  CDN_BASE_URL:
    existing.CDN_BASE_URL ??
    window.location.origin.replace(/^(https?:\/\/)[^./]+/, '$1cdn'),
  IS_PRODUCTION: existing.IS_PRODUCTION ?? import.meta.env.VITE_IS_PRODUCTION === 'true',
  UI_PATH: existing.UI_PATH ?? import.meta.env.VITE_UI_PATH ?? 'play-ui',
  GAME_PATH: existing.GAME_PATH ?? import.meta.env.VITE_GAME_PATH ?? 'games',
  VERIFY_DOMAIN: existing.VERIFY_DOMAIN ?? import.meta.env.VITE_VERIFY_DOMAIN,
  ENV: existing.ENV ?? import.meta.env.VITE_ENV,
  DEVICE_SCREEN_SIZE: existing.DEVICE_SCREEN_SIZE ?? 4,
  STANDALONE: existing.STANDALONE ?? false,
  ASSET_BASE: existing.ASSET_BASE,
  UI_BASE: existing.UI_BASE,
  GAME_SCRIPT: existing.GAME_SCRIPT,
  GAME_TITLE: existing.GAME_TITLE,
};

export const CONSTANTS = {
  ERROR_MESSAGES: {
    NO_SESSION: 'You need to login and click "PLAY NOW"',
    LOAD_ERROR: 'Error loading game',
  },

  DOM_IDS: {
    LOADING_CONTAINER: 'loading-container',
  },

  DOCUMENT_STATE: {
    LOADING: 'loading',
  },
};