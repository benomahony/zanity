async function serialized(a, b) {
    return Promise.all([await a(), await b()]);
}

globalThis.Promise = CustomPromise;
