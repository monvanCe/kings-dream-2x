window.centralState = (() => {
    let state = {};
    const listeners = new Set();

    const isObject = (item) => {
        return (item && typeof item === 'object' && !Array.isArray(item));
    };

    const deepMerge = (target, source) => {
        let output = { ...target };
        if (isObject(target) && isObject(source)) {
            Object.keys(source).forEach(key => {
                if (isObject(source[key])) {
                    if (!(key in target)) {
                        output[key] = source[key];
                    } else if (isObject(target[key])) {
                        output[key] = deepMerge(target[key], source[key]);
                    } else {
                        // primitive/array -> plain object: replace, don't merge into number etc.
                        output[key] = source[key];
                    }
                } else {
                    output[key] = source[key];
                }
            });
        }
        return output;
    };

    return {
        getState: () => state,

        setState: (update) => {
            state = deepMerge(state, update);
            listeners.forEach(listener => listener());
        },

        subscribe: (listener) => {
            listeners.add(listener);
            return () => listeners.delete(listener);
        }
    };
})();
