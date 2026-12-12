import { test, describe, it, expect } from 'vitest';
import { execSync, execFileSync, spawnSync } from 'node:child_process';

describe.sequential('serial group', () => {});
test.serial('serial case', () => {});
test.describe.serial('serial browser group', () => {});
test.describe.configure({ mode: 'serial' });
describe.concurrent('parallel group', () => {});
test.describe.configure({ mode: 'parallel' });
service.serial('unrelated API');

it('runs a command', async () => {
    const output = execSync('fixture');
    expect(output.length).toBeGreaterThan(0);
});

it('starts a command', async () => {
    const output = spawnSync('fixture');
    expect(output.status).toBe(0);
});

it('uses a synchronous helper', async () => {
    function runBlocking() {
        return execFileSync('fixture');
    }
    await worker(runBlocking);
    expect(await execFile('fixture')).toBeDefined();
});

it('checks a synchronous API', () => {
    expect(execSync('fixture')).toBeDefined();
});
