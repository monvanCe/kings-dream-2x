/**
 * Event Manager
 * Provides a simple event bus for custom window events
 */

class EventManager {
  /**
   * Registers an event listener
   * @param {string} event - Event name
   * @param {Function} listener - Callback function that receives the event payload
   */
  on(event, listener) {
    const domListener = (e) => {
      listener(e.detail !== undefined ? e.detail : e);
    };

    listener.__domListener = domListener;
    window.addEventListener(event, domListener);
  }

  /**
   * Removes an event listener
   * @param {string} event - Event name
   * @param {Function} listener - The callback function that was registered
   */
  off(event, listener) {
    const domListener = listener.__domListener;

    if (domListener) {
      window.removeEventListener(event, domListener);
      delete listener.__domListener;
    }
  }

  /**
   * Emits an event with optional payload
   * @param {string} event - Event name
   * @param {*} payload - Optional data to pass to listeners
   */
  emit(event, payload) {
    const eventPayload = payload === undefined ? null : payload;
    window.dispatchEvent(new CustomEvent(event, { detail: eventPayload }));
  }
}

// Create and export the event bus instance
export const eventBus = new EventManager();
export { EventManager };
