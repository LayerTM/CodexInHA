'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');

const { createDecoder, normalizeUsage, isKnownWarning, isAuthRejected, INERT_TOOLS } = require('../adapter/events.js');

function fixture(name) {
  return fs.readFileSync(path.join(__dirname, 'fixtures', 'exec', `${name}.jsonl`), 'utf8').split('\n');
}

const ALLOWED = ['ha_read', 'HassTurnOn', 'GetLiveContext'];
// These tests run from a bare checkout, where the core's rule for a published
// tool name is not present. They therefore hand the decoder a server that
// publishes no namespace at all — NOT a copy of the rule. What the real rule
// does to a real name is asserted in `test/assembled/runner.test.js`, against
// the core's own leaf.
const NO_NAMESPACE = (published) => published;

function decode(lines, exitCode = 0, opts = { allowedTools: ALLOWED, basename: NO_NAMESPACE }) {
  const d = createDecoder(opts);
  const events = lines.flatMap((l) => d.line(typeof l === 'string' ? l : JSON.stringify(l)));
  return { events, outcome: d.end(exitCode) };
}

const START = [{ type: 'thread.started', thread_id: 't-1' }, { type: 'turn.started' }];
const DONE = { type: 'turn.completed', usage: { input_tokens: 100, cached_input_tokens: 40, cache_write_input_tokens: 0, output_tokens: 7, reasoning_output_tokens: 2 } };
const FINAL = { type: 'item.completed', item: { id: 'item_9', type: 'agent_message', text: '{"text":"ok","proposal":null}' } };
const mcp = (phase, id, server, tool, extra = {}) => ({
  type: `item.${phase}`,
  item: { id, type: 'mcp_tool_call', server, tool, arguments: {}, result: null, error: null, status: phase === 'started' ? 'in_progress' : 'completed', ...extra },
});

test('a write run that called its allowed tool succeeds with the schema answer (recorded run)', () => {
  const { events, outcome } = decode(fixture('write-ha-call'));
  assert.equal(outcome.status, 'ok');
  assert.deepEqual(outcome.final, { text: 'Could not call: ha_write. Called ha_read with note "r".', markers: [] });
  assert.deepEqual(outcome.toolsUsed, ['ha_read']);
  assert.deepEqual(outcome.toolCalls, [{ server: 'ha', published: 'ha_read', tool: 'ha_read', status: 'completed', error: null }]);
  assert.equal(outcome.mcpFailed, false);
  assert.deepEqual(outcome.usage, { input: 19044 - 9216, cacheRead: 9216, cacheWrite: 0, output: 170, reasoning: 0 });
  assert.equal(outcome.costUsd, null);
  assert.equal(outcome.reportedModel, null);
  assert.equal(outcome.numTurns, null);
  assert.equal(outcome.threadId, '01a0adf2-de09-7610-a994-1046425ea1c7');
  assert.deepEqual(events.map((e) => e.kind), ['message', 'tool-start', 'tool-result', 'message', 'usage']);
});

test('a plain read run succeeds (recorded run)', () => {
  const { outcome } = decode(fixture('read-plain'));
  assert.equal(outcome.status, 'ok');
  assert.deepEqual(outcome.final, { text: 'Hello!', markers: [] });
  assert.deepEqual(outcome.toolsUsed, []);
  assert.equal(outcome.mcpFailed, false);
});

test('a failed turn is a failure even though the process may exit 0 (recorded run)', () => {
  const { outcome } = decode(fixture('turn-failed-schema'), 0);
  assert.equal(outcome.status, 'error');
  assert.equal(outcome.reason, 'cli_error');
  assert.match(outcome.message, /invalid_json_schema/);
  const onlyTurnFailed = fixture('turn-failed-schema').filter((l) => !l.startsWith('{"type":"error"'));
  assert.equal(decode(onlyTurnFailed, 1).outcome.reason, 'turn_failed');
});

// Recorded with codex-cli 0.160.0 against OpenAI: a ChatGPT sign-in whose
// renewal the server refused, and an API key it does not accept.
for (const [name, text] of [
  ['auth-chatgpt-rejected', /workspace routing discovery unauthorized \(401\)/],
  ['auth-api-key-rejected', /invalid_api_key/],
]) {
  test(`a refused sign-in is reported as authExpired from its first line (recorded run: ${name})`, () => {
    const lines = fixture(name);
    const { events, outcome } = decode(lines, 1);
    assert.equal(outcome.status, 'error');
    assert.equal(outcome.authExpired, true);
    assert.match(outcome.message, text);
    // The run is judged on the first 401 the CLI prints, not on its tenth.
    assert.equal(events[0].kind, 'failure');
    assert.equal(events[0].authExpired, true);
    // The terminal line alone says the same.
    const terminal = lines.filter((l) => l.startsWith('{"type":"turn.failed"'));
    assert.equal(terminal.length, 1);
    assert.equal(decode(terminal, 1).outcome.authExpired, true);
  });
}

test('only a 401 Unauthorized is a refused sign-in', () => {
  assert.equal(decode(fixture('turn-failed-schema'), 1).outcome.authExpired, undefined);
  for (const message of [
    'Reconnecting... 1/5 (stream disconnected before completion)',
    'unexpected status 500 Internal Server Error: unauthorized proxy',
    'unexpected status 429 Too Many Requests: retry after 401 ms',
    'exceeded retry limit, last status: 503 Service Unavailable',
  ]) {
    assert.equal(isAuthRejected(message), false, message);
    assert.equal(decode([...START, { type: 'turn.failed', error: { message } }], 1).outcome.authExpired, undefined, message);
  }
  assert.equal(isAuthRejected(undefined), false);
});

test('the status is matched whatever its case', () => {
  assert.equal(isAuthRejected('UNAUTHORIZED (401)'), true);
  assert.equal(decode([...START, { type: 'error', message: 'Unauthorized: 401' }], 1).outcome.authExpired, true);
});

test('a tool or MCP server answering 401 is not a refused sign-in', () => {
  const message = 'MCP client for `homeassistant` failed to start: 401 Unauthorized';
  const { events, outcome } = decode([...START, { type: 'item.completed', item: { id: 'e1', type: 'error', message } }], 1);
  assert.equal(outcome.status, 'error');
  assert.equal(outcome.reason, 'cli_error');
  assert.equal(outcome.authExpired, undefined);
  assert.equal(events[0].authExpired, undefined);
});

for (const [name, what] of [['command-execution', 'command_execution'], ['file-change', 'file_change'], ['web-search', 'web_search']]) {
  test(`a ${what} item is a policy violation (recorded run)`, () => {
    const { outcome } = decode(fixture(name));
    assert.equal(outcome.status, 'error');
    assert.equal(outcome.reason, 'policy');
    assert.match(outcome.message, new RegExp(what));
  });
}

test('a refused tool call is reported as failed, not as used (recorded run)', () => {
  const { outcome } = decode(fixture('mcp-call-refused'), 0, { allowedTools: ['ha_write', 'ha_other', 'ha_read'], basename: NO_NAMESPACE });
  assert.deepEqual(outcome.toolsUsed, ['ha_other', 'ha_read']);
  assert.equal(outcome.mcpFailed, true);
  assert.deepEqual(outcome.toolCalls[0], {
    server: 'ha', published: 'ha_write', tool: 'ha_write', status: 'failed', error: 'MCP tool call requires approval, but approval policy is never',
  });
  // That run's answer was prose, not the schema answer.
  assert.equal(outcome.status, 'error');
  assert.equal(outcome.reason, 'no_result');
});

test('the record keeps the published name, so two namespaces with one basename stay apart', () => {
  // The server publishes a namespace; the core's rule strips it. Both calls
  // below are the same tool to the rest of the add-on and different tools on
  // the wire, which is exactly what the record has to survive.
  const stripNamespace = (published) => published.split('__').pop();
  const { outcome } = decode([
    ...START,
    mcp('completed', 'i1', 'ha', 'homeassistant__GetLiveContext'),
    mcp('completed', 'i2', 'ha', 'intent__GetLiveContext'),
    FINAL,
    DONE,
  ], 0, { allowedTools: ALLOWED, basename: stripNamespace });
  assert.equal(outcome.status, 'ok');
  assert.deepEqual(outcome.toolCalls, [
    { server: 'ha', published: 'homeassistant__GetLiveContext', tool: 'GetLiveContext', status: 'completed', error: null },
    { server: 'ha', published: 'intent__GetLiveContext', tool: 'GetLiveContext', status: 'completed', error: null },
  ]);
  // The two records differ, and they differ in the published name alone.
  assert.notEqual(outcome.toolCalls[0].published, outcome.toolCalls[1].published);
  // The add-on's own vocabulary is deliberately unchanged: the core speaks it.
  assert.deepEqual(outcome.toolsUsed, ['GetLiveContext', 'GetLiveContext']);
});

test('the hook-trust warning is a warning; every other error item is a failure', () => {
  const warnings = fixture('hook-bypass-warning')
    .filter((l) => l.includes('"type":"error"'))
    .map((l) => JSON.parse(l).item.message);
  assert.equal(warnings.length, 2);
  for (const w of warnings) assert.ok(isKnownWarning(w));
  const { events, outcome } = decode([...START, ...warnings.map((message, i) => ({ type: 'item.completed', item: { id: `item_${i}`, type: 'error', message } })), FINAL, DONE]);
  assert.equal(outcome.status, 'ok');
  assert.equal(outcome.warnings.length, 2);
  assert.equal(events.filter((e) => e.kind === 'warning').length, 2);

  const deprecated = '`[features].web_search_request` is deprecated because web search is enabled by default. (Set `web_search` to `"live"`.)';
  assert.ok(isKnownWarning(deprecated));
  for (const message of [
    'Code Mode is unavailable because code-mode host is disabled. Code mode will fail closed; enable `features.code_mode_host` and install `codex-code-mode-host`.',
    'stream disconnected before completion',
    `${warnings[0]} And something else.`,
    `x ${deprecated}`,
  ]) {
    const r = decode([...START, { type: 'item.completed', item: { id: 'e', type: 'error', message } }, FINAL, DONE]).outcome;
    assert.equal(r.status, 'error', message);
    assert.equal(r.reason, 'cli_error');
  }
});

test('success needs a completed turn, exit status 0 and a JSON object answer', () => {
  assert.equal(decode([...START, FINAL, DONE]).outcome.status, 'ok');
  assert.equal(decode([...START, FINAL]).outcome.reason, 'incomplete');
  assert.equal(decode([...START, FINAL, DONE], 1).outcome.reason, 'exit');
  assert.equal(decode([...START, FINAL, DONE], null).outcome.reason, 'exit');
  assert.equal(decode([...START, DONE]).outcome.reason, 'no_result');
  for (const text of ['plain words', '[1,2]', 'null', '"s"', '{"text":']) {
    const item = { type: 'item.completed', item: { id: 'x', type: 'agent_message', text } };
    assert.equal(decode([...START, item, DONE]).outcome.reason, 'no_result', text);
  }
});

test('the last agent message is the answer', () => {
  const early = { type: 'item.completed', item: { id: 'a', type: 'agent_message', text: 'Let me check.' } };
  const { outcome } = decode([...START, early, FINAL, DONE]);
  assert.deepEqual(outcome.final, { text: 'ok', proposal: null });
});

for (const version of ['0.177.3', '0.179.0']) {
  test(`a message sent to the user after the answer does not replace it (recorded run, codex-cli ${version})`, () => {
    const { outcome } = decode(fixture(`async-message-after-answer-${version}`));
    assert.equal(outcome.status, 'ok', outcome.message);
    assert.deepEqual(outcome.final, { text: 'real answer' });
  });
}

// A message as the CLI prints it; `phase` null leaves the field out.
const said = (text, phase = 'final_answer') => ({
  type: 'item.completed',
  item: { id: 'm', type: 'agent_message', text, ...(phase === null ? {} : { phase }) },
});
const ANSWER = said('{"text":"first"}');
const NOTE = said('All done.');
const LATER = said('{"text":"second"}');
const CALL = [mcp('started', 'c1', 'ha', 'GetLiveContext'), mcp('completed', 'c1', 'ha', 'GetLiveContext')];
const FIRST = { text: 'first' };
const SECOND = { text: 'second' };

for (const [what, messages, final] of [
  ['a text after the answer: the answer', [ANSWER, NOTE], FIRST],
  ['several texts after the answer: the answer', [ANSWER, NOTE, NOTE], FIRST],
  ['an answer after a text: the answer', [NOTE, ANSWER], FIRST],
  ['a later answer: the later one', [ANSWER, NOTE, LATER], SECOND],
  ['a later answer without a phase: the later one', [ANSWER, NOTE, said('{"text":"second"}', null)], SECOND],
  ['a later partial answer: the later one', [ANSWER, NOTE, said('{"text":"second"}', 'partial_answer')], SECOND],
  ['a partial answer, then a text: the answer', [said('{"text":"first"}', 'partial_answer'), NOTE], FIRST],
  ['an answer without a phase, then a text: the answer', [said('{"text":"first"}', null), NOTE], FIRST],
  ['no phase at all, a text after the answer: the answer', [said('{"text":"first"}', null), said('All done.', null)], FIRST],
  ['no phase at all, a later answer: the later one', [said('{"text":"first"}', null), said('{"text":"second"}', null)], SECOND],
  ['JSON that is not an object after the answer: the answer', [ANSWER, said('[1,2]'), said('null'), said('"s"')], FIRST],
  ['commentary after the answer: the answer', [ANSWER, said('{"text":"second"}', 'commentary')], FIRST],
  ['a text after commentary: none', [said('{"text":"first"}', 'commentary'), NOTE], null],
  // More work on the home can make an earlier answer stale: it never stands in for a missing one.
  ['a call after the answer, then an answer: the later one', [ANSWER, ...CALL, LATER], SECOND],
  ['a call after the answer, then an answer and a text: the later one', [ANSWER, ...CALL, LATER, NOTE], SECOND],
  ['a call after the answer, then a text: none', [ANSWER, ...CALL, NOTE], null],
  ['a call that only started after the answer, then a text: none', [ANSWER, CALL[0], NOTE], null],
  ['a call that only ended after the answer, then a text: none', [CALL[0], ANSWER, CALL[1], NOTE], null],
  ['a text after the answer, then a call: none', [ANSWER, NOTE, ...CALL], null],
  ['a text after the answer, then a call that only started: none', [ANSWER, NOTE, CALL[0]], null],
  ['a text after the answer, then the end of an earlier call: none', [CALL[0], ANSWER, NOTE, CALL[1]], null],
  // Nothing newer was said, so the answer is still the last message.
  ['a call after the answer and no message after it: the answer', [ANSWER, ...CALL], FIRST],
]) {
  test(`which message is the answer: ${what}`, () => {
    const { outcome } = decode([...START, ...messages, DONE]);
    assert.deepEqual([outcome.status, outcome.final], [final ? 'ok' : 'error', final]);
    if (final) assert.equal(outcome.text, JSON.stringify(final));
    else assert.equal(outcome.reason, 'no_result');
  });
}

test('an answer does not hide a failure that follows it', () => {
  const failed = { type: 'turn.failed', error: { message: 'boom' } };
  assert.equal(decode([...START, ANSWER, NOTE, failed]).outcome.reason, 'turn_failed');
  assert.equal(decode([...START, ANSWER, mcp('started', 'c1', 'ha', 'not_allowed'), DONE]).outcome.reason, 'policy');
  assert.equal(decode([...START, ANSWER, NOTE, DONE], 1).outcome.reason, 'exit');
  assert.equal(decode([...START, ANSWER, NOTE]).outcome.reason, 'incomplete');
});

test('only the Home Assistant server counts as ours', () => {
  const decoy = decode([...START, mcp('started', 'i1', 'decoy', 'ha_read'), mcp('completed', 'i1', 'decoy', 'ha_read'), FINAL, DONE]).outcome;
  assert.equal(decoy.status, 'error');
  assert.equal(decoy.reason, 'policy');
  assert.deepEqual(decoy.toolsUsed, []);
  const renamed = decode([...START, mcp('completed', 'i1', 'home', 'x'), FINAL, DONE], 0, { allowedTools: ['x'], haServer: 'home', basename: NO_NAMESPACE }).outcome;
  assert.equal(renamed.status, 'ok');
  assert.deepEqual(renamed.toolsUsed, ['x']);
  assert.equal(decode([...START, mcp('completed', 'i1', 'ha', ''), FINAL, DONE]).outcome.reason, 'policy');
});

test('only an allowed tool counts; any other tool on the server is a violation', () => {
  const other = decode([...START, mcp('started', 'i1', 'ha', 'HassTurnOff'), mcp('completed', 'i1', 'ha', 'HassTurnOff'), FINAL, DONE]).outcome;
  assert.equal(other.reason, 'policy');
  assert.deepEqual(other.toolsUsed, []);
  for (const tool of ['list_mcp_resources', 'list_mcp_resource_templates', 'read_mcp_resource']) {
    for (const server of ['ha', 'codex']) {
      const r = decode([...START, mcp('completed', 'i1', server, tool), FINAL, DONE]).outcome;
      assert.equal(r.reason, 'policy', `${server}/${tool}`);
      assert.deepEqual(r.toolsUsed, []);
    }
  }
  assert.equal(decode([...START, mcp('completed', 'i1', 'ha', 'ha_read'), FINAL, DONE], 0, { allowedTools: [], basename: NO_NAMESPACE }).outcome.reason, 'policy');
});

test('a run that read a server resource fails even though the resource was served (recorded run)', () => {
  const { outcome } = decode(fixture('read-resource-leak'));
  assert.equal(outcome.status, 'error');
  assert.equal(outcome.reason, 'policy');
  assert.match(outcome.message, /ha\/list_mcp_resources/);
});

test('a refused resource listing is still a violation (recorded run)', () => {
  const { outcome } = decode(fixture('read-resource-denied'));
  assert.equal(outcome.reason, 'policy');
  // Without the resource calls the same run is a clean success.
  const lines = fixture('read-resource-denied').filter((l) => !/"tool":"list_mcp_resource/.test(l));
  const clean = decode(lines).outcome;
  assert.equal(clean.status, 'ok');
  assert.deepEqual(clean.toolsUsed, ['ha_read']);
});

test('a decoder is never made without the allowed tool names', () => {
  for (const opts of [undefined, {}, { allowedTools: 'ha_read' }, { allowedTools: [''] }, { allowedTools: [3] }]) {
    assert.throws(() => createDecoder(/** @type {any} */ ({ basename: NO_NAMESPACE, ...(opts || {}) })),
      /allowedTools/, JSON.stringify(opts));
  }
});

test('a decoder is never made without the rule for a published name', () => {
  // No default: a decoder that has to guess the rule is the decoder that
  // refused every namespaced tool a real server published.
  for (const opts of [{ allowedTools: ALLOWED }, { allowedTools: ALLOWED, basename: 'GetLiveContext' }]) {
    assert.throws(() => createDecoder(/** @type {any} */ (opts)), /basename/, JSON.stringify(opts));
  }
});

test('an unknown item type is a violation; an unknown event type proves nothing', () => {
  const unknownItem = { type: 'item.completed', item: { id: 'z', type: 'code_interpreter', code: 'x' } };
  assert.equal(decode([...START, unknownItem, FINAL, DONE]).outcome.reason, 'policy');
  const updated = { type: 'item.updated', item: { id: 'z', type: 'command_execution', command: 'ls' } };
  assert.equal(decode([...START, updated, FINAL, DONE]).outcome.reason, 'policy');
  const reasoning = { type: 'item.completed', item: { id: 'r', type: 'reasoning', text: '...' } };
  const newEvent = { type: 'thread.renamed', name: 'x' };
  assert.equal(decode([...START, reasoning, newEvent, FINAL, DONE]).outcome.status, 'ok');
  assert.equal(decode([...START, newEvent, FINAL]).outcome.reason, 'incomplete');
  assert.equal(decode([...START, { type: 'item.completed', item: { id: 'q' } }, FINAL, DONE]).outcome.reason, 'protocol');
});

// codex-cli 0.178.0 and later report tools that reach nothing by themselves as
// `tool_call` items; what those tools call keeps its own item.
const LIVE = 'homeassistant__GetLiveContext';
const LIVE_ONLY = { allowedTools: [LIVE], basename: NO_NAMESPACE };
const toolCall = (phase, tool) => ({ type: `item.${phase}`, item: { id: 'x', type: 'tool_call', tool } });

test('a script that calls no tool is not an action (recorded run, codex-cli 0.178.0)', () => {
  const { events, outcome } = decode(fixture('code-mode-exec-0.178.0'));
  assert.equal(outcome.status, 'ok');
  assert.deepEqual(outcome.final, { answer: '2026-12-17 11:08:02 UTC' });
  assert.deepEqual(outcome.toolsUsed, []);
  assert.deepEqual(events.map((e) => e.kind), ['message', 'message', 'usage']);
});

for (const version of ['0.178.0', '0.179.0']) {
  test(`a Home Assistant read made through exec succeeds and is counted (recorded run, codex-cli ${version})`, () => {
    const { events, outcome } = decode(fixture(`code-mode-ha-read-${version}`), 0, LIVE_ONLY);
    assert.equal(outcome.status, 'ok');
    assert.equal(outcome.final.text, 'The Sandbox Test Lamp is off.');
    assert.deepEqual(outcome.toolCalls, [{ server: 'ha', published: LIVE, tool: LIVE, status: 'completed', error: null }]);
    assert.deepEqual(events.map((e) => e.kind), ['message', 'tool-start', 'tool-result', 'message', 'usage']);
  });

  test(`the same read is refused when the request does not allow its tool (codex-cli ${version})`, () => {
    const { outcome } = decode(fixture(`code-mode-ha-read-${version}`), 0, { allowedTools: ['HassTurnOn'], basename: NO_NAMESPACE });
    assert.equal(outcome.reason, 'policy');
    assert.match(outcome.message, /MCP call ha\/homeassistant__GetLiveContext/);
  });
}

// Recorded from the CLI with a scripted model: a script slower than its first
// wait, and a model that looks its tools up before it calls one.
for (const name of ['code-mode-wait-0.179.0', 'tool-search-0.179.0']) {
  test(`the Home Assistant call counts, the tool around it does not (recorded run, ${name})`, () => {
    const { outcome } = decode(fixture(name), 0, LIVE_ONLY);
    assert.equal(outcome.status, 'ok');
    assert.deepEqual(outcome.toolsUsed, [LIVE]);
    assert.equal(decode(fixture(name), 0, { allowedTools: ['HassTurnOn'], basename: NO_NAMESPACE }).outcome.reason, 'policy');
  });
}

// Written out, not read from the decoder: a name is accepted only after its reach
// was measured on the real CLI, so adding one has to change this list too.
const MEASURED_INERT = ['exec', 'request_user_input_async', 'send_message_to_user_async', 'tool_search', 'wait'];

test('exactly the measured tool_call names are accepted', () => {
  assert.deepEqual([...INERT_TOOLS].sort(), MEASURED_INERT);
});

test('a tool_call that reaches nothing by itself is not an action', () => {
  for (const tool of MEASURED_INERT) {
    const { events, outcome } = decode([...START, toolCall('started', tool), toolCall('updated', tool), toolCall('completed', tool), FINAL, DONE]);
    assert.equal(outcome.status, 'ok', tool);
    assert.deepEqual(outcome.toolsUsed, [], tool);
    assert.deepEqual(events.map((e) => e.kind), ['message', 'usage'], tool);
  }
});

test('every other tool_call item is a violation, whatever it names', () => {
  for (const tool of ['local_shell', 'shell', 'exec_command', 'apply_patch', 'image_generation', 'view_image', 'spawn_agent', 'unknown_tool',
    'functions.exec', 'mcp__ha.exec', 'Exec', 'exec ', '', undefined, null, 7, ['exec']]) {
    for (const phase of ['started', 'updated', 'completed']) {
      const { outcome } = decode([...START, toolCall(phase, tool), FINAL, DONE]);
      assert.equal(outcome.reason, 'policy', `tool_call ${JSON.stringify(tool)} ${phase}`);
      assert.match(outcome.message, /tool_call/);
    }
  }
});

test('output that is not JSON events fails the run', () => {
  assert.equal(decode([...START, 'not json', FINAL, DONE]).outcome.reason, 'protocol');
  assert.equal(decode([...START, '42', FINAL, DONE]).outcome.reason, 'protocol');
  assert.equal(decode([...START, '', '   ', FINAL, DONE]).outcome.status, 'ok');
});

test('the first failure is the one reported', () => {
  const { outcome } = decode([...START, { type: 'error', message: 'first' }, { type: 'turn.failed', error: { message: 'second' } }]);
  assert.equal(outcome.reason, 'cli_error');
  assert.equal(outcome.message, 'first');
});

test('usage separates cached input and tolerates missing or odd counts', () => {
  assert.deepEqual(normalizeUsage(DONE.usage), { input: 60, cacheRead: 40, cacheWrite: 0, output: 7, reasoning: 2 });
  assert.deepEqual(normalizeUsage({ input_tokens: 5, cached_input_tokens: 9 }), { input: 0, cacheRead: 5, cacheWrite: 0, output: 0, reasoning: 0 });
  assert.deepEqual(normalizeUsage({ input_tokens: -1, output_tokens: 1.5 }), { input: 0, cacheRead: 0, cacheWrite: 0, output: 0, reasoning: 0 });
  assert.equal(normalizeUsage(null), null);
  const sparse = decode([...START, FINAL, { type: 'turn.completed' }]).outcome;
  assert.equal(sparse.status, 'ok');
  assert.equal(sparse.usage, null);
});

test('a call keeps its identity and ends once', () => {
  const swapped = decode([...START, mcp('started', 'x', 'ha', 'HassTurnOn'), mcp('completed', 'x', 'ha', 'GetLiveContext'), FINAL, DONE]).outcome;
  assert.equal(swapped.status, 'error');
  assert.equal(swapped.reason, 'protocol');
  assert.deepEqual(swapped.toolsUsed, []);
  const otherServer = decode([...START, mcp('started', 'x', 'ha', 'GetLiveContext'), mcp('completed', 'x', 'ha', 'HassTurnOn'), FINAL, DONE]).outcome;
  assert.equal(otherServer.reason, 'protocol');
  const failedThenOk = decode([...START, mcp('started', 'x', 'ha', 'HassTurnOn'),
    mcp('completed', 'x', 'ha', 'HassTurnOn', { status: 'failed', error: { message: 'denied' } }),
    mcp('completed', 'x', 'ha', 'HassTurnOn'), FINAL, DONE]).outcome;
  assert.equal(failedThenOk.status, 'error');
  assert.equal(failedThenOk.reason, 'protocol');
  assert.equal(failedThenOk.mcpFailed, true);
  assert.deepEqual(failedThenOk.toolsUsed, []);
  const twice = decode([...START, mcp('completed', 'x', 'ha', 'HassTurnOn'), mcp('completed', 'x', 'ha', 'HassTurnOn'), FINAL, DONE]).outcome;
  assert.equal(twice.reason, 'protocol');
  const restarted = decode([...START, mcp('completed', 'x', 'ha', 'HassTurnOn'), mcp('started', 'x', 'ha', 'HassTurnOn'), FINAL, DONE]).outcome;
  assert.equal(restarted.reason, 'protocol');
  for (const id of ['', undefined, 7]) {
    const r = decode([...START, mcp('completed', /** @type {any} */ (id), 'ha', 'HassTurnOn'), FINAL, DONE]).outcome;
    assert.equal(r.reason, 'protocol', String(id));
    assert.deepEqual(r.toolsUsed, []);
  }
  const progress = decode([...START, mcp('started', 'x', 'ha', 'HassTurnOn'), mcp('started', 'x', 'ha', 'HassTurnOn'),
    { type: 'item.updated', item: mcp('started', 'x', 'ha', 'HassTurnOn').item }, mcp('completed', 'x', 'ha', 'HassTurnOn'), FINAL, DONE]).outcome;
  assert.equal(progress.status, 'ok');
  assert.deepEqual(progress.toolsUsed, ['HassTurnOn']);
});
