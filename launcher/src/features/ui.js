import { ENUMS } from '../config/enums.js';
import { appendScript, appendStylesheet } from '../core/dom.js';
import { Paths } from '../core/paths.js';

export const GameUi = {
  setPath(uiVersion) {
    document.body.setAttribute(ENUMS.ATTRIBUTES.DATA_UI_PATH, Paths.ui(uiVersion));
  },

  setStandaloneUiPath() {
    const base = Paths.standaloneUiScript().replace(/\/index\.js$/, '');
    document.body.setAttribute(ENUMS.ATTRIBUTES.DATA_UI_PATH, base);
  },

  loadStyles(uiVersion) {
    appendStylesheet(Paths.uiStyles(uiVersion));
  },

  loadScript(uiVersion) {
    appendScript(Paths.uiScript(uiVersion));
  },

  loadStandalone() {
    this.setStandaloneUiPath();
    appendStylesheet(Paths.standaloneUiStyles());
    appendScript(Paths.standaloneUiScript());
  },
};