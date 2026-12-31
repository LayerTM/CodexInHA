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

const RECORD = 'cat >> "$0.seen"; echo >> "$0.seen"';

// Runs the hook with a stand-in for the core script that records what it was
// handed, one event per line.
function handed(input, body = RECORD, options = []) {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'safety-hook-'));
  const core = path.join(dir, 'core');
  fs.writeFileSync(core, `#!/bin/sh\n${body}\n`, { mode: 0o755 });
  const r = spawnSync('python3', ['-I', HOOK, ...options, core], { input, encoding: 'utf8' });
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

// What a core script says when its backup failed: one object on one line.
const TOLD = { hookSpecificOutput: { hookEventName: 'PreToolUse', additionalContext: 'The safety backup FAILED. Reason: "no space"' } };
const says = (output) => `printf '%s\\n' '${typeof output === 'string' ? output : JSON.stringify(output)}'`;

test('what the core script tells the model is passed on', () => {
  const r = handed(fixture('shell'), says(TOLD));
  assert.strictEqual(r.status, 0);
  assert.deepStrictEqual(JSON.parse(r.stdout), TOLD);
});

test('a core script that says nothing leaves the hook silent', () => {
  assert.strictEqual(handed(fixture('shell'), RECORD).stdout, '');
});

test('nothing but the context for the model is passed on', () => {
  const context = TOLD.hookSpecificOutput;
  const r = handed(fixture('shell'), says({
    continue: false, decision: 'block', systemMessage: 'x',
    hookSpecificOutput: { ...context, permissionDecision: 'deny', updatedInput: { command: 'true' } },
  }));
  assert.deepStrictEqual(JSON.parse(r.stdout), TOLD);
});

test('output that is not context for the model is dropped', () => {
  for (const output of [
    'not json', '[]', 'null', '"text"', {}, { hookSpecificOutput: 'x' },
    { decision: 'block', reason: 'no' },
    { hookSpecificOutput: { hookEventName: 'PreToolUse', permissionDecision: 'deny' } },
    { hookSpecificOutput: { hookEventName: 'PostToolUse', additionalContext: 'x' } },
    { hookSpecificOutput: { hookEventName: 'PreToolUse', additionalContext: '' } },
    { hookSpecificOutput: { hookEventName: 'PreToolUse', additionalContext: 7 } },
  ]) {
    const r = handed(fixture('shell'), says(output));
    assert.strictEqual(r.status, 0);
    assert.strictEqual(r.stdout, '', JSON.stringify(output));
  }
});

function threeFilePatch() {
  const event = JSON.parse(fixture('patch'));
  event.tool_input.command = ['*** Begin Patch', ...['a', 'b', 'c'].flatMap((n) => [`*** Add File: ${n}.yaml`, '+x']),
    '*** End Patch'].join('\n');
  return JSON.stringify(event);
}

test('a failed backup is tried once for a patch and told once', () => {
  const r = handed(threeFilePatch(), `${RECORD}; ${says(TOLD)}`, ['--stop-after-report']);
  assert.strictEqual(r.events.length, 1);
  assert.deepStrictEqual(JSON.parse(r.stdout), TOLD);
});

test('without that option the core script sees every file of a patch, and the model is told once', () => {
  const r = handed(threeFilePatch(), `${RECORD}; ${says(TOLD)}`);
  assert.strictEqual(r.events.length, 3);
  assert.deepStrictEqual(JSON.parse(r.stdout), TOLD);
});

test('a backup that says nothing is asked about every file of a patch', () => {
  const r = handed(threeFilePatch(), RECORD, ['--stop-after-report']);
  assert.strictEqual(r.events.length, 3);
});

// The CLI's timeout is for the whole hook, so ours is too: not one per file.
test('all the files of a patch share one time limit', () => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'safety-hook-'));
  const core = path.join(dir, 'core');
  fs.writeFileSync(core, '#!/bin/sh\necho >> "$0.seen"\nexec sleep 1.8\n', { mode: 0o755 });
  const load = [
    'import importlib.machinery, importlib.util, sys',
    "loader = importlib.machinery.SourceFileLoader('hook', sys.argv[1])",
    "hook = importlib.util.module_from_spec(importlib.util.spec_from_loader('hook', loader))",
    'loader.exec_module(hook)',
    'hook.TIMEOUT_SECONDS = 3',
    'try: hook.main(sys.argv[2:])',
    'except Exception as err: print(type(err).__name__, file=sys.stderr)',
  ].join('\n');
  const r = spawnSync('python3', ['-I', '-B', '-c', load, HOOK, core], { input: threeFilePatch(), encoding: 'utf8' });
  const runs = fs.readFileSync(`${core}.seen`, 'utf8').length;
  fs.rmSync(dir, { recursive: true, force: true });
  assert.strictEqual(r.stderr.trim(), 'TimeoutExpired');
  // Under load the limit can run out in the first file; never may all three run.
  assert.ok(runs >= 1 && runs <= 2, `runs ${runs}`);
});

test('an event that cannot be read never blocks the call', () => {
  for (const input of ['', 'not json', '[]', '{"tool_name":"apply_patch"}']) {
    assert.strictEqual(handed(input).status, 0, JSON.stringify(input));
  }
});

test('every run gets the guard, the backup and the audit before a tool call', () => {
  const req = fs.readFileSync(REQUIREMENTS, 'utf8');
  const commands = [...req.matchAll(/^command = "(.*)"$/gm)].map((m) => m[1]);
  assert.deepStrictEqual(commands, [
    '/usr/local/bin/secrets-guard-hook',
    '/usr/local/bin/codex-safety-hook --stop-after-report /usr/local/bin/cc-hook-backup',
    '/usr/local/bin/codex-safety-hook /usr/local/bin/cc-hook-audit',
  ]);
  // The backup itself may take 150 s (cc-hook-backup); the CLI must wait longer.
  const timeouts = [...req.matchAll(/^timeout = (\d+)$/gm)].map((m) => Number(m[1]));
  assert.ok(timeouts[1] > 160, `backup hook timeout ${timeouts[1]}`);
});
