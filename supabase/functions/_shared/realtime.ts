import { AppError, isUUID, social } from './backend.ts';
import type { Row } from './backend.ts';

export async function realtimeTicket(actor: string, payload: Row, bearer: string): Promise<Row> {
  if (!isUUID(payload.conversation_id)) throw new AppError('invalid_request', 'A conversation is required.');
  await social(actor, 'conversations.get', { id: payload.conversation_id });
  // app-api already verified this token against Supabase Auth and auth.sessions.
  // Realtime RLS separately checks the topic's membership and live session.
  // No independent token issuer or imported private signing key is needed.
  let expires: number;
  try {
    const part = bearer.split('.')[1].replaceAll('-', '+').replaceAll('_', '/');
    expires = JSON.parse(atob(part.padEnd(Math.ceil(part.length / 4) * 4, '='))).exp;
  } catch { throw new AppError('unauthorized', 'Please sign in again.', 401); }
  if (!Number.isFinite(expires) || expires <= Date.now() / 1000) throw new AppError('unauthorized', 'Please sign in again.', 401);
  return { access_token: bearer, expires_at: new Date(expires * 1000).toISOString(), channel: `conversation:${payload.conversation_id}` };
}
