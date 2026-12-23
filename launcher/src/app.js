import { CONSTANTS } from './config/constants.js';
import { ENUMS } from './config/enums.js';
import { onDomReady } from './core/domReady.js';
import { eventBus } from './core/eventManager.js';
import { waitForEvent } from './core/waitForEvent.js';
import { Game } from './features/game.js';
import { GameUi } from './features/ui.js';
import { logger as rootLogger } from './core/logger.js';

const logger = rootLogger.scope('Launcher');

class GameLauncher {
  constructor() {
    this.loadingContainer = document.getElementById(
      CONSTANTS.DOM_IDS.LOADING_CONTAINER
    );
  }

  async init() {
    this.setupLoadingScreenListener();
    await this.start();
  }

  setupLoadingScreenListener() {
    if (!this.loadingContainer) return;
    eventBus.on(ENUMS.EVENTS.CLOSE_WRAPPER_LOADING, () => {
      this.loadingContainer.style.display = 'none';
    });
  }

  isStandalone() {
    const params = new URLSearchParams(window.location.search);
    return (
      params.get('standalone') === '1' ||
      window.GAME_CONFIG?.STANDALONE === true
    );
  }

  async fetchGameBuildData() {
    const sessionId = new URLSearchParams(window.location.search).get('session');

    if (!sessionId) {
      throw new Error('Missing Params');
    }

    try {
      const response = await fetch(
        `${window.GAME_CONFIG.BASE_URL}/api/builds/${sessionId}`
      );

      if (!response.ok) {
        throw new Error(`HTTP error! status: ${response.status}`);
      }

      return await response.json();
    } catch (error) {
      logger.error('Error fetching session data:', error);
      throw error;
    }
  }

  setPaths(gameId, gameVersion, uiVersion) {
    Game.setPath(gameId, gameVersion);
    GameUi.setPath(uiVersion);
  }

  loadUi(uiVersion) {
    GameUi.loadStyles(uiVersion);
    GameUi.loadScript(uiVersion);
  }

  loadGame(gameId, gameVersion) {
    Game.loadScript(gameId, gameVersion);
  }

  handleError(error) {
    logger.error('Error loading game session:', error);
    alert(CONSTANTS.ERROR_MESSAGES.LOAD_ERROR);
  }

  async startStandalone() {
    document.title = window.GAME_CONFIG.GAME_TITLE || 'Kings Dream';
    if (this.loadingContainer) this.loadingContainer.style.display = '';

    Game.setStandaloneAssetPath();
    Game.loadStandaloneScript();
    await waitForEvent(ENUMS.EVENTS.CLOSE_WRAPPER_LOADING);
    GameUi.loadStandalone();

    if (this.loadingContainer) {
      this.loadingContainer.style.display = 'none';
    }
  }

  async start() {
    if (this.isStandalone()) {
      return this.startStandalone();
    }

    try {
      const session = new URLSearchParams(window.location.search).get('session');
      if (!session) {
        throw new Error('Missing Session');
      }

      const result = await this.fetchGameBuildData();
      const gameId = result.game.id;
      const versions = result.versions;
      const gameVersion = versions.game;
      const uiVersion = versions.playUI;
      document.title = gameId;

      rootLogger.setTag('game.id', gameId);
      rootLogger.setTag('game.version', gameVersion);
      rootLogger.setTag('ui.version', uiVersion);
      rootLogger.setContext('build', { gameId, gameVersion, uiVersion });

      this.setPaths(gameId, gameVersion, uiVersion);
      this.loadGame(gameId, gameVersion);
      await waitForEvent(ENUMS.EVENTS.CLOSE_WRAPPER_LOADING);
      this.loadUi(uiVersion);
    } catch (error) {
      this.handleError(error);
    }
  }
}

onDomReady(() => {
  const launcher = new GameLauncher();
  launcher.init();
});