/**
 * DOM helpers
 * Injects external scripts and stylesheets into the document.
 */

export function appendScript(src) {
  const script = document.createElement('script');
  script.type = 'module';
  script.src = src;
  script.crossOrigin = 'anonymous';
  document.body.appendChild(script);
}

/** Oyun IIFE bundle (game.js) — type=module yok. */
export function appendClassicScript(src) {
  const script = document.createElement('script');
  script.src = src;
  script.async = false;
  document.body.appendChild(script);
}

export function appendStylesheet(href) {
  const link = document.createElement('link');
  link.rel = 'stylesheet';
  link.href = href;
  document.head.appendChild(link);
}