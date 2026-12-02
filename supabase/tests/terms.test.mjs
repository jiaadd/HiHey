import test from 'node:test';
import assert from 'node:assert/strict';
import { handlePrivacy } from '../functions/privacy/index.ts';
import { privacyPolicy } from '../functions/privacy/policy.ts';

const root = 'https://izhhhoaxcbgzvtrdzbhw.supabase.co/functions/v1/privacy';

test('Terms has a public read-only document URL distinct from the privacy policy', async () => {
  const response = handlePrivacy(new Request(`${root}/terms`));
  assert.equal(response.status, 200);
  assert.match(response.headers.get('content-type'), /^text\/plain; charset=utf-8$/i);
  assert.equal(response.headers.get('cache-control'), 'no-store');
  assert.equal(response.headers.get('x-content-type-options'), 'nosniff');
  const body = await response.text();
  assert.match(body, /^HALA TERMS OF USE\n/);
  assert.match(body, /https:\/\/izhhhoaxcbgzvtrdzbhw\.supabase\.co\/functions\/v1\/privacy/);
  assert.match(body, /hihey@yhxy\.com/);
  assert.notEqual(body, privacyPolicy);
  const trailing = handlePrivacy(new Request(`${root}/terms/?ref=review`));
  assert.equal(await trailing.text(), body);
});

test('Terms supports an empty HEAD response and rejects all write methods', async () => {
  const head = handlePrivacy(new Request(`${root}/terms`, { method: 'HEAD' }));
  assert.equal(head.status, 200);
  assert.equal(await head.text(), '');
  for (const method of ['POST', 'PUT', 'PATCH', 'DELETE', 'OPTIONS']) {
    const response = handlePrivacy(new Request(`${root}/terms`, { method }));
    assert.equal(response.status, 405, method);
    assert.equal(response.headers.get('allow'), 'GET, HEAD');
    assert.equal(await response.text(), 'Method not allowed.');
  }
});

test('adding Terms preserves the exact privacy response used by the native policy reader', async () => {
  for (const url of [root, `${root}/`, `${root}?ref=settings`]) {
    const response = handlePrivacy(new Request(url));
    assert.equal(response.status, 200);
    assert.equal(response.headers.get('content-type'), 'text/plain; charset=utf-8');
    assert.equal(response.headers.get('cache-control'), 'no-store');
    assert.equal(await response.text(), privacyPolicy);
  }
});
