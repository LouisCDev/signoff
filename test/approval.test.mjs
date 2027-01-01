import test from 'node:test';
import assert from 'node:assert/strict';
import { escape, page, parseRequest, readDecision } from '../src/approval.mjs';

test('requests are bounded and need a reason', () => {
  assert.deepEqual(parseRequest({ count: 2, reason: ' load test ' }), { count: 2, reason: 'load test' });
  for (const bad of [{}, { count: 6, reason: 'x' }, { count: 1.5, reason: 'x' }, { count: 1, reason: '  ' }]) assert.throws(() => parseRequest(bad));
});

test('a decision needs a token and a known choice', () => {
  assert.deepEqual(readDecision({ body: 'token=abc&decision=approve' }), { token: 'abc', decision: 'approve' });
  assert.deepEqual(readDecision({ body: Buffer.from('token=a&decision=reject').toString('base64'), isBase64Encoded: true }), { token: 'a', decision: 'reject' });
  assert.equal(readDecision({ body: 'decision=approve' }), null);
  assert.equal(readDecision({ body: 'token=a&decision=maybe' }), null);
});

test('the page escapes input', () => {
  assert.ok(!page('<x>', '').body.includes('<x>'));
  assert.equal(escape('"><script>').includes('<'), false);
});
