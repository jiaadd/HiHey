import { AppError, cors, env, failResponse, isUUID, json, readBody, rpc, social } from '../_shared/backend.ts';
import type { Row } from '../_shared/backend.ts';
import { completeMedia, hydrate, prepareMedia, signedPath } from '../_shared/media.ts';
import { finishAccountDeletion } from '../_shared/operations.ts';
import { realtimeTicket } from '../_shared/realtime.ts';
import { handleAuthAction, verifyAuthSession } from '../_shared/auth.ts';
import type { AuthIdentity } from '../_shared/auth.ts';
import { purchaseReadiness, verifyPurchase } from '../_shared/iap.ts';

const publicActions = new Set(['app.config', 'feed.list', 'posts.get', 'posts.publicShare', 'posts.shareLink', 'comments.list', 'courses.list', 'courses.get', 'profile.get']);
const actions = new Set([...publicActions, 'profile.self', 'profile.update', 'relations.list', 'relations.follow', 'relations.block', 'posts.like', 'posts.save', 'posts.share', 'posts.sharedGet', 'posts.sharing.update', 'posts.delete', 'comments.create', 'comments.delete', 'posts.publish', 'courses.progress', 'courses.unlock', 'conversations.list', 'conversations.get', 'conversations.open', 'conversations.respond', 'conversations.delete', 'conversations.remark', 'messages.list', 'messages.get', 'messages.send', 'messages.read', 'reports.create', 'settings.get', 'settings.update']);
const economyActions = new Set(['wallet.get', 'wallet.transactions', 'wallet.products', 'wallet.confirm', 'rewards.status', 'rewards.checkin']);
const practiceActions = new Set(['practice.plans.list', 'practice.plans.save', 'practice.plans.delete', 'practice.journal.list', 'practice.journal.save', 'practice.journal.delete']);
const authActions = new Set(['auth.continue', 'auth.login', 'auth.register', 'auth.verify', 'auth.resend', 'auth.forgot', 'auth.reset', 'auth.apple', 'auth.apple.link', 'auth.refresh', 'auth.logout']);
const adminActions = new Set(['admin.overview', 'admin.reports', 'admin.posts', 'admin.comments', 'admin.comment.approve', 'admin.comment.hide', 'admin.users', 'admin.report.update', 'admin.report.get', 'admin.post.hide', 'admin.post.approve', 'admin.post.reject', 'admin.user.ban', 'admin.courses', 'admin.course.save', 'admin.course.hide', 'admin.config.update']);

async function communityIdentity(identity: AuthIdentity): Promise<Row> {
  return await rpc('app_identity', { p_subject: identity.subject, p_name: identity.display_name ?? 'Yoga member', p_verified: identity.email_verified });
}
function decodeCursor(payload: Row): Row {
  if (typeof payload.cursor === 'string' && payload.cursor.startsWith('{')) {
    try { return { ...payload, cursor: JSON.parse(payload.cursor) }; } catch { throw new AppError('invalid_request', 'The page cursor is invalid.'); }
  }
  return payload;
}
async function shareURL(actor: string | null, id: unknown): Promise<string> {
  if (!isUUID(id)) throw new AppError('invalid_request', 'A post is required.');
  await social(actor, 'posts.shareLink', { id });
  const configuration = await social(null, 'app.config');
  const base = String(configuration.share_base_url ?? '');
  if (!base.startsWith('https://')) throw new AppError('configuration_required', 'Public sharing is not configured.', 503);
  const url = new URL(base); url.searchParams.set('id', id); return url.toString();
}
export async function handleRequest(req: Request): Promise<Response> {
  let headers: Record<string, string> = {};
  try {
    headers = cors(req);
    if (req.method === 'OPTIONS') return new Response(null, { status: 204, headers });
    if (req.method !== 'POST') throw new AppError('method_not_allowed', 'Use POST for this endpoint.', 405);
    const body = await readBody(req), action = String(body.action ?? '');
    if (!body.payload || typeof body.payload !== 'object' || Array.isArray(body.payload)) body.payload = {};
    const payload = decodeCursor(body.payload as Row);
    if (/^(gifts|inventory|devices)\./.test(action) || (action === 'settings.update' && 'notifications_enabled' in payload)) {
      throw new AppError('feature_removed', 'This feature is no longer available.', 410);
    }
    const authorization = req.headers.get('authorization') ?? '';
    const bearer = authorization.startsWith('Bearer ') ? authorization.slice(7) : undefined;
    if (authActions.has(action)) {
      const result = await handleAuthAction(action, payload, bearer);
      if (result.access_token) {
        const identity = await verifyAuthSession(String(result.access_token));
        const user = await communityIdentity(identity);
        return json({ data: { ...result, user: await hydrate({ ...user, email: identity.email, email_verified: identity.email_verified, auth_method: identity.auth_method }, String(user.id)) } }, 200, headers);
      }
      return json({ data: result }, 200, headers);
    }
    let identity: AuthIdentity | undefined, actor: string | null = null;
    if (bearer) { identity = await verifyAuthSession(bearer); actor = String((await communityIdentity(identity)).id); }
    if (!publicActions.has(action) && !actor) throw new AppError('unauthorized', 'Please sign in to continue.', 401);
    if (identity && !identity.email_verified && !publicActions.has(action) && !['session.get', 'profile.self', 'settings.get', 'account.delete'].includes(action)) throw new AppError('email_verification_required', 'Verify your email before continuing.', 403);
    if (action === 'session.get') return json({ data: { user: await hydrate({ ...await social(actor, 'profile.self'), email: identity!.email, email_verified: identity!.email_verified, auth_method: identity!.auth_method }, actor) } }, 200, headers);
    if (practiceActions.has(action)) return json({ data: await rpc('app_practice', { p_actor: actor, p_action: action, p_payload: payload }) }, 200, headers);
    if (economyActions.has(action)) {
      // Only this action verifies transaction evidence with Apple. The hnopen
      // platform supplies product IDs; SQL owns the catalog amounts and ledger.
      const trusted = action === 'wallet.confirm' ? await verifyPurchase(actor!, payload) : payload;
      const data = await rpc('app_economy', { p_actor: actor, p_action: action, p_payload: trusted });
      if (action === 'wallet.get') {
        const { iap_configuration, ...wallet } = data;
        const ledger = iap_configuration && typeof iap_configuration === 'object' && !Array.isArray(iap_configuration) ? iap_configuration as Row : undefined;
        return json({ data: { ...wallet, iap_ready: await purchaseReadiness({}, ledger) } }, 200, headers);
      }
      return json({ data }, 200, headers);
    }
    if (action === 'media.prepare') return json({ data: await prepareMedia(actor!, payload) }, 200, headers);
    if (action === 'media.complete') return json({ data: await completeMedia(actor!, payload) }, 200, headers);
    if (action === 'realtime.ticket') return json({ data: await realtimeTicket(actor!, payload, bearer!) }, 200, headers);
    if (action === 'account.delete') {
      const op = await social(actor, 'account.delete.prepare', payload);
      return json({ data: await finishAccountDeletion(String(op.operation_id), identity!.subject) }, 200, headers);
    }
    if (adminActions.has(action)) {
      if (action === 'admin.report.get') {
        if (!isUUID(payload.id) || Object.keys(payload).some(key => key !== 'id')) throw new AppError('invalid_request', 'Choose a report to review.');
        const result = await rpc('app_admin', { p_actor: actor, p_action: action, p_payload: payload });
        const { _report_attachments, ...details } = result;
        if (!Array.isArray(_report_attachments) || _report_attachments.length > 2) throw new AppError('service_unavailable', 'The report attachments are unavailable.', 503);
        const attachments = await Promise.all(_report_attachments.map(async value => {
          const file = value as Row;
          if (!file || typeof file.path !== 'string' || !isUUID(file.attachment_id)) throw new AppError('service_unavailable', 'The report attachments are unavailable.', 503);
          return { attachment_id: file.attachment_id, content_type: file.content_type, url: await signedPath(file.path, 300) };
        }));
        // Only the report-authorized SQL result supplies these paths. Ordinary
        // media.access never grants staff membership in a private conversation.
        return json({ data: { ...(await hydrate(details, actor) as Row), attachments } }, 200, headers);
      }
      if (action === 'admin.config.update') {
        if (Object.keys(payload).some(key => key !== 'share_base_url')) throw new AppError('feature_removed', 'This configuration is no longer available.', 410);
        for (const value of Object.values(payload)) if (value && (typeof value !== 'string' || !value.startsWith('https://'))) throw new AppError('invalid_request', 'Configuration links must use HTTPS.');
      }
      const result = await rpc('app_admin', { p_actor: actor, p_action: action, p_payload: payload });
      const hydrated = await hydrate(result, actor) as Row;
      if (action === 'admin.courses' && Array.isArray(result.items) && Array.isArray(hydrated.items)) {
        // The authorized course editor must reuse the existing owned media.
        // Preserve IDs only for this staff-only response, after normal per-file
        // authorization; public courses and private chat hydration stay unchanged.
        const mediaByCourse = new Map((result.items as Row[]).map(course => [String(course.id), {
          media_id: isUUID(course.media_id) ? course.media_id : null,
          thumbnail_media_id: isUUID(course.thumbnail_media_id) ? course.thumbnail_media_id : null,
        }]));
        for (const course of hydrated.items as Row[]) Object.assign(course, mediaByCourse.get(String(course.id)) ?? {});
      }
      return json({ data: hydrated }, 200, headers);
    }
    if (!actions.has(action)) throw new AppError('unknown_action', 'This action is unavailable.', 404);
    if (['posts.publicShare', 'posts.sharedGet', 'posts.sharing.update'].includes(action) && !isUUID(payload.id)) throw new AppError('invalid_request', 'A video is required.');
    if (action === 'posts.sharing.update' && typeof payload.enabled !== 'boolean') throw new AppError('invalid_request', 'Choose whether sharing is allowed.');
    if (action === 'posts.publish' && 'allow_sharing' in payload && typeof payload.allow_sharing !== 'boolean') throw new AppError('invalid_request', 'Choose whether sharing is allowed.');
    if (action === 'conversations.remark') {
      if (!isUUID(payload.id) || typeof payload.remark !== 'string' || Array.from(payload.remark.trim()).length > 40) {
        throw new AppError('invalid_request', 'Use a remark of up to 40 characters.');
      }
      payload.remark = payload.remark.trim();
    }
    if (action === 'posts.shareLink') return json({ data: { url: await shareURL(actor, payload.id) } }, 200, headers);
    // Check sharing configuration/visibility before recording a real share event.
    const url = action === 'posts.share' ? await shareURL(actor, payload.id) : undefined;
    let result = await social(actor, action, payload);
    if (action === 'app.config') result = { ...result, privacy_url: `${env('SUPABASE_URL')}/functions/v1/privacy` };
    if (url) result = { ...result, url };
    return json({ data: await hydrate(result, actor) }, 200, headers);
  } catch (error) { return failResponse(error, headers); }
}
if (import.meta.main) Deno.serve(handleRequest);
