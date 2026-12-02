/** Apple SDK integration; no client may select a library, API origin or root CA. */
import { APPLE_ROOT_CERTIFICATES } from './apple-root-certificates.ts';

export interface AppleConfiguration {
  keyID: string;
  issuerID: string;
  privateKey: string;
  bundle: string;
  environment: 'sandbox' | 'production';
  appAppleID?: number;
}
interface AppleClient {
  getTransactionInfo(transactionID: string): Promise<unknown>;
  makeFetchRequest(path: string, parameters: URLSearchParams, method: string, body: unknown, headers: Record<string, string>): Promise<Response>;
}
export interface AppleLibrary {
  AppStoreServerAPIClient: new (key: string, keyID: string, issuerID: string, bundle: string, environment: string) => AppleClient;
  SignedDataVerifier: new (roots: Uint8Array[], onlineChecks: boolean, environment: string, bundle: string, appAppleID?: number) => { verifyAndDecodeTransaction(jws: string): Promise<unknown> };
  Environment: { SANDBOX: string; PRODUCTION: string };
}
export interface AppleDependencies {
  /** Server-side test seam only; never populated from an HTTP payload. */
  loadAppleLibrary?: () => Promise<AppleLibrary>;
  fetch?: typeof globalThis.fetch;
}
export class AppleTransportError extends Error {}
export class AppleSignatureError extends Error {}
const RESPONSE_LIMIT = 65_536;
let libraryPromise: Promise<AppleLibrary> | undefined;
async function officialLibrary(): Promise<AppleLibrary> {
  // Literal versioned npm import is visible to the Supabase/Deno module graph.
  // Node boundary tests inject only this SDK loader; deployed callers do not.
  // @ts-ignore Supabase/Deno resolves npm: imports; offline Node tsc cannot.
  libraryPromise ??= import('npm:@apple/app-store-server-library@3.1.0').then(value => value as unknown as AppleLibrary).catch(error => { libraryPromise = undefined; throw error; });
  return libraryPromise;
}
const roots = APPLE_ROOT_CERTIFICATES.map(value => Uint8Array.from(atob(value), char => char.charCodeAt(0)));
let runtimePromise: Promise<void> | undefined;
async function checkCertificateRuntime(): Promise<void> {
  // Older Deno builds exposed X509Certificate while leaving methods unimplemented.
  // Exercise the exact primitives used by the official chain verifier before
  // readiness can enable Apple payment. A cloud runtime mismatch fails closed.
  runtimePromise ??= (async () => {
    // @ts-ignore Node built-in is supplied by Supabase/Deno and Node test runtime.
    const { X509Certificate } = await import('node:crypto');
    for (const bytes of roots) {
      const certificate = new X509Certificate(bytes);
      if (certificate.verify(certificate.publicKey) !== true || !certificate.ca || certificate.raw.byteLength !== bytes.byteLength || !certificate.toString().startsWith('-----BEGIN CERTIFICATE-----') || !certificate.subject || !certificate.issuer || !Number.isFinite(Date.parse(certificate.validFrom)) || !Number.isFinite(Date.parse(certificate.validTo))) throw new Error('Unsupported certificate runtime');
      void certificate.infoAccess;
    }
  })().catch(error => { runtimePromise = undefined; throw error; });
  return runtimePromise;
}
function record(value: unknown): Record<string, unknown> {
  if (!value || typeof value !== 'object' || Array.isArray(value)) throw new AppleTransportError();
  return value as Record<string, unknown>;
}
async function boundedResponse(response: Response, signal: AbortSignal): Promise<Response> {
  if (response.status >= 300 && response.status < 400 || !response.body || (response.headers.get('content-type') ?? '').split(';')[0].trim().toLowerCase() !== 'application/json') throw new AppleTransportError();
  const length = response.headers.get('content-length');
  if (length !== null && (!/^\d+$/.test(length) || Number(length) > RESPONSE_LIMIT)) throw new AppleTransportError();
  const reader = response.body.getReader();
  const chunks: Uint8Array[] = []; let bytes = 0;
  const cancel = () => { void reader.cancel().catch(() => undefined); };
  signal.addEventListener('abort', cancel, { once: true });
  try {
    while (true) {
      if (signal.aborted) throw new AppleTransportError();
      const part = await reader.read();
      if (signal.aborted) throw new AppleTransportError();
      if (part.done) break;
      bytes += part.value.byteLength;
      if (bytes > RESPONSE_LIMIT) { await reader.cancel(); throw new AppleTransportError(); }
      chunks.push(part.value);
    }
  } finally { signal.removeEventListener('abort', cancel); reader.releaseLock(); }
  const data = new Uint8Array(bytes); let offset = 0;
  for (const chunk of chunks) { data.set(chunk, offset); offset += chunk.byteLength; }
  try { record(JSON.parse(new TextDecoder('utf-8', { fatal: true }).decode(data))); }
  catch { throw new AppleTransportError(); }
  // The SDK consumes only status/ok/json; a native Response provides that shape
  // without importing node-fetch a second time or reimplementing Apple's JWT.
  return new Response(data, { status: response.status, headers: { 'Content-Type': 'application/json' } });
}
export async function createAppleVerifier(configuration: AppleConfiguration, dependencies: AppleDependencies = {}) {
  await checkCertificateRuntime();
  const library = await (dependencies.loadAppleLibrary ?? officialLibrary)();
  const environment = configuration.environment === 'sandbox' ? library.Environment.SANDBOX : library.Environment.PRODUCTION;
  // Refuse SDK enums that would skip cryptography (Xcode/LocalTesting).
  if (environment !== (configuration.environment === 'sandbox' ? 'Sandbox' : 'Production')) throw new Error('Unsupported Apple environment');
  const origin = configuration.environment === 'sandbox' ? 'https://api.storekit-sandbox.apple.com' : 'https://api.storekit.apple.com';
  const verifier = new library.SignedDataVerifier(roots, true, environment, configuration.bundle, configuration.appAppleID);
  // Construct once per verification operation; each override captures exactly
  // one immutable transaction ID and signal, with no shared mutable transport.
  return {
    async verify(transactionID: string, signal: AbortSignal): Promise<unknown> {
      class BoundedClient extends library.AppStoreServerAPIClient {
        override async makeFetchRequest(path: string, parameters: URLSearchParams, method: string, body: unknown, headers: Record<string, string>): Promise<Response> {
          if (path !== `/inApps/v1/transactions/${transactionID}` || parameters.toString() !== '' || method !== 'GET' || body !== undefined) throw new AppleTransportError();
          try {
            const response = await (dependencies.fetch ?? globalThis.fetch)(origin + path, { method: 'GET', headers, redirect: 'manual', cache: 'no-store', signal });
            return await boundedResponse(response, signal);
          } catch { throw new AppleTransportError(); }
        }
      }
      const client = new BoundedClient(configuration.privateKey, configuration.keyID, configuration.issuerID, configuration.bundle, environment);
      let data: unknown;
      try { data = await client.getTransactionInfo(transactionID); }
      catch { throw new AppleTransportError(); }
      const jws = record(data).signedTransactionInfo;
      if (typeof jws !== 'string' || !jws.length || jws.length > RESPONSE_LIMIT || !/^[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$/.test(jws)) throw new AppleTransportError();
      try { return await verifier.verifyAndDecodeTransaction(jws); }
      catch { throw new AppleSignatureError(); }
    },
  };
}
