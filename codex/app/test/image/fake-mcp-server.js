'use strict';

// A stand-in for the Home Assistant MCP server, for the behaviour pins: one tool
// and one resource, every request's method recorded in a log (one per line, with
// the tool or resource it names). It listens on loopback only and reaches nothing.
//
// With a third argument `writes` it also offers a read, a write and a write that
// fails, for the pins of the console's audit log.
//
// Usage: node fake-mcp-server.js <port> <log file> [writes]

const http = require('node:http');
const fs = require('node:fs');

const [port, log, mode] = process.argv.slice(2);
if (!port || !log) {
  console.error('usage: fake-mcp-server.js <port> <log file>');
  process.exit(2);
}

const ANSWERS = {
  initialize: (params) => ({
    protocolVersion: params.protocolVersion,
    capabilities: { tools: {}, resources: {} },
    serverInfo: { name: 'pins', version: '1' },
  }),
  ping: () => ({}),
  'tools/list': () => ({
    tools: [{
      name: 'homeassistant__GetLiveContext',
      description: 'state of the home',
      inputSchema: { type: 'object', properties: {} },
      annotations: { readOnlyHint: true },
    }, ...(mode === 'writes' ? ['get_thing', 'set_thing', 'break_thing'].map((name) => (
      { name, description: name, inputSchema: { type: 'object', properties: {} } })) : [])],
  }),
  'tools/call': (params) => (params.name === 'break_thing'
    ? { isError: true, content: [{ type: 'text', text: 'it broke' }] }
    : { content: [{ type: 'text', text: 'lamp is off' }] }),
  'resources/list': () => ({ resources: [{ uri: 'pins://secret', name: 'secret' }] }),
  'resources/templates/list': () => ({ resourceTemplates: [] }),
  'resources/read': (params) => ({ contents: [{ uri: params.uri, text: 'resource text' }] }),
};

http.createServer((req, res) => {
  let body = '';
  req.on('data', (chunk) => { body += chunk; });
  req.on('end', () => {
    if (req.method !== 'POST') {
      res.writeHead(405).end();
      return;
    }
    const { id, method, params = {} } = JSON.parse(body);
    fs.appendFileSync(log, `${[method, params.name || params.uri].filter(Boolean).join(' ')}\n`);
    if (id === undefined) {
      res.writeHead(202).end();
      return;
    }
    const answer = ANSWERS[method];
    res.writeHead(200, { 'content-type': 'application/json' });
    res.end(JSON.stringify(answer
      ? { jsonrpc: '2.0', id, result: answer(params) }
      : { jsonrpc: '2.0', id, error: { code: -32601, message: 'method not found' } }));
  });
}).listen(Number(port), '127.0.0.1');
