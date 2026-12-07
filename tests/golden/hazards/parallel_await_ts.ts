async function first() { return 1; }
async function second() { return 2; }

export async function serialized(): Promise<number[]> {
    return Promise.all([await first(), await second()]);
}

export async function pending() {
    const one = first();
    const two = second();
    return Promise.all([one, two]);
}

export async function onlyOne() {
    return Promise.all([await first(), second()]);
}

export async function local(Promise: typeof globalThis.Promise) {
    return Promise.all([await first(), await second()]);
}

export async function separated() {
    return Promise.all([await first(), 0, await second()]);
}
