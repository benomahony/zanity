const raw = process.argv[2];
const value = Number.parseInt(raw, 10) || 1;
const parsed = Number.parseInt(raw, 10);
const checked = Number.isNaN(parsed) ? 1 : parsed;
const zeroDefault = Number.parseFloat(raw) || 0;
