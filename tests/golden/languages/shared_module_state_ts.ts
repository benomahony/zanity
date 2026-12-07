const seen: Map<string, number> = new Map();
const snapshot = [1] as const;
const immutable = 42;
const shadowed: number[] = [];

function remember(key: string, value: number) { seen.set(key, value); }
function discard(key: string) { seen.delete(key); }
function local(shadowed: number[]) { shadowed.push(1); }
function alsoLocal() { const shadowed: number[] = []; shadowed.push(1); }
function read() { return snapshot[0] + immutable; }

const config = {};
function configure() { Object.assign(config, { enabled: true }); }
