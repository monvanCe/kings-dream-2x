(() => {
    window.addEventListener('ON_SOCKET_DATA', (event) => {
        const rawData = event.detail;
        if (!rawData) return;

        if (window.centralState) {
            window.centralState.setState(rawData);
        }
    });
})();
