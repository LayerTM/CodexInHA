'use strict';

// The one-shot question of the health check and the morning briefing, run as the
// real `agent-ask` against a stand-in for the CLI that replays a recorded run.
// It needs the assembled tree: agent-ask builds its child's environment with the
// core's own rule, and lives in rootfs/, beside app/.

const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { spawnSync } = require('node:child_process');

const APP = path.resolve(__dirname, '..', '..');
const AGENT_ASK = path.resolve(APP, '..', 'rootfs', 'usr', 'local', 'bin', 'agent-ask');

const recorded = (version) =>
  fs.readFileSync(path.join(APP, 'test', 'fixtures', 'exec', `async-message-after-answer-${version}.jsonl`), 'utf8');
const [THREAD, TURN, , , NOTE_TOOL, DONE] = recorded('0.179.0').trim().split('\n').map((l) => JSON.parse(l));

// agent-ask and the adapter name absolute paths of the image. This loads the
// files under test in their place and points the CLI and its homes at `root`.
const PRELOAD = `
const Module = require('node:module');
const path = require('node:path');
const { ASK_TEST_APP: app, ASK_TEST_ROOT: root } = process.env;
const IMAGE = '/opt/agent-console/';
const resolve = Module._resolveFilename;
Module._resolveFilename = function (name, ...rest) {
  return resolve.call(this, name.startsWith(IMAGE) ? path.join(app, name.slice(IMAGE.length)) : name, ...rest);
};
Object.assign(require(path.join(app, 'adapter/cli.js')), {
  CODEX_BIN: path.join(root, 'codex'),
  CONSOLE_HOME: path.join(root, 'console'),
  PROMPT_HOME: path.join(root, 'prompt'),
});
`;

const CODEX = `#!/bin/bash
root="$(cd "$(dirname "$0")" && pwd)"
case "$*" in
  --version) echo "codex-cli 0.179.0" ;;
  "features list") printf 'shell_tool  stable  true\\ncode_mode_host  stable  true\\n' ;;
  *) cat > /dev/null; printf '%s\\n' "$@" > "$root/args"; cat "$root/stream"; exit "$(cat "$root/status")" ;;
esac
`;

function ask(stream, { status = 0 } = {}) {
  const root = fs.mkdtempSync(path.join(os.tmpdir(), 'agent-ask-'));
  try {
    fs.mkdirSync(path.join(root, 'console'));
    fs.writeFileSync(path.join(root, 'preload.js'), PRELOAD);
    fs.writeFileSync(path.join(root, 'codex'), CODEX, { mode: 0o755 });
    fs.writeFileSync(path.join(root, 'stream'), stream);
    fs.writeFileSync(path.join(root, 'status'), String(status));
    const run = spawnSync(process.execPath, ['--require', path.join(root, 'preload.js'), AGENT_ASK], {
      input: 'the question',
      encoding: 'utf8',
      env: { PATH: process.env.PATH, ASK_TEST_APP: APP, ASK_TEST_ROOT: root },
    });
    const args = fs.readFileSync(path.join(root, 'args'), 'utf8').trim().split('\n');
    return { status: run.status, stdout: run.stdout, stderr: run.stderr, args };
  } finally {
    fs.rmSync(root, { recursive: true, force: true });
  }
}

const message = (text, phase = 'final_answer') =>
  ({ type: 'item.completed', item: { id: 'm', type: 'agent_message', text, phase } });
const answer = (text) => message(JSON.stringify({ text }));
const lines = (...events) => events.map((e) => `${typeof e === 'string' ? e : JSON.stringify(e)}\n`).join('');
const run = (...items) => lines(THREAD, TURN, ...items, DONE);

const PROBLEM = 'The Hue bridge is offline. Check its power.';
const NOTE = 'I have checked the log and the configuration, everything looks fine, nothing to do.';
const BRIEFING = 'Good morning!\n\nThe "hall" light was on all night.\nSunny, 21 °C.';

for (const version of ['0.177.3', '0.179.0']) {
  test(`recorded with CLI ${version}: a note after the answer does not replace it`, () => {
    const r = ask(recorded(version));
    assert.deepEqual([r.status, r.stdout, r.stderr], [0, 'real answer\n', '']);
  });
}

for (const [name, stream, want] of [
  ['an answer alone', run(answer(PROBLEM)), PROBLEM],
  ['a problem, then a note', run(answer(PROBLEM), message('All done.'), NOTE_TOOL), PROBLEM],
  ['a problem, then the note OK', run(answer(PROBLEM), message('OK'), NOTE_TOOL), PROBLEM],
  ['OK, then a note', run(answer('OK'), message(NOTE), NOTE_TOOL), 'OK'],
  ['a problem, then a longer note', run(answer(PROBLEM), message(NOTE), NOTE_TOOL), PROBLEM],
  ['a note, then the answer', run(message(NOTE), NOTE_TOOL, answer('OK')), 'OK'],
  ['commentary, then the answer', run(message('Let me look.', 'commentary'), answer(PROBLEM)), PROBLEM],
  ['the answer, then commentary', run(answer(PROBLEM), message('Finished.', 'commentary')), PROBLEM],
  ['an answer, then a corrected one', run(answer('OK'), answer(PROBLEM)), PROBLEM],
  ['an answer of several lines', run(answer(BRIEFING), message('Sent.'), NOTE_TOOL), BRIEFING],
  ['a line that is not an event', run('a diagnostics line', answer('OK')), 'OK'],
  ['a last line without a line end', run(answer('OK')).trimEnd(), 'OK'],
]) {
  test(`the answer is printed: ${name}`, () => {
    const r = ask(stream);
    assert.deepEqual([r.status, r.stdout, r.stderr], [0, `${want}\n`, '']);
  });
}

// A caller that gets no answer must see a failure, never text that is not one.
for (const [name, stream] of [
  ['no message at all', run()],
  ['only a note', run(message('All done.'), NOTE_TOOL)],
  ['an empty text', run(answer(''))],
  ['a blank text', run(answer(' \n '))],
  ['an answer, then a JSON note of another shape', run(answer(PROBLEM), message('{"status":"sent"}'), NOTE_TOOL)],
  ['a text that is not a string', run(message('{"text":["OK"]}'))],
  ['a turn that did not complete', lines(THREAD, TURN, answer('OK'))],
  ['an error the CLI reports', run({ type: 'item.completed', item: { id: 'e', type: 'error', message: 'broken' } }, answer('OK'))],
  ['a command that was run', run({ type: 'item.completed', item: { id: 'c', type: 'command_execution', command: 'id' } }, answer('OK'))],
]) {
  test(`no answer is a failure: ${name}`, () => {
    const r = ask(stream);
    assert.deepEqual([r.status, r.stdout], [1, '']);
    assert.match(r.stderr, /^agent-ask: the agent gave no answer/);
  });
}

test('the status of a CLI that failed is reported, whatever it printed', () => {
  const r = ask(run(answer('OK')), { status: 3 });
  assert.deepEqual([r.status, r.stdout, r.stderr], [1, '', 'agent-ask: the agent exited with status 3\n']);
});

test('the CLI is held to the answer schema the app ships', () => {
  const { args } = ask(run(answer('OK')));
  assert.equal(args[args.indexOf('--output-schema') + 1], path.join(APP, 'adapter', 'ask-schema.json'));
});
