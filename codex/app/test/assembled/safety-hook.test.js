// SPDX-License-Identifier: MIT
'use strict';

// codex-safety-hook hands the console's tool calls to the core's backup and
// audit scripts in the shape those scripts read. The events in fixtures/hooks
// have the fields the CLI (0.180.0) was seen to send before a tool call.

const test = require('node:test');
const assert = require('node:assert');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { spawnSync } = require('node:child_process');

const ROOTFS = path.join(__dirname, '..', '..', '..', 'rootfs');
const HOOK = path.join(ROOTFS, 'usr', 'local', 'bin', 'codex-safety-hook');
const REQUIREMENTS = path.join(ROOTFS, 'etc', 'codex', 'requirements.toml');
const FIXTURES = path.join(__dirname, '..', 'fixtures', 'hooks');

// Runs the hook with a stand-in for the core script that records what it was
// handed, one event per line.
function handed(input, body = 'cat >> "$0.seen"; echo >> "$0.seen"') {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'safety-hook-'));
  const core = path.join(dir, 'core');
  fs.writeFileSync(core, `#!/bin/sh\n${body}\n`, { mode: 0o755 });
  const r = spawnSync('python3', ['-I', HOOK, core], { input, encoding: 'utf8' });
  const seen = fs.existsSync(`${core}.seen`) ? fs.readFileSync(`${core}.seen`, 'utf8') : '';
  fs.rmSync(dir, { recursive: true, force: true });
  return { ...r, events: seen.split('\n').filter(Boolean).map((line) => JSON.parse(line)) };
}
const fixture = (name) => fs.readFileSync(path.join(FIXTURES, `${name}.json`), 'utf8');

for (const name of ['shell', 'tool-write', 'tool-read']) {
  test(`a ${name} call reaches the core script with its own name and input`, () => {
    const sent = JSON.parse(fixture(name));
    const r = handed(fixture(name));
    assert.strictEqual(r.status, 0);
    assert.strictEqual(r.events.length, 1);
    assert.strictEqual(r.events[0].tool_name, sent.tool_name);
    assert.deepStrictEqual(r.events[0].tool_input, sent.tool_input);
  });
}

test('a patch reaches the core script as one edit per file it names, by absolute path', () => {
  const r = handed(fixture('patch'));
  assert.strictEqual(r.status, 0);
  assert.deepStrictEqual(r.events.map((e) => [e.tool_name, e.tool_input.file_path]), [
    ['Edit', '/homeassistant/b.yaml'],
    ['Edit', '/homeassistant/packages/c.yaml'],
    ['Edit', '/homeassistant/automations.yaml'],
    ['Edit', '/share/old.yaml'],
    ['Edit', '/srv/scratch.txt'],
  ]);
});

test('an added line that looks like a patch header names no file', () => {
  const event = JSON.parse(fixture('patch'));
  event.tool_input.command = '*** Begin Patch\n*** Add File: a.yaml\n+*** Delete File: b.yaml\n*** End Patch';
  const r = handed(JSON.stringify(event));
  assert.deepStrictEqual(r.events.map((e) => e.tool_input.file_path), ['/homeassistant/a.yaml']);
});

// The CLI trims a line before it reads it as a header, and ends a line at '\n'
// only.
test('every header the CLI would read names its file', () => {
  const event = JSON.parse(fixture('patch'));
  event.tool_input.command = [
    '  *** Begin Patch', '  *** Add File: padded.yaml  ', '+x',
    '\t*** Delete File: tabbed.yaml\r', '*** Add File: odd\u2028name.yaml', '+x', '*** End Patch',
  ].join('\n');
  const r = handed(JSON.stringify(event));
  assert.deepStrictEqual(r.events.map((e) => e.tool_input.file_path),
    ['/homeassistant/padded.yaml', '/homeassistant/tabbed.yaml', '/homeassistant/odd\u2028name.yaml']);
});

test('a core script that fails or prints never blocks the call or speaks for it', () => {
  const r = handed(fixture('shell'), 'echo noise; echo noise >&2; exit 2');
  assert.strictEqual(r.status, 0);
  assert.strictEqual(r.stdout, '');
});

test('an event that cannot be read never blocks the call', () => {
  for (const input of ['', 'not json', '[]', '{"tool_name":"apply_patch"}']) {
    assert.strictEqual(handed(input).status, 0, JSON.stringify(input));
  }
});

test('every run gets the guard first, then the backup and the audit before a tool call', () => {
  const req = fs.readFileSync(REQUIREMENTS, 'utf8');
  const commands = [...req.matchAll(/^command = "(.*)"$/gm)].map((m) => m[1]);
  assert.deepStrictEqual(commands, [
    '/usr/local/bin/secrets-guard-hook',
    '/usr/local/bin/codex-safety-hook /usr/local/bin/cc-hook-backup',
    '/usr/local/bin/codex-safety-hook /usr/local/bin/cc-hook-audit',
  ]);
  // The backup itself may take 150 s (cc-hook-backup); the CLI must wait longer.
  const timeouts = [...req.matchAll(/^timeout = (\d+)$/gm)].map((m) => Number(m[1]));
  assert.ok(timeouts[1] > 160, `backup hook timeout ${timeouts[1]}`);
});
