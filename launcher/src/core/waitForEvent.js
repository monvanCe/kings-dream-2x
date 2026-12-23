import { eventBus } from './eventManager.js';

export function waitForEvent(eventName) {
  return new Promise((resolve) => {
    const handler = (data) => {
      eventBus.off(eventName, handler);
      resolve(data);
    };
    eventBus.on(eventName, handler);
  });
}
