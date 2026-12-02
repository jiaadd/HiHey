import test from 'node:test';
import assert from 'node:assert/strict';

test('public privacy endpoint is readable without credentials and uses the supplied contact without placeholder copy', async () => {
  let handler;
  try { handler = (await import('../functions/privacy/index.ts')).handlePrivacy; } catch {}
  assert.equal(typeof handler, 'function', 'public privacy handler must exist');
  const response = handler(new Request('https://example.supabase.co/functions/v1/privacy'));
  assert.equal(response.status, 200);
  assert.match(response.headers.get('content-type'), /^text\/plain; charset=utf-8$/i);
  assert.equal(response.headers.get('cache-control'), 'no-store');
  const body = await response.text();
  assert.match(body, /hihey@yhxy\.com/);
  assert.doesNotMatch(body, /DRAFT|example\.com|placeholder|must be supplied/i);
  assert.match(body, /Practice plans and journal/);
  assert.match(body, /Settings.*Deletion of account/);
  assert.doesNotMatch(body, /2350398216|180480690|service_role|sb_secret_/);
});

test('privacy endpoint supports HEAD without a body and rejects writes', async () => {
  let handler;
  try { handler = (await import('../functions/privacy/index.ts')).handlePrivacy; } catch {}
  assert.equal(typeof handler, 'function', 'public privacy handler must exist');
  const head = handler(new Request('https://example.supabase.co/functions/v1/privacy', {method:'HEAD'}));
  assert.equal(head.status, 200); assert.equal(await head.text(), '');
  const write = handler(new Request('https://example.supabase.co/functions/v1/privacy', {method:'POST',body:'ignored'}));
  assert.equal(write.status, 405); assert.equal(write.headers.get('allow'), 'GET, HEAD');
});
