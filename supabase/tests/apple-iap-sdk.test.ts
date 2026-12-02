/** Offline SDK/runtime tests: no request to Apple, purchase or wallet mutation. */
import assert from 'node:assert/strict';
import { Buffer } from 'node:buffer';
import { X509Certificate } from 'node:crypto';
import { Environment, SignedDataVerifier } from 'npm:@apple/app-store-server-library@3.1.0';
import certificates from './fixtures/apple-sdk-public-certificates.json' with { type: 'json' };
import { APPLE_ROOT_CERTIFICATES } from '../functions/_shared/apple-root-certificates.ts';
import { IAPError, purchaseReadiness, verifyPurchase } from '../functions/_shared/iap.ts';

Deno.test('official SDK validates its public synthetic chain with Deno X509 primitives', async () => {
  class ChainProbe extends SignedDataVerifier {
    async inspect() {
      return await this.verifyCertificateChain(this.rootCertificates,
        new X509Certificate(Buffer.from(certificates.LEAF_CERT_BASE64_ENCODED, 'base64')),
        new X509Certificate(Buffer.from(certificates.INTERMEDIATE_CA_BASE64_ENCODED, 'base64')),
        new Date(certificates.effective_date));
    }
  }
  // Offline synthetic trust exists only inside this test, never the adapter.
  const probe = new ChainProbe([Buffer.from(certificates.ROOT_CA_BASE64_ENCODED, 'base64')], false, Environment.SANDBOX, 'com.example');
  const key = await probe.inspect();
  assert.equal(Buffer.from(key.export({ type: 'spki', format: 'der' })).toString('base64'), certificates.LEAF_CERT_PUBLIC_KEY_BASE64_ENCODED);
});

Deno.test('production verifier roots reject the SDK synthetic chain before trusting a JWS', async () => {
  const header = Buffer.from(JSON.stringify({ alg: 'ES256', x5c: [certificates.LEAF_CERT_BASE64_ENCODED, certificates.INTERMEDIATE_CA_BASE64_ENCODED, certificates.ROOT_CA_BASE64_ENCODED] })).toString('base64url');
  const payload = Buffer.from(JSON.stringify({ bundleId: 'com.hihey.yogacommunity', environment: 'Sandbox', signedDate: Date.now() })).toString('base64url');
  const verifier = new SignedDataVerifier(APPLE_ROOT_CERTIFICATES.map(cert => Buffer.from(cert, 'base64')), true, Environment.SANDBOX, 'com.hihey.yogacommunity');
  await assert.rejects(verifier.verifyAndDecodeTransaction(`${header}.${payload}.${Buffer.alloc(64).toString('base64url')}`));
});

Deno.test('actual SDK signs the fixed API request and the adapter rejects an untrusted response JWS', async () => {
  const keys = await crypto.subtle.generateKey({ name: 'ECDSA', namedCurve: 'P-256' }, true, ['sign', 'verify']);
  const privateDER = Buffer.from(await crypto.subtle.exportKey('pkcs8', keys.privateKey));
  const privatePEM = `-----BEGIN PRIVATE KEY-----\n${privateDER.toString('base64')}\n-----END PRIVATE KEY-----\n`;
  const environment = {
    APPLE_IAP_KEY_ID: 'ABC123DE45', APPLE_IAP_ISSUER_ID: 'e11fb785-97b4-46ac-8668-c1ba7bd04b65',
    APPLE_IAP_PRIVATE_KEY: privatePEM, IAP_BUNDLE_ID: 'com.hihey.yogacommunity', IAP_ENVIRONMENT: 'sandbox',
  };
  const ledger = { bundle_id: environment.IAP_BUNDLE_ID, environment: 'sandbox' };
  assert.equal(await purchaseReadiness({ environment }, ledger), true);
  let requests = 0;
  const actor = 'f9c67850-cc51-4cab-ae22-a12becb00d73';
  const transactionID = '200000000000001';
  const header = Buffer.from(JSON.stringify({ alg: 'ES256', x5c: [certificates.LEAF_CERT_BASE64_ENCODED, certificates.INTERMEDIATE_CA_BASE64_ENCODED, certificates.ROOT_CA_BASE64_ENCODED] })).toString('base64url');
  const body = Buffer.from(JSON.stringify({ transactionId: transactionID, bundleId: environment.IAP_BUNDLE_ID, environment: 'Sandbox', appAccountToken: actor, productId: 'olmadivjathvlxvk', signedDate: Date.now(), purchaseDate: Date.UTC(2026, 0, 1), quantity: 1, type: 'Consumable', inAppOwnershipType: 'PURCHASED' })).toString('base64url');
  const jws = `${header}.${body}.${Buffer.alloc(64).toString('base64url')}`;
  const options = { environment, fetch: async (url: string | URL | Request, init?: RequestInit) => {
    requests += 1;
    assert.equal(url, `https://api.storekit-sandbox.apple.com/inApps/v1/transactions/${transactionID}`);
    const authorization = new Headers(init?.headers).get('Authorization');
    if (!authorization?.startsWith('Bearer ')) throw new Error('Missing SDK authorization');
    const [tokenHeader, tokenBody, signature] = authorization.slice(7).split('.');
    assert.equal(JSON.parse(Buffer.from(tokenHeader, 'base64url').toString()).kid, environment.APPLE_IAP_KEY_ID);
    const claims = JSON.parse(Buffer.from(tokenBody, 'base64url').toString());
    assert.equal(claims.iss, environment.APPLE_IAP_ISSUER_ID); assert.equal(claims.bid, environment.IAP_BUNDLE_ID);
    assert.equal(claims.aud, 'appstoreconnect-v1');
    assert.equal(await crypto.subtle.verify({ name: 'ECDSA', hash: 'SHA-256' }, keys.publicKey, Buffer.from(signature, 'base64url'), new TextEncoder().encode(`${tokenHeader}.${tokenBody}`)), true);
    return new Response(JSON.stringify({ signedTransactionInfo: jws }), { headers: { 'Content-Type': 'application/json' } });
  } };
  await assert.rejects(verifyPurchase(actor, { transaction_id: transactionID, product_id: 'olmadivjathvlxvk', receipt: Buffer.from('compatibility-receipt-only').toString('base64') }, options), (error: unknown) => error instanceof IAPError && error.code === 'purchase_verification_failed');
  assert.equal(requests, 1);
});
