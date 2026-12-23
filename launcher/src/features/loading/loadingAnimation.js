/**
 * Loads loading animation markup from loadingAnimation.html into the page.
 */

import { CONSTANTS } from '../../config/constants.js';
import { logger } from '../../core/logger.js';

function loadLoadingAnimation() {
  const container = document.getElementById('loading-container');

  if (!container) {
    return;
  }

  fetch(new URL('./loadingAnimation.html', import.meta.url))
    .then((response) => {
      if (!response.ok) {
        throw new Error(`HTTP error! status: ${response.status}`);
      }
      return response.text();
    })
    .then((html) => {
      container.innerHTML = html;
    })
    .catch((error) => {
      logger.error('Failed to load loading animation:', error);
    });
}

if (document.readyState === CONSTANTS.DOCUMENT_STATE.LOADING) {
  document.addEventListener('DOMContentLoaded', loadLoadingAnimation, { once: true });
} else {
  loadLoadingAnimation();
}
