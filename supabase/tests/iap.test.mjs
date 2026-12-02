import assert from 'node:assert/strict';
import { generateKeyPairSync } from 'node:crypto';
import { test } from 'node:test';
import { verifyPurchase, purchaseReadiness, IAPError } from '../functions/_shared/iap.ts';

// Only Apple's SDK is doubled; neither a purchase nor a wallet credit is made.
const actor = 'f9c67850-cc51-4cab-ae22-a12becb00d73';
const transactionID = '200000000000001';
const productID = 'olmadivjathvlxvk';
const pem = curve => generateKeyPairSync('ec', { namedCurve: curve, privateKeyEncoding: { type: 'pkcs8', format: 'pem' }, publicKeyEncoding: { type: 'spki', format: 'pem' } }).privateKey;
const environment = {
  APPLE_IAP_KEY_ID: 'ABC123DE45',
  APPLE_IAP_ISSUER_ID: 'e11fb785-97b4-46ac-8668-c1ba7bd04b65',
  APPLE_IAP_PRIVATE_KEY: pem('prime256v1'),
  IAP_BUNDLE_ID: 'com.hihey.yogacommunity',
  IAP_ENVIRONMENT: 'sandbox',
};
const ledger = { bundle_id: environment.IAP_BUNDLE_ID, environment: 'sandbox' };
const payload = { transaction_id: transactionID, product_id: productID, receipt: Buffer.from('synthetic-compatibility-receipt').toString('base64'), request_id: `apple-${transactionID}` };
const signedTransactionInfo = 'apple.signed.transaction';
const facts = {
  transactionId: transactionID, originalTransactionId: transactionID,
  productId: productID, appAccountToken: actor, bundleId: environment.IAP_BUNDLE_ID,
  environment: 'Sandbox', purchaseDate: Date.UTC(2026, 0, 1), signedDate: Date.now(),
  quantity: 1, type: 'Consumable', inAppOwnershipType: 'PURCHASED',
};
const code = expected => error => error instanceof IAPError && error.code === expected;
const json = (data, status = 200, headers = {}) => new Response(JSON.stringify(data), { status, headers: { 'Content-Type': 'application/json', ...headers } });
function sdk(overrides = {}) {
  const calls = [];
  class Client {
    constructor(...args) { calls.push(['client', ...args]); }
    async getTransactionInfo(id) {
      calls.push(['get', id]);
      const response = await this.makeFetchRequest(`/inApps/v1/transactions/${id}`, new URLSearchParams(), 'GET', undefined, { Authorization: 'Bearer SDK-generated-token', Accept: 'application/json' });
      if (!response.ok) throw { httpStatusCode: response.status };
      return response.json();
    }
  }
  class Verifier {
    constructor(...args) { calls.push(['verifier', ...args]); }
    async verifyAndDecodeTransaction(jws) {
      calls.push(['verify', jws]);
      if (overrides.signatureError) throw new Error('untrusted chain and secret receipt');
      if (overrides.signaturePending) return new Promise(() => {});
      return overrides.facts ?? facts;
    }
  }
  return { calls, loadAppleLibrary: async () => ({ AppStoreServerAPIClient: Client, SignedDataVerifier: Verifier, Environment: { SANDBOX: 'Sandbox', PRODUCTION: 'Production' } }) };
}
function options(overrides = {}) {
  const library = sdk(overrides);
  return { environment, ...library, fetch: async () => json({ signedTransactionInfo }), ...overrides };
}

test('readiness requires direct Apple credentials, a valid P-256 private key and matching ledger', async () => {
  const opts = options();
  assert.equal(await purchaseReadiness(opts, ledger), true);
  assert.equal(await purchaseReadiness(opts), false);
  for (const key of Object.keys(environment)) assert.equal(await purchaseReadiness({ ...opts, environment: { ...environment, [key]: '' } }, ledger), false, key);
  assert.equal(await purchaseReadiness({ ...opts, environment: { ...environment, APPLE_IAP_PRIVATE_KEY: pem('secp384r1') } }, ledger), false);
  assert.equal(await purchaseReadiness({ ...opts, environment: { ...environment, APPLE_IAP_PRIVATE_KEY: '-----BEGIN PRIVATE KEY-----\nZmFrZQ==\n-----END PRIVATE KEY-----' } }, ledger), false);
  assert.equal(await purchaseReadiness(opts, { ...ledger, bundle_id: 'other.bundle' }), false);
  assert.equal(await purchaseReadiness(opts, { ...ledger, environment: 'production' }), false);
  assert.equal(opts.calls.some(call => call[0] === 'get'), false);
});

test('production requires the real Apple app ID and never uses the platform app ID implicitly', async () => {
  const prodEnv = { ...environment, IAP_ENVIRONMENT: 'production' };
  const config = { ...ledger, environment: 'production' };
  assert.equal(await purchaseReadiness(options({ environment: prodEnv }), config), false);
  for (const id of ['0', '-1', '1.2', 'not-apple-id']) assert.equal(await purchaseReadiness(options({ environment: { ...prodEnv, APPLE_IAP_APP_APPLE_ID: id } }), config), false);
  const opts = options({ environment: { ...prodEnv, APPLE_IAP_APP_APPLE_ID: '1234567890' } });
  assert.equal(await purchaseReadiness(opts, config), true);
  assert.equal(opts.calls.find(call => call[0] === 'verifier').at(-1), 1234567890);
});

test('configuration rejects invalid key IDs, issuers, environments, bundles and timeout limits', async () => {
  for (const change of [{ APPLE_IAP_KEY_ID: 'key' }, { APPLE_IAP_ISSUER_ID: 'team-id' }, { IAP_ENVIRONMENT: 'Xcode' }, { IAP_ENVIRONMENT: 'automatic' }, { IAP_BUNDLE_ID: 'bad bundle' }, { APPLE_IAP_PRIVATE_KEY: environment.APPLE_IAP_PRIVATE_KEY + '\nsecret' }]) {
    await assert.rejects(verifyPurchase(actor, payload, options({ environment: { ...environment, ...change } })), code('configuration_required'));
  }
  for (const timeoutMilliseconds of [0, -1, 30001, 1.5]) await assert.rejects(verifyPurchase(actor, payload, options({ timeoutMilliseconds })), code('configuration_required'));
});

test('SDK import or constructor failure keeps readiness false and cannot return verified facts', async () => {
  const opts = options({ loadAppleLibrary: async () => { throw new Error('SDK unavailable'); } });
  assert.equal(await purchaseReadiness(opts, ledger), false);
  await assert.rejects(verifyPurchase(actor, payload, opts), code('configuration_required'));
});

test('SK1 uses the exact configured Apple API and SDK-generated authorization, not a provider or receipt post', async () => {
  const opts = options({ fetch: async (url, init) => {
    assert.equal(url, `https://api.storekit-sandbox.apple.com/inApps/v1/transactions/${transactionID}`);
    assert.equal(init.method, 'GET'); assert.equal(init.redirect, 'manual'); assert.equal(init.cache, 'no-store');
    assert.equal(init.headers.Authorization, 'Bearer SDK-generated-token'); assert.equal(init.body, undefined);
    assert.ok(init.signal instanceof AbortSignal);
    return json({ signedTransactionInfo });
  } });
  const result = await verifyPurchase(actor.toUpperCase(), payload, opts);
  assert.deepEqual(result, { transaction_id: transactionID, product_id: productID, app_account_token: actor, bundle_id: environment.IAP_BUNDLE_ID, environment: 'sandbox', purchased_at: '2026-01-01T00:00:00.000Z' });
  const constructor = opts.calls.find(call => call[0] === 'client');
  assert.equal(constructor[1], environment.APPLE_IAP_PRIVATE_KEY);
  assert.deepEqual(constructor.slice(2), [environment.APPLE_IAP_KEY_ID, environment.APPLE_IAP_ISSUER_ID, environment.IAP_BUNDLE_ID, 'Sandbox']);
  const verifier = opts.calls.find(call => call[0] === 'verifier');
  assert.equal(verifier[1].length, 3); assert.ok(verifier[1].every(cert => cert.byteLength > 400));
  assert.equal(verifier[2], true); assert.equal(verifier[3], 'Sandbox');
  assert.deepEqual(opts.calls.filter(call => call[0] === 'verify'), [['verify', signedTransactionInfo]]);
});

test('every Apple response passes official signed-data verification before any trusted facts are emitted', async () => {
  const opts = options({ signatureError: true });
  await assert.rejects(verifyPurchase(actor, payload, opts), error => code('purchase_verification_failed')(error) && !error.message.includes('secret'));
  assert.deepEqual(opts.calls.filter(call => call[0] === 'verify'), [['verify', signedTransactionInfo]]);
});

test('client signed data, identity, quantities and wallet fields are rejected before SDK or network', async () => {
  for (const change of [{ signed_transaction: 'client.forged.signature' }, { app_account_token: actor }, { amount: 99999 }, { diamonds: 99999 }, { quantity: 1 }, { callbackResult: 'invented' }, { user_id: actor }]) {
    const opts = options();
    await assert.rejects(verifyPurchase(actor, { ...payload, ...change }, opts), code('invalid_request'));
    assert.equal(opts.calls.length, 0);
  }
  await assert.rejects(verifyPurchase(actor, { transaction_id: transactionID, signed_transaction: 'client.forged.signature' }, options()), code('invalid_request'));
});

test('malformed and oversized compatibility receipts never reach Apple', async () => {
  for (const change of [{ receipt: '' }, { receipt: 'YQ=' }, { receipt: 'YQ==\n' }, { receipt: 'YR==' }, { receipt: 'a'.repeat(699056) }, { receipt: 'data:application/pkcs7-mime;base64,YQ==' }, { product_id: 'bad product' }, { product_id: '' }, { transaction_id: '1/../../2' }, { transaction_id: 123 }, { request_id: '' }]) {
    const opts = options();
    await assert.rejects(verifyPurchase(actor, { ...payload, ...change }, opts), code('invalid_request'));
    assert.equal(opts.calls.length, 0);
  }
  await assert.rejects(verifyPurchase('not-a-uuid', payload, options()), code('invalid_request'));
  await assert.rejects(verifyPurchase(actor, null, options()), code('invalid_request'));
});

test('trusted JWS must bind the exact transaction, product, account, bundle and environment', async () => {
  for (const change of [{ transactionId: '200000000000002' }, { transactionId: undefined }, { productId: 'another_sku' }, { productId: undefined }, { appAccountToken: 'f9c67850-cc51-4cab-ae22-a12becb00d74' }, { appAccountToken: undefined }, { bundleId: 'com.another.app' }, { environment: 'Production' }, { environment: 'sandbox' }]) {
    await assert.rejects(verifyPurchase(actor, payload, options({ facts: { ...facts, ...change } })), code('purchase_verification_failed'), JSON.stringify(change));
  }
});

test('only a single purchased consumable without revocation or subscription facts may credit', async () => {
  for (const change of [{ quantity: 2 }, { quantity: undefined }, { quantity: '1' }, { type: 'Non-Consumable' }, { type: undefined }, { inAppOwnershipType: 'FAMILY_SHARED' }, { inAppOwnershipType: undefined }, { revocationType: 'REFUND' }, { revocationPercentage: 100000 }, { revocationDate: Date.now() }, { revocationDate: 0 }, { revocationReason: 0 }, { expiresDate: Date.now() }]) {
    await assert.rejects(verifyPurchase(actor, payload, options({ facts: { ...facts, ...change } })), code('purchase_verification_failed'), JSON.stringify(change));
  }
});

test('purchase and signing times must be integer, plausible and correctly ordered', async () => {
  for (const change of [{ purchaseDate: '2026-01-01' }, { purchaseDate: 1 }, { purchaseDate: Date.now() + 600000 }, { purchaseDate: 1.5 }, { signedDate: undefined }, { signedDate: 1 }, { signedDate: Date.now() + 600000 }, { signedDate: Date.UTC(2025, 11, 1) }]) {
    await assert.rejects(verifyPurchase(actor, payload, options({ facts: { ...facts, ...change } })), code('purchase_verification_failed'), JSON.stringify(change));
  }
});

test('API transport never follows redirects, changes environment or exposes Apple error details', async () => {
  for (const handler of [async () => { throw new Error('private key and receipt'); }, async () => new Response(null, { status: 302, headers: { Location: 'https://other.example.test' } }), async () => json({ errorCode: 4040010, errorMessage: 'private response' }, 404), async () => json({ errorCode: 5000001 }, 500)]) {
    const calls = [];
    await assert.rejects(verifyPurchase(actor, payload, options({ fetch: async (...args) => { calls.push(args); return handler(); } })), error => error instanceof IAPError && !error.message.includes('private'));
    assert.equal(calls.length, 1); assert.match(calls[0][0], /^https:\/\/api\.storekit-sandbox\.apple\.com\//);
  }
});

test('response shape, content type and streaming size are bounded before SDK verification', async () => {
  for (const response of [new Response('<html/>', { headers: { 'Content-Type': 'text/html' } }), new Response('{broken', { headers: { 'Content-Type': 'application/json' } }), json({ code: 0 }), json({ signedTransactionInfo: '' }), json({ signedTransactionInfo: 'a'.repeat(65537) }), json({ signedTransactionInfo }, 200, { 'Content-Length': '100000' }), json({ signedTransactionInfo, padding: 'a'.repeat(70000) })]) {
    const opts = options({ fetch: async () => response });
    await assert.rejects(verifyPurchase(actor, payload, opts), error => error instanceof IAPError);
    assert.equal(opts.calls.filter(call => call[0] === 'verify').length, 0);
  }
});

test('timeout bounds stalled API bodies and signature verification without false success', async () => {
  const stalled = new ReadableStream({ start() {} });
  await assert.rejects(verifyPurchase(actor, payload, options({ timeoutMilliseconds: 15, fetch: async () => new Response(stalled, { headers: { 'Content-Type': 'application/json' } }) })), code('iap_unavailable'));
  await assert.rejects(verifyPurchase(actor, payload, options({ timeoutMilliseconds: 15, signaturePending: true })), code('iap_unavailable'));
});

test('production uses only its fixed Apple host and the same strict account verification', async () => {
  const urls = [];
  const opts = options({ environment: { ...environment, IAP_ENVIRONMENT: 'production', APPLE_IAP_APP_APPLE_ID: '1234567890' }, facts: { ...facts, environment: 'Production', appAccountToken: actor.toUpperCase() }, fetch: async url => { urls.push(url); return json({ signedTransactionInfo }); } });
  assert.equal((await verifyPurchase(actor, payload, opts)).environment, 'production');
  assert.deepEqual(urls, [`https://api.storekit.apple.com/inApps/v1/transactions/${transactionID}`]);
});

test('retry emits the same trusted identity, never a client or Apple-derived diamond amount', async () => {
  const opts = options({ facts: { ...facts, diamonds: 999999, amount: 1000000, balance: 1000000 } });
  const first = await verifyPurchase(actor, payload, opts);
  assert.deepEqual(await verifyPurchase(actor, payload, opts), first);
  assert.deepEqual(Object.keys(first).sort(), ['transaction_id', 'product_id', 'app_account_token', 'bundle_id', 'environment', 'purchased_at'].sort());
  assert.equal(opts.calls.filter(call => call[0] === 'get').length, 2);
  // Only Supabase's unique transaction ledger provides credit idempotency.
});
