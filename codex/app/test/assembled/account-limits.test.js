'use strict';

// `limitsSource().read()` is what the core calls; see runner.test.js for why the
// adapter itself loads only in the assembled tree.

const test = require('node:test');
const assert = require('node:assert/strict');

const limits = require('../../adapter/limits.js');
const adapter = require('../../adapter/index.js');

test('the adapter hands the reason on to the core and keeps the answer otherwise', async (t) => {
  t.mock.method(limits, 'credentialEpoch', () => 'abc');
  const read = t.mock.method(limits, 'readAccountLimits', async () => { throw new Error('not signed in'); });
  const source = adapter.prompt.limitsSource({ apiKey: '', homeDir: '' });
  await assert.rejects(source.read(), { name: 'Error', message: 'not signed in' });
  read.mock.mockImplementation(async () => ({ mode: 'subscription', limits: [1] }));
  assert.deepEqual(await source.read(), [1]);
  read.mock.mockImplementation(async () => ({ mode: 'api_key', limits: [] }));
  assert.deepEqual(await source.read(), []);
});
