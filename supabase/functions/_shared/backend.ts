export type Row = Record<string, unknown>;
export class AppError extends Error {
  code: string; status: number;
  constructor(code: string, message: string, status = 400) { super(message); this.code = code; this.status = status; }
}
export function env(name: string): string {
  const value = Deno.env.get(name)?.trim();
  if (!value) throw new AppError('configuration_required', 'The service is not configured.', 503);
  return value;
}
export function serviceHeaders(): Record<string, string> {
  const key = Deno.env.get('SUPABASE_SECRET_KEY') ?? env('SUPABASE_SERVICE_ROLE_KEY');
  return { apikey: key, ...(key.startsWith('eyJ') ? { Authorization: `Bearer ${key}` } : {}), 'Content-Type': 'application/json' };
}
export async function internal(path: string, body: Row, method = 'POST'): Promise<unknown> {
  const response = await fetch(`${env('SUPABASE_URL')}${path}`, {
    method, headers: serviceHeaders(), body: JSON.stringify(body), redirect: 'error',
    signal: AbortSignal.timeout(20_000), cache: 'no-store',
  });
  const data = await response.json().catch(() => ({})) as Row;
  if (!response.ok) {
    const message = String(data.message ?? 'service_unavailable');
    const safe = /^[a-z_]{3,60}$/.test(message) ? message : 'invalid_request';
    throw new AppError(safe, errorMessage(safe), response.status >= 500 ? 503 : 400);
  }
  return data;
}
export async function rpc(name: 'app_rpc' | 'app_identity' | 'app_auth_session' | 'app_auth_email_exists' | 'app_economy' | 'app_worker' | 'app_admin' | 'app_practice', args: Row): Promise<Row> {
  return await internal(`/rest/v1/rpc/${name}`, args) as Row;
}
export const social = (actor: string | null, action: string, payload: Row = {}) => rpc('app_rpc', { p_actor: actor, p_action: action, p_payload: payload });
export const worker = (action: string, payload: Row = {}) => rpc('app_worker', { p_action: action, p_payload: payload });
export function errorMessage(code: string): string {
  const messages: Record<string, string> = {
    unauthorized: 'Please sign in to continue.', forbidden: 'This action is not allowed.',
    account_unavailable: 'This account is unavailable.', not_found: 'This content is unavailable.',
    conversation_unavailable: 'This conversation is unavailable.', request_not_accepted: 'The recipient must accept your request before you send more messages.',
    idempotency_conflict: 'This request identifier was already used for different content.',
    invalid_media: 'This attachment is invalid or has expired.', media_already_used: 'This attachment has already been used.',
    one_media_required: 'Choose one image or video for this post.', invalid_post: 'The shared video is unavailable.',
    rate_limited: 'Please wait before trying again.', private_content: 'Private content cannot be shared publicly.',
    sharing_disabled: 'The author has turned off sharing for this video.',
    configuration_required: 'This service is not configured.', payment_not_confirmed: 'The payment has not been confirmed.',
    email_verification_required: 'Verify your email before continuing.',
    insufficient_balance: 'You do not have enough diamonds. Recharge your wallet to continue.',
    course_locked: 'Unlock this class with diamonds before watching.',
    price_changed: 'The diamond price changed. Review it before unlocking.',
    feature_removed: 'This feature is no longer available.',
    practice_plan_limit: 'You can save up to 20 practice plans. Remove a plan before adding another.',
  };
  return messages[code] ?? 'The request could not be completed.';
}
export function json(data: unknown, status = 200, headers: HeadersInit = {}): Response {
  return Response.json(data, { status, headers: { 'Cache-Control': 'no-store, private, max-age=0', Pragma: 'no-cache', ...headers } });
}
export function failResponse(error: unknown, headers: HeadersInit = {}): Response {
  const e = error as { code?: string; message?: string; status?: number };
  const known = typeof e.code === 'string' && /^[a-z_]{3,60}$/.test(e.code);
  const code = known ? e.code! : 'service_unavailable';
  return json({ error: { code, message: known ? (e.message ?? errorMessage(code)) : 'The service is temporarily unavailable.' } }, known ? (e.status ?? 400) : 503, headers);
}
export async function readBody(req: Request): Promise<Row> {
  if (Number(req.headers.get('content-length') ?? 0) > 786432) throw new AppError('invalid_request', 'The request is too large.', 413);
  const reader = req.body?.getReader();
  let text = '', byteCount = 0; const decoder = new TextDecoder();
  if (reader) {
    try {
      while (true) {
        const { done, value } = await reader.read(); if (done) break;
        byteCount += value.byteLength;
        if (byteCount > 786432) { await reader.cancel(); throw new AppError('invalid_request', 'The request is too large.', 413); }
        text += decoder.decode(value, { stream: true });
      }
      text += decoder.decode();
    } finally { reader.releaseLock(); }
  }
  let body: unknown;
  try { body = JSON.parse(text); } catch { throw new AppError('invalid_request', 'A valid JSON request is required.'); }
  if (!body || typeof body !== 'object' || Array.isArray(body)) throw new AppError('invalid_request', 'A JSON object is required.');
  if ((body as Row).action !== 'wallet.confirm' && byteCount > 131072) throw new AppError('invalid_request', 'The request is too large.', 413);
  return body as Row;
}
export function cors(req: Request): Record<string, string> {
  const origin = req.headers.get('origin');
  if (!origin) return {};
  const allowed = [Deno.env.get('SUPABASE_URL'), 'https://hihey-yoga-video-share.sassyring6.chatgpt.site', ...(Deno.env.get('ALLOWED_WEB_ORIGINS') ?? '').split(',')].filter(Boolean);
  if (!allowed.includes(origin)) throw new AppError('forbidden', 'This origin is not allowed.', 403);
  return { 'Access-Control-Allow-Origin': origin, Vary: 'Origin', 'Access-Control-Allow-Headers': 'authorization, apikey, content-type', 'Access-Control-Allow-Methods': 'POST, OPTIONS' };
}
export async function requireJobSecret(req: Request): Promise<void> {
  const expected = env('WORKER_SECRET');
  const actual = (req.headers.get('authorization') ?? '').replace(/^Bearer /, '');
  const digest = async (text: string) => new Uint8Array(await crypto.subtle.digest('SHA-256', new TextEncoder().encode(text)));
  const [a, b] = await Promise.all([digest(actual), digest(expected)]);
  let difference = 0; for (let i = 0; i < a.length; i++) difference |= a[i] ^ b[i];
  if (difference !== 0) throw new AppError('unauthorized', 'Worker authentication is required.', 401);
}
export const isUUID = (v: unknown): v is string => typeof v === 'string' && /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(v);
export const base64url = (bytes: Uint8Array) => btoa(String.fromCharCode(...bytes)).replaceAll('+', '-').replaceAll('/', '_').replace(/=+$/, '');
export const encodeJSON = (data: unknown) => base64url(new TextEncoder().encode(JSON.stringify(data)));
export function pemBytes(pem: string): Uint8Array<ArrayBuffer> {
  return Uint8Array.from(atob(pem.replace(/-----[^-]+-----/g, '').replace(/\s/g, '')), c => c.charCodeAt(0));
}
