async function serialized(a, b) {
    return Promise.all([await a(), await b()]);
}

Promise = globalThis.CustomPromise;
