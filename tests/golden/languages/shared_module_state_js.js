const seen = new Map();
const snapshot = [1];
const immutable = 42;
const shadowed = [];

function remember(key, value) { seen.set(key, value); }
function discard(key) { seen.delete(key); }
function local(shadowed) { shadowed.push(1); }
function alsoLocal() { const shadowed = []; shadowed.push(1); }
function read() { return snapshot[0] + immutable; }

const config = {};
function configure() { Object.assign(config, { enabled: true }); }
