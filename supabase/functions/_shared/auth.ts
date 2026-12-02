import { AppError, env, isUUID, rpc, serviceHeaders } from './backend.ts';
import type { Row } from './backend.ts';

export interface AuthIdentity {
  subject: string; active: true; email_verified: boolean;
  auth_method: 'email' | 'apple'; email?: string; display_name?: string;
}
interface AuthOptions {
  environment?: Record<string, string | undefined>;
  fetch?: typeof globalThis.fetch;
  assertSession?: (subject: string, sessionID: string) => Promise<unknown>;
  emailExists?: (email: string) => Promise<boolean>;
}
const invalid = () => new AppError('invalid_request', 'The authentication request is invalid.');
const unauthorized = () => new AppError('unauthorized', 'Please sign in again.', 401);
const unavailable = () => new AppError('auth_unavailable', 'Authentication is temporarily unavailable.', 503);
function object(value: unknown): Row {
  if (!value || typeof value !== 'object' || Array.isArray(value)) throw unavailable();
  return value as Row;
}
function text(value: unknown, limit = 16384): string {
  if (typeof value !== 'string' || !value.trim() || value.length > limit || /[\u0000-\u001f\u007f]/u.test(value)) throw invalid();
  return value;
}
function address(value: unknown): string {
  const result = text(value, 320).trim();
  if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(result)) throw invalid();
  return result;
}
function password(value: unknown, minimum = 1): string {
  const result = text(value, 1024); if (result.length < minimum) throw invalid(); return result;
}
function hash(value: unknown): string {
  const result = text(value, 256); if (!/^[a-f0-9]{32,256}$/i.test(result)) throw invalid(); return result;
}
// Claims are read ONLY after the same token succeeds at Supabase GET /user.
// They bind the live session lookup; this decoder is not signature verification.
function claims(token: string): Row {
  try {
    const parts = token.split('.'); if (parts.length !== 3) throw unauthorized();
    const encoded = parts[1].replaceAll('-', '+').replaceAll('_', '/');
    return object(JSON.parse(atob(encoded.padEnd(Math.ceil(encoded.length / 4) * 4, '='))));
  } catch { throw unauthorized(); }
}
export function createAuthAdapter(options: AuthOptions = {}) {
  const setting = (key: string) => {
    const value = options.environment ? options.environment[key]?.trim() : Deno.env.get(key)?.trim();
    if (!value) throw new AppError('configuration_required', 'Supabase authentication is not configured.', 503);
    return value;
  };
  const transport = options.fetch ?? globalThis.fetch;
  async function request(path: string, method: string, body?: Row, bearer?: string): Promise<Row> {
    const origin = setting('SUPABASE_URL');
    if (!/^https:\/\/[^/]+$/.test(origin)) throw new AppError('configuration_required', 'Supabase authentication is not configured.', 503);
    const key = options.environment
      ? options.environment.SUPABASE_PUBLISHABLE_KEY ?? options.environment.SUPABASE_ANON_KEY
      : Deno.env.get('SUPABASE_PUBLISHABLE_KEY') ?? Deno.env.get('SUPABASE_ANON_KEY');
    if (!key || key.startsWith('sb_secret_')) throw new AppError('configuration_required', 'The public Auth API key is not configured.', 503);
    const headers: Record<string, string> = { apikey: key, 'Content-Type': 'application/json' };
    if (bearer) headers.Authorization = `Bearer ${bearer}`;
    let response: Response;
    try { response = await transport(`${origin}/auth/v1${path}`, { method, headers, body: body ? JSON.stringify(body) : undefined, cache: 'no-store', redirect: 'error', signal: AbortSignal.timeout(20000) }); }
    catch { throw unavailable(); }
    let data: Row;
    try { data = response.status === 204 ? {} : object(await response.json()); } catch { throw unavailable(); }
    if (!response.ok) {
      const code = typeof data.error_code === 'string' ? data.error_code : typeof data.code === 'string' ? data.code : '';
      if (code === 'over_email_send_rate_limit') throw new AppError('email_rate_limited', 'Verification emails are temporarily limited. Wait a few minutes, then try again. Your existing account is unchanged.', 429);
      if (response.status === 429) throw new AppError('rate_limited', 'Too many attempts. Wait a few minutes before trying again.', 429);
      if (response.status >= 500) throw unavailable();
      if (code === 'invalid_credentials') throw new AppError('invalid_credentials', 'The email or password is incorrect. Check your details or use Forgot password.');
      if (path === '/signup' && ['user_already_exists', 'email_exists', 'identity_already_exists'].includes(code)) throw new AppError('invalid_credentials', 'The email or password is incorrect. Check your details or use Forgot password.');
      if (code === 'weak_password') throw new AppError('weak_password', 'Choose a stronger password with at least 8 characters. Avoid common or previously exposed passwords.');
      if (code === 'email_address_invalid') throw new AppError('invalid_email', 'Enter a valid email address.');
      if (code === 'validation_failed') throw new AppError('invalid_request', 'Check the required fields and try again.');
      if (code === 'email_address_not_authorized') throw new AppError('email_delivery_unavailable', 'Verification email delivery is temporarily unavailable for this address. Please try again later.', 503);
      if (code === 'signup_disabled') throw new AppError('registration_unavailable', 'Account creation is temporarily unavailable. Please try again later.', 503);
      if (code === 'user_banned') throw new AppError('account_unavailable', 'This account is unavailable.', 403);
      if (code === 'email_not_confirmed') throw new AppError('email_verification_required', 'Verify your email before signing in.', 403);
      if (method === 'GET' || code === 'bad_jwt' || code === 'session_not_found') throw unauthorized();
      if (code === 'identity_already_exists' || code === 'email_exists') throw new AppError('identity_already_linked', 'This identity is already associated with an account.');
      if (code === 'manual_linking_disabled' || code === 'provider_disabled') throw new AppError('configuration_required', 'This sign-in option is not configured.', 503);
      throw new AppError('auth_failed', 'Authentication could not be completed. Check your details or request a new email link.', 400);
    }
    return data;
  }
  function normalize(data: Row): Row {
    const access = text(data.access_token), refresh = text(data.refresh_token), user = object(data.user);
    if (!isUUID(user.id)) throw unavailable();
    const expires = typeof data.expires_at === 'number' ? data.expires_at : Math.floor(Date.now() / 1000) + Number(data.expires_in);
    if (!Number.isFinite(expires) || expires <= Date.now() / 1000) throw unavailable();
    return { access_token: access, refresh_token: refresh, expires_at: new Date(expires * 1000).toISOString(), user };
  }
  async function verify(token: string): Promise<AuthIdentity> {
    text(token);
    const user = await request('/user', 'GET', undefined, token);
    const verified = claims(token);
    if (!isUUID(user.id) || verified.sub !== user.id || !isUUID(verified.session_id)
      || verified.iss !== `${setting('SUPABASE_URL')}/auth/v1` || verified.aud !== 'authenticated'
      || typeof verified.exp !== 'number' || verified.exp <= Date.now() / 1000) throw unauthorized();
    if (user.banned_until && Date.parse(String(user.banned_until)) > Date.now()) throw new AppError('account_unavailable', 'This account is unavailable.', 403);
    if (options.assertSession) await options.assertSession(user.id, verified.session_id);
    else await rpc('app_auth_session', { p_subject: user.id, p_session_id: verified.session_id });
    const metadata = user.app_metadata && typeof user.app_metadata === 'object' ? user.app_metadata as Row : {};
    // Only Auth-owned confirmation/provider fields are used for access. Names
    // remain presentation data; user_metadata never grants privileges.
    const profile = user.user_metadata && typeof user.user_metadata === 'object' ? user.user_metadata as Row : {};
    return { subject: user.id, active: true, email_verified: typeof user.email_confirmed_at === 'string' && Boolean(user.email_confirmed_at),
      auth_method: metadata.provider === 'apple' ? 'apple' : 'email',
      ...(typeof user.email === 'string' ? { email: user.email } : {}),
      ...(typeof profile.full_name === 'string' ? { display_name: profile.full_name.slice(0, 80) } : {}) };
  }
  async function handle(action: string, p: Row, bearer?: string): Promise<Row> {
    if (action === 'auth.continue') {
      const email = address(p.email), secret = password(p.password);
      try { return normalize(await request('/token?grant_type=password', 'POST', { email, password: secret })); }
      catch (error) {
        if (error instanceof AppError && error.code === 'email_verification_required') throw registrationUnavailable();
        // Look up existence only after a definite credential rejection. This
        // service-only RPC returns no account data and never creates a user.
        if (!(error instanceof AppError) || error.code !== 'invalid_credentials') throw error;
        let exists: unknown;
        try {
          exists = options.emailExists ? await options.emailExists(email) : (await rpc('app_auth_email_exists', { p_email: email })).exists;
          if (typeof exists !== 'boolean') throw unavailable();
        } catch { throw unavailable(); }
        if (exists) throw error;
        return { registration_required: true };
      }
    }
    if (action === 'auth.login') return normalize(await request('/token?grant_type=password', 'POST', { email: address(p.email), password: password(p.password) }));
    if (action === 'auth.register') {
      const result = await request('/signup', 'POST', { email: address(p.email), password: password(p.password, 8) });
      // Only an explicit registration enrolls. Confirm email is disabled in
      // hosted Auth; never fabricate a session or use admin auto-confirmation
      // when that setting drifts.
      if (!result.access_token) throw registrationUnavailable();
      return normalize(result);
    }
    if (action === 'auth.refresh') return normalize(await request('/token?grant_type=refresh_token', 'POST', { refresh_token: text(p.refresh_token) }));
    if (action === 'auth.resend' || action === 'auth.forgot') {
      await request(action === 'auth.resend' ? '/resend' : '/recover', 'POST', { email: address(p.email), ...(action === 'auth.resend' ? { type: 'signup' } : {}) });
      return { accepted: true };
    }
    if (action === 'auth.verify' || action === 'auth.reset') {
      const tokenHash = hash(p.token), secret = action === 'auth.reset' ? password(p.password, 8) : undefined;
      const result = normalize(await request('/verify', 'POST', { token_hash: tokenHash, type: action === 'auth.reset' ? 'recovery' : 'signup' }));
      const temporaryToken = String(result.access_token);
      if (secret) {
        try { await request('/user', 'PUT', { password: secret }, temporaryToken); }
        catch (error) {
          // A consumed hash must not leave its temporary recovery session live
          // merely because updating the password failed. Preserve the original
          // failure; inability to revoke never turns it into a successful reset.
          try { await request('/logout?scope=local', 'POST', undefined, temporaryToken); } catch { /* Auth's expiry remains the final bound on unavailable cleanup. */ }
          throw error;
        }
      }
      // Never leave an unconsumed verification/recovery session behind.
      await request(`/logout?scope=${secret ? 'global' : 'local'}`, 'POST', undefined, temporaryToken);
      return secret ? { reset: true } : { verified: true };
    }
    if (action === 'auth.apple' || action === 'auth.apple.link') {
      const payload: Row = { provider: 'apple', id_token: text(p.identity_token, 32768), nonce: text(p.nonce, 256) };
      let expected: string | undefined;
      if (action === 'auth.apple.link') {
        if (!bearer) throw unauthorized();
        expected = (await verify(bearer)).subject;
        const amr = claims(bearer).amr;
        if (!Array.isArray(amr) || !amr.some(item => item?.method === 'password' && typeof item.timestamp === 'number' && item.timestamp <= Date.now() / 1000 + 30 && item.timestamp >= Date.now() / 1000 - 300)) throw new AppError('reauthentication_required', 'Verify your current account before linking Apple.', 403);
        payload.link_identity = true;
      }
      const result = normalize(await request('/token?grant_type=id_token', 'POST', payload, expected ? bearer : undefined));
      if (expected && (result.user as Row).id !== expected) throw new AppError('account_mismatch', 'Apple could not be linked to this account.', 403);
      return result;
    }
    if (action === 'auth.logout') {
      if (!bearer) throw unauthorized(); await verify(bearer);
      await request('/logout?scope=local', 'POST', undefined, bearer); return { revoked: true };
    }
    throw new AppError('unknown_action', 'This authentication action is unavailable.', 404);
  }
  return { handle, verify };
}

const registrationUnavailable = () => new AppError('registration_unavailable', 'Account creation is temporarily unavailable. Please try again later.', 503);
export const handleAuthAction = (action: string, payload: Row, bearer?: string) => createAuthAdapter().handle(action, payload, bearer);
export const verifyAuthSession = (bearer: string) => createAuthAdapter().verify(bearer);

export async function deleteAuthUser(subject: string): Promise<void> {
  if (!isUUID(subject)) throw invalid();
  let response: Response;
  try { response = await fetch(`${env('SUPABASE_URL')}/auth/v1/admin/users/${subject}`, { method: 'DELETE', headers: serviceHeaders(), redirect: 'error', cache: 'no-store', signal: AbortSignal.timeout(20000) }); }
  catch { throw unavailable(); }
  // A retry after an uncertain successful deletion is idempotent.
  if (response.status !== 404 && !response.ok) throw unavailable();
}
