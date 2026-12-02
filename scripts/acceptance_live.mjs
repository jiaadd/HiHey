#!/usr/bin/env node
// Live acceptance through the same public app-api used by the native app.
// Credentials enter through stdin/environment and are never printed or written.
import { randomUUID } from 'node:crypto';

const help = `HiHey live two-account acceptance (Node 22+, no dependencies)

  node scripts/acceptance_live.mjs --stdin < /secure/location/config.json
  node scripts/acceptance_live.mjs             # environment variables

Prefer piping an in-memory JSON object to --stdin; do not put secrets in argv,
shell history, repository files, or captured tool output. JSON shape:
{
  "url": "https://PROJECT.supabase.co",
  "publishableKey": "sb_publishable_...",
  "dedicatedAccounts": true,
  "accounts": {
    "a": {"email": "...", "password": "...", "id": "confirmed-auth-uuid"},
    "b": {"email": "...", "password": "...", "id": "confirmed-auth-uuid"}
  },
  "options": {
    "preserveChat": true,
    "preserveCommunity": true,
    "community": true,
    "realtime": true,
    "allowExistingConversation": false,
    "logoutSessions": true
  }
}
Optional per-account displayName/bio update that account's profile. Omitted
values are re-saved unchanged. Accounts must already be email verified.

Environment: HIHEY_SUPABASE_URL, HIHEY_SUPABASE_PUBLIC_KEY,
HIHEY_ACCEPTANCE_A_EMAIL, _A_PASSWORD, _A_ID, _B_EMAIL, _B_PASSWORD, _B_ID;
HIHEY_ACCEPTANCE_DEDICATED=true is mandatory. Alternatively supply the whole
JSON object in HIHEY_ACCEPTANCE_CONFIG_JSON. Boolean options can be set using
HIHEY_ACCEPTANCE_PRESERVE_CHAT, _PRESERVE_COMMUNITY, _COMMUNITY, _REALTIME,
_ALLOW_EXISTING_CONVERSATION, _LOGOUT_SESSIONS.

Output: JSON Lines with checks, redacted identities, entity IDs, and a summary.
Exit: 0 all selected requirements passed; 1 live failure; 2 invalid config;
3 incomplete coverage (for example request/accept skipped on an existing pair).
No signup, SQL, admin API, payments, devices, or third-party accounts are used.
preserveChat=false hides BOTH accounts' history through conversations.delete;
the server retains persisted messages. preserveCommunity=false soft deletes the
single post created by this run. Defaults retain natural conversation/content.
Community submissions enter pending review. This runner checks author visibility,
replay and reader isolation without granting moderator access. Approval, public
engagement and comment review are reported as incomplete: review the retained
post in the admin queue, then verify those flows with the dedicated accounts.
`;

class AcceptanceError extends Error {
  constructor(code, extra = {}) { super(code); this.code = code; this.extra = extra; }
}
class APIError extends AcceptanceError {
  constructor(action, code, status) { super('api_error', { action, api_code: /^[a-z_]{3,60}$/.test(code) ? code : 'unrecognized_error', http_status: status }); }
}
const uuid = value => typeof value === 'string' && /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(value);
const ensure = (condition, code) => { if (!condition) throw new AcceptanceError(code); };
const sameID = (one, two) => String(one) === String(two);
const rows = data => { ensure(Array.isArray(data?.items), 'list_shape_invalid'); return data.items; };
const maskEmail = email => `${email.slice(0, 1)}***@${email.split('@')[1]}`;
const sleep = ms => new Promise(resolve => setTimeout(resolve, ms));

function configuration(raw) {
  ensure(raw && typeof raw === 'object' && !Array.isArray(raw), 'config_object_required');
  let origin;
  try { origin = new URL(raw.url); } catch { throw new AcceptanceError('config_https_origin_required'); }
  ensure(origin.protocol === 'https:' && !origin.username && !origin.password && !origin.search && !origin.hash && /^\/?$/.test(origin.pathname), 'config_https_origin_required');
  const key = raw.publishableKey;
  let publicJWT = false;
  try { publicJWT = JSON.parse(Buffer.from(key.split('.')[1], 'base64url').toString()).role === 'anon'; } catch { /* publishable keys are not JWTs */ }
  ensure(typeof key === 'string' && (key.startsWith('sb_publishable_') || publicJWT), 'config_public_key_required');
  ensure(raw.dedicatedAccounts === true, 'config_dedicated_accounts_confirmation_required');
  for (const label of ['a', 'b']) {
    const account = raw.accounts?.[label];
    ensure(account && typeof account.email === 'string' && /^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(account.email), `config_${label}_email_required`);
    ensure(typeof account.password === 'string' && account.password.length >= 8, `config_${label}_password_required`);
    ensure(uuid(account.id), `config_${label}_confirmed_id_required`);
    ensure(account.displayName === undefined || (typeof account.displayName === 'string' && account.displayName.trim().length > 0 && account.displayName.length <= 80), `config_${label}_display_name_invalid`);
    ensure(account.bio === undefined || (typeof account.bio === 'string' && account.bio.length <= 500), `config_${label}_bio_invalid`);
    account.id = account.id.toLowerCase();
  }
  ensure(raw.accounts.a.id !== raw.accounts.b.id && raw.accounts.a.email.toLowerCase() !== raw.accounts.b.email.toLowerCase(), 'config_distinct_accounts_required');
  const options = { preserveChat: true, preserveCommunity: true, community: true, realtime: true, allowExistingConversation: false, logoutSessions: true, ...raw.options };
  for (const value of Object.values(options)) ensure(typeof value === 'boolean', 'config_boolean_options_required');
  return { ...raw, url: origin.origin, options };
}

async function readConfiguration() {
  if (process.argv.includes('--stdin')) {
    let source = '';
    for await (const chunk of process.stdin) { source += chunk; ensure(Buffer.byteLength(source) <= 65536, 'config_input_too_large'); }
    try { return configuration(JSON.parse(source)); } catch (error) { if (error instanceof AcceptanceError) throw error; throw new AcceptanceError('config_json_invalid'); }
  }
  if (process.env.HIHEY_ACCEPTANCE_CONFIG_JSON) {
    try { return configuration(JSON.parse(process.env.HIHEY_ACCEPTANCE_CONFIG_JSON)); } catch (error) { if (error instanceof AcceptanceError) throw error; throw new AcceptanceError('config_json_invalid'); }
  }
  const env = process.env;
  const optionNames = { PRESERVE_CHAT: 'preserveChat', PRESERVE_COMMUNITY: 'preserveCommunity', COMMUNITY: 'community', REALTIME: 'realtime', ALLOW_EXISTING_CONVERSATION: 'allowExistingConversation', LOGOUT_SESSIONS: 'logoutSessions' };
  const options = {};
  for (const [suffix, name] of Object.entries(optionNames)) if (env[`HIHEY_ACCEPTANCE_${suffix}`] !== undefined) {
    ensure(['true', 'false'].includes(env[`HIHEY_ACCEPTANCE_${suffix}`]), 'config_boolean_options_required');
    options[name] = env[`HIHEY_ACCEPTANCE_${suffix}`] === 'true';
  }
  const account = label => ({ email: env[`HIHEY_ACCEPTANCE_${label}_EMAIL`], password: env[`HIHEY_ACCEPTANCE_${label}_PASSWORD`], id: env[`HIHEY_ACCEPTANCE_${label}_ID`] });
  return configuration({ url: env.HIHEY_SUPABASE_URL, publishableKey: env.HIHEY_SUPABASE_PUBLIC_KEY, dedicatedAccounts: env.HIHEY_ACCEPTANCE_DEDICATED === 'true', accounts: { a: account('A'), b: account('B') }, options });
}

class PrivateChannel {
  constructor(config, token, conversationID) {
    this.config = config; this.token = token; this.topic = `realtime:conversation:${conversationID}`;
    this.events = []; this.ref = 0; this.joined = false; this.waiters = new Set();
  }
  push(data) {
    this.events.push(data);
    for (const callback of [...this.waiters]) callback();
  }
  waitFor(predicate, timeout = 15000) {
    return new Promise((resolve, reject) => {
      const check = () => {
        const hit = this.events.find(predicate);
        if (hit) { finish(); resolve(hit); }
        else if (this.failed) { finish(); reject(new AcceptanceError(this.failed)); }
      };
      const finish = () => { clearTimeout(timer); this.waiters.delete(check); };
      const timer = setTimeout(() => { finish(); reject(new AcceptanceError('realtime_event_timeout')); }, timeout);
      this.waiters.add(check); check();
    });
  }
  send(event, payload) {
    ensure(this.ws?.readyState === WebSocket.OPEN, 'realtime_socket_not_open');
    const ref = String(++this.ref);
    this.ws.send(JSON.stringify({ topic: this.topic, event, payload, ref }));
    return ref;
  }
  async join(expected = 'ok') {
    const address = new URL('/realtime/v1/websocket', this.config.url);
    address.protocol = 'wss:'; address.searchParams.set('apikey', this.config.publishableKey); address.searchParams.set('vsn', '1.0.0');
    this.ws = new WebSocket(address);
    this.ws.addEventListener('message', event => {
      try { const data = JSON.parse(String(event.data)); if (data && typeof data === 'object') this.push(data); } catch { /* non-JSON is never evidence */ }
    });
    this.ws.addEventListener('error', () => { this.failed = 'realtime_socket_error'; this.push({ internal: 'socket_error' }); });
    this.ws.addEventListener('close', () => { this.failed = 'realtime_socket_closed'; this.push({ internal: 'socket_closed' }); });
    await new Promise((resolve, reject) => {
      const timer = setTimeout(() => reject(new AcceptanceError('realtime_connect_timeout')), 15000);
      this.ws.addEventListener('open', () => { clearTimeout(timer); resolve(); }, { once: true });
      this.ws.addEventListener('error', () => { clearTimeout(timer); reject(new AcceptanceError('realtime_socket_error')); }, { once: true });
    });
    const ref = this.send('phx_join', { ...(this.token ? { access_token: this.token } : {}), config: { private: true, broadcast: { ack: false, self: false } } });
    const reply = await this.waitFor(event => event.topic === this.topic && event.event === 'phx_reply' && String(event.ref) === ref);
    ensure(reply.payload?.status === expected, expected === 'ok' ? 'realtime_private_join_rejected' : 'realtime_guest_private_join_not_rejected');
    this.joined = expected === 'ok';
    if (this.joined) this.heartbeat = setInterval(() => {
      if (this.ws.readyState === WebSocket.OPEN) this.ws.send(JSON.stringify({ topic: 'phoenix', event: 'heartbeat', payload: {}, ref: String(++this.ref) }));
    }, 20000);
    return this;
  }
  changeCount() { return this.events.filter(event => event.topic === this.topic && event.event === 'broadcast' && event.payload?.event === 'messages_changed').length; }
  async changedSince(count) {
    await this.waitFor(event => event.topic === this.topic && event.event === 'broadcast' && event.payload?.event === 'messages_changed' && this.changeCount() > count);
    const last = this.events.filter(event => event.event === 'broadcast').at(-1);
    ensure(last.payload?.payload?.refresh === true, 'realtime_invalidation_payload_invalid');
    // Realtime may add its transport UUID to both meta.id and payload.id.
    // It is not an app message ID; permit it only when both copies match.
    const data = last.payload.payload;
    ensure(Object.keys(data).every(key => key === 'refresh' || (key === 'id' && uuid(data.id) && data.id === last.payload.meta?.id)), 'realtime_invalidation_leaks_content');
  }
  async leave() {
    const ref = this.send('phx_leave', {});
    const reply = await this.waitFor(event => event.topic === this.topic && event.event === 'phx_reply' && String(event.ref) === ref);
    ensure(reply.payload?.status === 'ok', 'realtime_unsubscribe_not_acknowledged');
    this.joined = false;
  }
  close() { clearInterval(this.heartbeat); this.ws?.close(1000); }
}

async function run(config) {
  const runID = randomUUID();
  const checks = [], tokens = {}, profiles = {}, channels = [];
  const entities = { accounts: { a: config.accounts.a.id, b: config.accounts.b.id }, messages: [] };
  let conversationID, postID, blocked = false, identitiesVerified = false, failed = false;
  const emit = (type, data) => process.stdout.write(`${JSON.stringify({ type, run_id: runID, ...data })}\n`);
  const pass = (check, detail = {}) => { checks.push({ check, status: 'pass' }); emit('check', { check, status: 'pass', ...detail }); };
  const skip = (check, reason) => { checks.push({ check, status: 'skip', reason }); emit('check', { check, status: 'skip', reason }); };
  async function api(label, action, payload = {}) {
    let response;
    try {
      response = await fetch(`${config.url}/functions/v1/app-api`, { method: 'POST', headers: { apikey: config.publishableKey, 'Content-Type': 'application/json', ...(tokens[label] ? { Authorization: `Bearer ${tokens[label]}` } : {}) }, body: JSON.stringify({ action, payload }), cache: 'no-store', redirect: 'error', signal: AbortSignal.timeout(30000) });
    } catch { throw new AcceptanceError('api_transport_failed', { action }); }
    let result;
    try { result = await response.json(); } catch { throw new AcceptanceError('api_non_json_response', { action, http_status: response.status }); }
    if (!response.ok || result?.error) throw new APIError(action, String(result?.error?.code ?? 'unknown_error'), response.status);
    ensure(result?.data && typeof result.data === 'object' && !Array.isArray(result.data), 'api_data_shape_invalid');
    return result.data;
  }
  async function denied(label, action, payload, expected) {
    try { await api(label, action, payload); } catch (error) {
      if (error instanceof APIError && expected.includes(error.extra.api_code)) return error.extra;
      throw error;
    }
    throw new AcceptanceError('authorization_denial_missing', { action });
  }
  async function inbox(label, requests) {
    const items = [], seen = new Set(); let cursor;
    do {
      const page = await api(label, 'conversations.list', { requests, ...(cursor ? { cursor } : {}) });
      const incoming = rows(page); items.push(...incoming);
      // The SQL may return a final cursor even for a short page; the next
      // empty page is authoritative. Bound traversal before any social writes.
      const next = page.next_cursor;
      if (!incoming.length || !next) break;
      ensure(typeof next === 'string' && !seen.has(next) && seen.size < 100, 'conversation_pagination_not_bounded');
      seen.add(next); cursor = next;
    } while (true);
    return items;
  }
  async function send(label, body, extra = {}) {
    const payload = { conversation_id: conversationID, client_id: randomUUID(), kind: 'text', body, ...extra };
    const message = await api(label, 'messages.send', payload);
    ensure(message.client_id === payload.client_id && message.body === body && message.sender_id === config.accounts[label].id, 'message_persistence_mismatch');
    ensure(/^\d+$/.test(String(message.id)), 'message_server_id_invalid');
    entities.messages.push({ id: String(message.id), sender_id: message.sender_id, client_id: message.client_id });
    return { payload, message };
  }
  async function assertHistory(label, expected) {
    const items = rows(await api(label, 'messages.list', { conversation_id: conversationID, limit: 100 }));
    for (const entry of expected) ensure(items.some(item => sameID(item.id, entry.message.id) && item.body === entry.message.body && item.sender_id === entry.message.sender_id && item.client_id === entry.message.client_id), 'message_history_missing_or_changed');
    for (let index = 1; index < items.length; index++) ensure(BigInt(items[index - 1].id) < BigInt(items[index].id), 'message_history_not_ascending');
    return items;
  }
  async function channel(label) {
    const ticket = await api(label, 'realtime.ticket', { conversation_id: conversationID });
    ensure(ticket.access_token === tokens[label] && ticket.channel === `conversation:${conversationID}` && Date.parse(ticket.expires_at) > Date.now(), 'realtime_ticket_mismatch');
    const connection = new PrivateChannel(config, ticket.access_token, conversationID); channels.push(connection);
    return await connection.join();
  }
  emit('start', { project_origin: config.url, identities: Object.fromEntries(['a', 'b'].map(label => [label, { email: maskEmail(config.accounts[label].email), id: config.accounts[label].id }])), options: config.options });
  try {
    // Login itself creates only the supplied account's temporary Auth session.
    // Both known IDs and verified emails must match before social mutations.
    for (const label of ['a', 'b']) {
      const account = config.accounts[label];
      const login = await api(null, 'auth.login', { email: account.email, password: account.password });
      ensure(typeof login.access_token === 'string' && login.access_token.length > 0, 'login_token_missing');
      tokens[label] = login.access_token;
      ensure(login.user?.id === account.id, 'login_known_identity_mismatch');
      const session = (await api(label, 'session.get')).user;
      ensure(session?.id === account.id && session.email?.toLowerCase() === account.email.toLowerCase() && session.email_verified === true, 'session_known_verified_identity_mismatch');
      profiles[label] = await api(label, 'profile.self');
      ensure(profiles[label].id === account.id, 'profile_known_identity_mismatch');
      pass(`auth_${label}_login_session_verified`, { user_id: account.id });
    }
    identitiesVerified = true;
    let existingPair;
    for (const label of ['a', 'b']) {
      const peer = config.accounts[label === 'a' ? 'b' : 'a'].id;
      for (const requests of [false, true]) for (const item of await inbox(label, requests)) {
        ensure(item.peer?.id === peer, 'dedicated_account_has_third_party_conversation');
        existingPair = item;
      }
    }
    ensure(!existingPair || config.options.allowExistingConversation, 'fresh_pair_required_existing_conversation_found');
    pass('dedicated_inboxes_contain_only_supplied_pair');
    for (const label of ['a', 'b']) {
      const account = config.accounts[label], peer = config.accounts[label === 'a' ? 'b' : 'a'].id;
      const updated = await api(label, 'profile.update', { display_name: account.displayName ?? profiles[label].display_name, bio: account.bio ?? profiles[label].bio, user_id: peer, actor: peer });
      ensure(updated.id === account.id && updated.display_name === (account.displayName ?? profiles[label].display_name) && updated.bio === (account.bio ?? profiles[label].bio), 'profile_update_actor_or_content_mismatch');
      const readback = await api(label, 'profile.self');
      ensure(readback.id === account.id && readback.display_name === updated.display_name && readback.bio === updated.bio, 'profile_update_not_persisted');
      profiles[label] = readback;
      pass(`profile_${label}_update_readback_identity_bound`, { user_id: account.id });
    }
    await denied('b', 'relations.list', { kind: 'blocked', user_id: config.accounts.a.id }, ['forbidden']);
    pass('other_account_blocklist_forbidden');
    let conversation = await api('a', 'conversations.open', { peer_id: config.accounts.b.id });
    ensure(uuid(conversation.id) && conversation.peer?.id === config.accounts.b.id, 'conversation_peer_mismatch');
    conversationID = conversation.id; entities.conversation_id = conversationID;
    const reciprocal = await api('b', 'conversations.open', { peer_id: config.accounts.a.id });
    ensure(reciprocal.id === conversationID && reciprocal.peer?.id === config.accounts.a.id, 'conversation_pair_not_unique');
    const entries = [];
    if (!existingPair) {
      ensure(conversation.state === 'pending' && conversation.initiator_id === config.accounts.a.id, 'new_conversation_not_pending');
      ensure(rows(await api('a', 'messages.list', { conversation_id: conversationID })).length === 0, 'new_pair_history_not_empty');
      await denied('a', 'conversations.respond', { id: conversationID, accept: true }, ['forbidden']);
      await denied('b', 'messages.send', { conversation_id: conversationID, client_id: randomUUID(), kind: 'text', body: 'Hi, I would love to chat.' }, ['request_not_accepted']);
      const intro = await send('a', "Hi! I'm getting back into a regular yoga routine. What kind of practice do you enjoy?"); entries.push(intro);
      await denied('a', 'messages.send', { conversation_id: conversationID, client_id: randomUUID(), kind: 'text', body: 'I hope your practice is going well.' }, ['request_not_accepted']);
      const requests = await inbox('b', true);
      ensure(requests.some(item => item.id === conversationID && item.state === 'pending' && sameID(item.last_message?.id, intro.message.id)), 'recipient_request_inbox_missing_intro');
      ensure(!(await inbox('b', false)).some(item => item.id === conversationID), 'pending_request_in_recipient_chat_inbox');
      conversation = await api('b', 'conversations.respond', { id: conversationID, accept: true });
      ensure(conversation.state === 'accepted', 'recipient_accept_not_persisted');
      pass('request_intro_recipient_inbox_accept', { conversation_id: conversationID, intro_message_id: String(intro.message.id) });
    } else {
      ensure(conversation.state === 'accepted', 'existing_pair_must_already_be_accepted');
      skip('request_intro_recipient_inbox_accept', 'existing_pair_already_accepted_requires_new_accounts_to_retest');
    }
    ensure(!(await inbox('b', true)).some(item => item.id === conversationID), 'accepted_request_still_in_requests');
    for (const label of ['a', 'b']) ensure((await inbox(label, false)).some(item => item.id === conversationID && item.state === 'accepted'), 'accepted_chat_inbox_missing');
    pass('accepted_pair_in_both_chat_inboxes');
    await denied(null, 'messages.list', { conversation_id: conversationID, actor: config.accounts.a.id }, ['unauthorized']);
    await denied(null, 'conversations.get', { id: conversationID, user_id: config.accounts.b.id }, ['unauthorized']);
    await denied(null, 'realtime.ticket', { conversation_id: conversationID }, ['unauthorized']);
    pass('guest_cannot_read_chat_or_get_realtime_ticket');

    const response = await send('b', 'Hi! I like gentle flow and a few minutes of breathing. What are you practicing today?', { sender_id: config.accounts.a.id, actor: config.accounts.a.id }); entries.push(response);
    const recipientList = await inbox('a', false);
    const receivedChat = recipientList.find(item => item.id === conversationID);
    ensure(receivedChat && Number(receivedChat.unread_count) >= 1 && sameID(receivedChat.last_message?.id, response.message.id) && receivedChat.last_message.sender_id === config.accounts.b.id, 'recipient_chat_list_unread_or_sender_mismatch');
    await assertHistory('a', entries);
    const read = await api('a', 'messages.read', { conversation_id: conversationID, message_id: String(response.message.id) });
    ensure(BigInt(read.read_id) >= BigInt(response.message.id), 'message_read_marker_not_advanced');
    ensure((await api('b', 'messages.get', { conversation_id: conversationID, id: String(response.message.id) })).read === true, 'sender_cannot_observe_read_receipt');
    ensure(Number((await inbox('a', false)).find(item => item.id === conversationID)?.unread_count) === 0, 'recipient_unread_not_cleared');
    pass('text_send_recipient_list_read_receipt', { message_id: String(response.message.id), sender_id: config.accounts.b.id });
    const duplicate = await api('b', 'messages.send', response.payload);
    ensure(sameID(duplicate.id, response.message.id), 'message_client_id_replay_created_new_id');
    const history = await assertHistory('b', [response]);
    ensure(history.filter(item => item.client_id === response.payload.client_id).length === 1, 'message_client_id_duplicate_persisted');
    await denied('b', 'messages.send', { ...response.payload, body: 'A different practice idea.' }, ['idempotency_conflict']);
    pass('message_client_id_replay_and_conflict', { message_id: String(response.message.id), client_id: response.payload.client_id });
    const answer = await send('a', "I'm planning a short morning stretch. A gentle flow sounds like a good way to start."); entries.push(answer);
    for (const label of ['a', 'b']) await assertHistory(label, entries);
    await api('b', 'messages.read', { conversation_id: conversationID, message_id: String(answer.message.id) });
    const lowerRead = await api('b', 'messages.read', { conversation_id: conversationID, message_id: String(response.message.id) });
    ensure(BigInt(lowerRead.read_id) >= BigInt(answer.message.id), 'read_marker_regressed');
    pass('both_accounts_history_and_monotonic_read');

    if (config.options.realtime && typeof WebSocket === 'function') {
      const recipient = await channel('b');
      pass('realtime_authenticated_private_join');
      const guest = new PrivateChannel(config, null, conversationID); channels.push(guest);
      await guest.join('error'); guest.close();
      pass('realtime_private_join_without_user_token_rejected');
      const before = recipient.changeCount();
      const next = await send('a', "A few slow sun salutations sound perfect. I'll try that tomorrow."); entries.push(next);
      await recipient.changedSince(before); await assertHistory('b', [next]);
      pass('realtime_broadcast_then_authorized_history', { message_id: String(next.message.id) });
      recipient.close();
      const reconnected = await channel('b');
      const beforeReconnect = reconnected.changeCount();
      const reconnectMessage = await send('a', 'Thanks for the suggestion. Hope you have a peaceful practice today!'); entries.push(reconnectMessage);
      await reconnected.changedSince(beforeReconnect); await assertHistory('b', [reconnectMessage]);
      pass('realtime_actual_reconnect_and_new_message', { message_id: String(reconnectMessage.message.id) });
      await reconnected.leave();
      const beforeLeave = reconnected.changeCount();
      const afterLeave = await send('a', 'I will let you know how the morning stretch goes.'); entries.push(afterLeave);
      await sleep(1500);
      ensure(reconnected.ws.readyState === WebSocket.OPEN && reconnected.changeCount() === beforeLeave, 'realtime_event_after_unsubscribe_or_socket_lost');
      await assertHistory('b', [afterLeave]); reconnected.close();
      pass('realtime_unsubscribe_ack_no_event_http_still_reads', { message_id: String(afterLeave.message.id), observation_ms: 1500 });
    } else skip('realtime_private_delivery_reconnect_unsubscribe', config.options.realtime ? 'native_websocket_unavailable' : 'disabled_by_configuration');

    const block = await api('b', 'relations.block', { user_id: config.accounts.a.id, enabled: true }); blocked = true;
    ensure(block.blocked === true, 'block_not_persisted');
    for (const label of ['a', 'b']) {
      await denied(label, 'messages.send', { conversation_id: conversationID, client_id: randomUUID(), kind: 'text', body: 'Wishing you a good day.' }, ['conversation_unavailable']);
      await denied(label, 'messages.list', { conversation_id: conversationID }, ['conversation_unavailable']);
      ensure(!(await inbox(label, false)).some(item => item.id === conversationID), 'blocked_chat_still_in_inbox');
    }
    await denied('a', 'realtime.ticket', { conversation_id: conversationID }, ['conversation_unavailable']);
    const unblock = await api('b', 'relations.block', { user_id: config.accounts.a.id, enabled: false }); blocked = false;
    ensure(unblock.blocked === false, 'unblock_not_persisted');
    for (const label of ['a', 'b']) await assertHistory(label, entries);
    const resumed = await send('b', 'Glad we can keep sharing yoga ideas here. Enjoy your practice!'); entries.push(resumed);
    await assertHistory('a', [resumed]);
    pass('block_both_send_read_denied_unblock_chat_resumed', { message_id: String(resumed.message.id) });

    if (config.options.community) {
      const publishPayload = { kind: 'post', body: 'Today I made time for a slower practice: a few gentle stretches, steady breathing, and a quiet moment before the day began. Small routines can make a real difference.', media_ids: [], request_id: randomUUID() };
      const post = await api('a', 'posts.publish', publishPayload);
      ensure(uuid(post.id) && post.author?.id === config.accounts.a.id && post.body === publishPayload.body && post.status === 'pending_review', 'community_post_not_persisted_for_review');
      postID = post.id; entities.post_id = postID; entities.post_request_id = publishPayload.request_id;
      ensure((await api('a', 'posts.publish', publishPayload)).id === postID, 'post_request_id_replay_created_new_post');
      await denied('a', 'posts.publish', { ...publishPayload, body: 'A changed routine.' }, ['idempotency_conflict']);
      const ownPost = await api('a', 'posts.get', { id: postID });
      ensure(ownPost.body === publishPayload.body && ownPost.status === 'pending_review', 'author_cannot_read_pending_submission');
      await denied('b', 'posts.get', { id: postID }, ['not_found']);
      ensure(rows(await api('a', 'feed.list', { kind: 'post', filter: 'mine', author_id: config.accounts.a.id })).some(item => item.id === postID), 'author_feed_missing_new_post');
      ensure(!rows(await api('b', 'feed.list', { kind: 'post', filter: 'popular', author_id: config.accounts.a.id })).some(item => item.id === postID), 'pending_submission_leaked_to_reader_feed');
      await denied('b', 'posts.like', { id: postID, enabled: true }, ['not_found']);
      await denied('b', 'posts.save', { id: postID, enabled: true }, ['not_found']);
      for (const label of ['a', 'b']) {
        await denied(label, 'comments.create', { post_id: postID, body: 'A question for the review fixture.', request_id: randomUUID() }, ['not_found']);
      }
      await denied('b', 'posts.delete', { id: postID, user_id: config.accounts.a.id, actor: config.accounts.a.id }, ['not_found']);
      ensure((await api('a', 'posts.get', { id: postID })).status === 'pending_review', 'other_account_changed_authors_submission');
      ensure((await api('b', 'relations.follow', { user_id: config.accounts.a.id, enabled: true })).following === true, 'follow_not_persisted');
      ensure((await api('b', 'profile.get', { id: config.accounts.a.id })).following === true, 'profile_does_not_reflect_follow');
      ensure(rows(await api('a', 'relations.list', { kind: 'followers' })).some(item => item.id === config.accounts.b.id), 'author_followers_missing_other_account');
      pass('community_pending_submission_replay_visibility_follow_owner_isolation', { post_id: postID });
      skip('community_approval_public_engagement_comment_review', config.options.preserveCommunity
        ? 'A moderator must review the retained post in the admin queue. Then use the dedicated accounts to verify public like/save and pending comment approval, reporting and deletion. This runner never approves content.'
        : 'The pending test post will be deleted during cleanup. Retain a dedicated submission, review it in the admin queue, then verify public engagement and comment review with the dedicated accounts. This runner never approves content.');
    } else skip('community_publish_replay_feed_like_save_comment_follow_owner_isolation', 'disabled_by_configuration');
  } catch (error) {
    failed = true;
    emit('failure', { status: 'fail', code: error instanceof AcceptanceError ? error.code : 'unexpected_runner_error', ...(error instanceof AcceptanceError ? error.extra : {}), entities });
  } finally {
    for (const connection of channels) connection.close();
    if (identitiesVerified && blocked) {
      try { await api('b', 'relations.block', { user_id: config.accounts.a.id, enabled: false }); pass('cleanup_unblock_after_interruption'); }
      catch (error) { failed = true; emit('failure', { code: 'cleanup_unblock_failed', ...(error instanceof AcceptanceError ? error.extra : {}) }); }
    }
    if (identitiesVerified && conversationID && !config.options.preserveChat) {
      for (const label of ['a', 'b']) try { await api(label, 'conversations.delete', { id: conversationID }); pass(`cleanup_${label}_own_chat_hidden`); }
      catch (error) { failed = true; emit('failure', { code: 'cleanup_hide_chat_failed', ...(error instanceof AcceptanceError ? error.extra : {}) }); }
    }
    if (identitiesVerified && postID && !config.options.preserveCommunity) {
      try { await api('a', 'posts.delete', { id: postID }); pass('cleanup_own_post_soft_deleted'); }
      catch (error) { failed = true; emit('failure', { code: 'cleanup_delete_post_failed', ...(error instanceof AcceptanceError ? error.extra : {}) }); }
    }
    if (config.options.logoutSessions) for (const label of ['a', 'b']) if (tokens[label]) {
      try { const loggedOut = await api(label, 'auth.logout'); ensure(loggedOut.revoked === true, 'logout_not_revoked'); await denied(label, 'session.get', {}, ['unauthorized']); pass(`auth_${label}_logout_session_revoked`); }
      catch (error) { failed = true; emit('failure', { code: 'logout_or_session_revocation_failed', ...(error instanceof AcceptanceError ? error.extra : {}) }); }
    }
    const incomplete = checks.some(check => check.status === 'skip');
    emit('summary', { status: failed ? 'failed' : incomplete ? 'incomplete' : 'passed', passed_checks: checks.filter(check => check.status === 'pass').length, skipped_checks: checks.filter(check => check.status === 'skip'), entities, retained_chat: config.options.preserveChat, retained_post: config.options.preserveCommunity && Boolean(postID), not_tested: ['signup_or_email_delivery', 'ios_ui_and_account_switch_cache', 'chat_media_attachments', 'nonmember_signed_in_private_channel_requires_an_additional_dedicated_account', 'existing_realtime_channel_revocation_after_block', 'apns_delivery', 'payments_or_storekit', 'video_publish_or_review'] });
    process.exitCode = failed ? 1 : incomplete ? 3 : 0;
  }
}

if (process.argv.includes('--help') || process.argv.includes('-h')) process.stdout.write(help);
else {
  try { await run(await readConfiguration()); }
  catch (error) { process.stderr.write(`${JSON.stringify({ type: 'configuration_failure', code: error instanceof AcceptanceError ? error.code : 'invalid_configuration' })}\n`); process.exitCode = 2; }
}
