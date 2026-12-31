require('tsx/cjs');
const { test, mock } = require('node:test');
const assert = require('node:assert/strict');
const { withRequestLogging, recordProblemCode } = require('../src/interfaces/http/request-logging.ts');
const { logEvent } = require('../src/infrastructure/observability/logger.ts');

test('logs safe route metadata and a request ID for problem responses', async () => {
  const lines = [];
  const warn = mock.method(console, 'warn', (line) => lines.push(JSON.parse(line)));
  try {
    const handler = withRequestLogging('/v1/items/[id]', async () => {
      logEvent('warn', 'test.context');
      return recordProblemCode(Response.json({ private: 'secret' }, { status: 401 }), 'TOKEN_INVALID');
    });
    const response = await handler(new Request('https://example.com/v1/items/private-id?token=secret'));
    assert.equal(response.status, 401);
    assert.ok(response.headers.get('x-request-id'));
    assert.equal(lines[0].requestId, response.headers.get('x-request-id'));
    assert.equal(lines[1].code, 'TOKEN_INVALID');
    assert.equal(lines[1].route, '/v1/items/[id]');
    assert.equal(JSON.stringify(lines).includes('secret'), false);
    assert.equal(JSON.stringify(lines).includes('private-id'), false);
  } finally { warn.mock.restore(); }
});