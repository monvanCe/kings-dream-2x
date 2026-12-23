import { ENUMS } from '../config/enums.js';
import { appendClassicScript, appendScript } from '../core/dom.js';
import { Paths } from '../core/paths.js';

export const Game = {
  setPath(gameId, gameVersion) {
    document.body.setAttribute(
      ENUMS.ATTRIBUTES.DATA_PATH,
      Paths.game(gameId, gameVersion)
    );
  },

  setStandaloneAssetPath() {
    document.body.setAttribute(
      ENUMS.ATTRIBUTES.DATA_PATH,
      Paths.standaloneAssetBase()
    );
  },

  loadScript(gameId, gameVersion) {
    appendScript(Paths.gameScript(gameId, gameVersion));
  },

  loadStandaloneScript() {
    appendClassicScript(Paths.standaloneGameScript());
  },
};