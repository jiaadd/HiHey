/**
 * Server-only direct Apple verification. Supabase owns accounts, allowed SKUs,
 * diamond amounts and the unique transaction ledger. Product IDs configured in
 * hnopen are metadata, never payment proof or a source of wallet authority.
 */
import type { Row } from './backend.ts';
import { createAppleVerifier, AppleSignatureError } from './apple-iap.ts';
import type { AppleConfiguration, AppleDependencies } from './apple-iap.ts';

export interface VerifiedPurchase {
  transaction_id: string;
  product_id: string;
  app_account_token: string;
  bundle_id: string;
  environment: 'sandbox' | 'production';
  purchased_at: string;
}
export interface IAPVerifierOptions extends AppleDependencies {
  environment?: Record<string, string | undefined>;
  timeoutMilliseconds?: number;
}
export class IAPError extends Error {
  readonly code: string;
  readonly status: number;
  constructor(code: string, message: string, status: number) {
    super(message); this.name = 'IAPError'; this.code = code; this.status = status;
  }
}
const RECEIPT_LIMIT = 524_288;
const CLOCK_SKEW = 300_000;
const configured = () => new IAPError('configuration_required', 'Purchase verification is not configured.', 503);
const invalid = () => new IAPError('invalid_request', 'The purchase evidence is invalid.', 400);
const rejected = () => new IAPError('purchase_verification_failed', 'The purchase could not be verified. It has not been credited.', 400);
const unavailable = () => new IAPError('iap_unavailable', 'Purchase verification is temporarily unavailable. Please retry.', 503);
const uuid = (value: unknown): value is string => typeof value === 'string' && /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(value);
function text(value: unknown, maximum: number): value is string {
  return typeof value === 'string' && value.length > 0 && value.length <= maximum && !/[\u0000-\u0020\u007f]/u.test(value);
}
function setting(name: string, options: IAPVerifierOptions): string | undefined {
  return options.environment !== undefined ? options.environment[name] : Deno.env.get(name);
}
function timeout(options: IAPVerifierOptions): number {
  const value = options.timeoutMilliseconds ?? 20_000;
  if (!Number.isInteger(value) || value < 1 || value > 30_000) throw configured();
  return value;
}
async function configuration(options: IAPVerifierOptions): Promise<AppleConfiguration> {
  const keyID = setting('APPLE_IAP_KEY_ID', options);
  const issuerID = setting('APPLE_IAP_ISSUER_ID', options);
  const privateKey = setting('APPLE_IAP_PRIVATE_KEY', options)?.replace(/\\n/g, '\n').trim();
  const bundle = setting('IAP_BUNDLE_ID', options);
  const environment = setting('IAP_ENVIRONMENT', options);
  const appID = setting('APPLE_IAP_APP_APPLE_ID', options);
  if (!keyID || !/^[A-Z0-9]{10}$/.test(keyID) || !uuid(issuerID) || !text(bundle, 255) || !/^[A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)+$/.test(bundle) || environment !== 'sandbox' && environment !== 'production') throw configured();
  let appAppleID: number | undefined;
  if (appID !== undefined && appID !== '') {
    if (!/^[1-9]\d{0,15}$/.test(appID) || !Number.isSafeInteger(Number(appID))) throw configured();
    appAppleID = Number(appID);
  }
  if (environment === 'production' && appAppleID === undefined) throw configured();
  if (!privateKey || privateKey.length > 16_384 || !/^-----BEGIN PRIVATE KEY-----\n[A-Za-z0-9+/=\r\n]+\n-----END PRIVATE KEY-----$/.test(privateKey)) throw configured();
  const encoded = privateKey.slice('-----BEGIN PRIVATE KEY-----'.length, -'-----END PRIVATE KEY-----'.length).replace(/[\r\n]/g, '');
  try {
    const bytes = Uint8Array.from(atob(encoded), value => value.charCodeAt(0));
    const key = await crypto.subtle.importKey('pkcs8', bytes, { name: 'ECDSA', namedCurve: 'P-256' }, false, ['sign']);
    // Actually exercise the imported key; a PEM label alone does not prove ES256.
    await crypto.subtle.sign({ name: 'ECDSA', hash: 'SHA-256' }, key, new TextEncoder().encode('HiHey Apple IAP key readiness'));
  } catch { throw configured(); }
  return { keyID, issuerID: issuerID.toLowerCase(), privateKey: privateKey + '\n', bundle, environment, appAppleID };
}
async function bounded<T>(milliseconds: number, work: (signal: AbortSignal) => Promise<T>): Promise<T> {
  const controller = new AbortController();
  let timer: ReturnType<typeof setTimeout> | undefined;
  try {
    return await Promise.race([
      work(controller.signal),
      new Promise<never>((_resolve, reject) => { timer = setTimeout(() => { controller.abort(); reject(unavailable()); }, milliseconds); }),
    ]);
  } finally { clearTimeout(timer); controller.abort(); }
}
export async function purchaseReadiness(options: IAPVerifierOptions = {}, ledgerConfiguration?: Row): Promise<boolean> {
  try {
    return await bounded(timeout(options), async () => {
      const config = await configuration(options);
      if (ledgerConfiguration?.bundle_id !== config.bundle || ledgerConfiguration?.environment !== config.environment) return false;
      await createAppleVerifier(config, options);
      return true;
    });
  } catch { return false; }
}
function purchaseInput(actor: string, value: unknown) {
  if (!uuid(actor) || !value || typeof value !== 'object' || Array.isArray(value)) throw invalid();
  const payload = value as Row;
  if (Object.keys(payload).some(key => !['transaction_id', 'receipt', 'product_id', 'request_id'].includes(key))) throw invalid();
  if (!text(payload.transaction_id, 128) || !/^\d+$/.test(payload.transaction_id) || !text(payload.product_id, 200) || !/^[A-Za-z0-9._-]+$/.test(payload.product_id)) throw invalid();
  if (payload.request_id !== undefined && !text(payload.request_id, 128)) throw invalid();
  if (!text(payload.receipt, 4 * Math.ceil(RECEIPT_LIMIT / 3)) || payload.receipt.length % 4 !== 0 || !/^[A-Za-z0-9+/]+={0,2}$/.test(payload.receipt)) throw invalid();
  try {
    const decoded = atob(payload.receipt);
    if (!decoded.length || decoded.length > RECEIPT_LIMIT || btoa(decoded) !== payload.receipt) throw invalid();
  } catch { throw invalid(); }
  // This Base64 check only preserves the existing SK1 transport. No receipt or
  // signed fields from the client are parsed into trusted purchase facts.
  return { actor: actor.toLowerCase(), transactionID: payload.transaction_id, productID: payload.product_id };
}
function verifiedFacts(data: unknown, input: ReturnType<typeof purchaseInput>, config: AppleConfiguration): VerifiedPurchase {
  if (!data || typeof data !== 'object' || Array.isArray(data)) throw rejected();
  const facts = data as Row;
  if (facts.transactionId !== input.transactionID || facts.productId !== input.productID || !uuid(facts.appAccountToken) || facts.appAccountToken.toLowerCase() !== input.actor || facts.bundleId !== config.bundle || facts.environment !== (config.environment === 'sandbox' ? 'Sandbox' : 'Production')) throw rejected();
  if (facts.quantity !== 1 || facts.type !== 'Consumable' || facts.inAppOwnershipType !== 'PURCHASED' || facts.revocationDate !== undefined || facts.revocationReason !== undefined || facts.revocationType !== undefined || facts.revocationPercentage !== undefined || facts.expiresDate !== undefined) throw rejected();
  const validTime = (value: unknown): value is number => typeof value === 'number' && Number.isSafeInteger(value) && value >= Date.UTC(2001, 0, 1) && value <= Date.now() + CLOCK_SKEW;
  if (!validTime(facts.purchaseDate) || !validTime(facts.signedDate) || facts.purchaseDate > facts.signedDate + CLOCK_SKEW) throw rejected();
  return { transaction_id: input.transactionID, product_id: input.productID, app_account_token: input.actor, bundle_id: config.bundle, environment: config.environment, purchased_at: new Date(facts.purchaseDate).toISOString() };
}
/** Only service-only SQL may credit the enabled catalog once for these facts. */
export async function verifyPurchase(actorUUID: string, payload: Row, options: IAPVerifierOptions = {}): Promise<VerifiedPurchase> {
  const input = purchaseInput(actorUUID, payload);
  return bounded(timeout(options), async signal => {
    const config = await configuration(options);
    let verifier: Awaited<ReturnType<typeof createAppleVerifier>>;
    try { verifier = await createAppleVerifier(config, options); }
    catch { throw configured(); }
    let facts: unknown;
    try { facts = await verifier.verify(input.transactionID, signal); }
    catch (error) { if (error instanceof AppleSignatureError) throw rejected(); throw unavailable(); }
    return verifiedFacts(facts, input, config);
  });
}
