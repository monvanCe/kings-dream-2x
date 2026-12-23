import { CONSTANTS } from '../config/constants.js';

/**
 * Runs a callback when the DOM is ready.
 * @param {Function} callback
 */
export function onDomReady(callback) {
  if (document.readyState === CONSTANTS.DOCUMENT_STATE.LOADING) {
    document.addEventListener('DOMContentLoaded', callback, { once: true });
  } else {
    callback();
  }
}
