# App API contract

English native UIKit app. All content/media reads use ephemeral URLSession with no URLCache and reload from server. Credentials alone use Keychain. Owned community starter accounts contain licensed stock content; no bundled/offline fixture feed is used.

`POST <SUPABASE_URL>/functions/v1/app-api` body `{ "action": "feed.list", "payload": {} }`. Header `apikey` publishable key, `Authorization: Bearer <Supabase Auth access token>` when signed in. Edge validates Supabase Auth identity and live auth.sessions per request; a client user ID is never an identity proof. Public reads are explicit. Responses `{ "data": { ... } }` or `{ "error": { "code": "...", "message": "English message" } }`. Lists use `data.items`, `data.next_cursor`. IDs are UUID strings. All snake_case. Date ISO8601 UTC. Native APIClient is @MainActor and returns `[String: Any]`; `list` unwraps items. `Row` aliases `[String: Any]`. Dictionary extensions `.text(key)`, `.number(key)`, `.flag(key)`, `.rows(key)`, `.object(key)` are supplied by Core.

## Native shared surfaces

- `APIClient.shared.call(_ action: String, _ payload: Row = [:]) async throws -> Row`; `list` returns `[Row]`; `upload(data: Data, mimeType: String, purpose: String, conversationID: String? = nil) async throws -> Row` returns media `id` and short-lived `url`.
- `SessionStore.shared.user: Row?`, `.isSignedIn`, `.accessToken`; login/restore clears account UI and emits `.sessionChanged`; `.contentChanged`, `.messagesChanged` notifications available.
- `BaseViewController.showError(_ error: Error)`, `.requireLogin(_ action: @escaping () -> Void)`; `AppCoordinator.shared.showLogin(from:,completion:)`, `.showChat(peerID:from:)`, `.showWallet(from:)`, `.openVideo(id:from:)`.
- `Theme.background`, `.surface`, `.purple`, `.yellow`, `.text`, `.muted`; `RemoteImageView.load(_ url: String?)` network only; no persistent bitmap cache.
- Features export `HomeViewController`, `CommunityViewController`, `PublishViewController`, `ProfileViewController(userID: String? = nil)`, `VideoDetailViewController(videoID: String)`, `SettingsViewController`. Root supplies `MessagesViewController`, `ChatViewController`, auth/wallet and core. UI feature owner may add own distinctly named components.

## Community actions

- `feed.list {kind: video|post|all, filter: popular|following|saved|mine, cursor?, query?, author_id?}`; `posts.get {id}`. Items `id,kind,body,media_url,thumbnail_url,status,created_at,author:{id,display_name,avatar_url},liked,saved,like_count,comment_count`.
- `posts.like/posts.save {id,enabled}` explicit desired state; `posts.delete {id}`. `posts.share {id,channel: copy|system,request_id}` returns public `url` after successful real action. `posts.shareLink {id}` fetches URL without counting.
- `comments.list {post_id,cursor?}` returns `{items,next_cursor}`. Items include `id,post_id,body,status,created_at,author`; published comments require an active, unblocked author and a visible parent. Pending comments are returned only to their author or authorized moderation staff.
- `comments.create {post_id,body,request_id}` returns one comment row (not an `items` list), initially `pending_review`. It requires a published visible parent; at most10 new comments per actor/minute. An accepted request retry returns the existing row's current status, including `hidden` or `deleted`, without resurrecting it. `comments.delete {id}` is author-only and idempotent.
- `media.prepare {purpose: avatar|post|video|chat_image|chat_video|chat_audio,content_type,byte_count,conversation_id?}` -> `{id,upload_url,path}`; upload by PUT, then `media.complete {id}` -> media row. Uploaded objects private. No arbitrary media URL accepted by publish/send.
- `posts.publish {kind,body,media_ids:[id],request_id}` -> post. All new text, image and video posts await review. Video is charged50 and its pending-review post created in one Supabase SQL transaction; text/image submissions remain free. Insufficient funds roll back; replay never charges twice or changes a previously accepted post's review state. No client wallet mutation or external publishing fee API.
- `courses.list {cursor?,query?}` / `courses.get {id}` / `courses.progress {id,seconds,completed}`. Course includes `price_diamonds` (0 free), `is_unlocked`, optional `unlocked_at`, public title/description/thumbnail/duration. Locked courses omit media URL/ID and deny progress writes. Individual media authorization independently checks entitlement.
- `courses.unlock {id,request_id,max_diamonds}` returns `unlocked,charged_diamonds,balance,price_diamonds,unlock_id?,unlocked_at?`. A permanent actor/course entitlement and debit commit atomically; per-actor locking and unique receipts ensure concurrent/retried requests cannot debit twice. Price above the displayed ceiling returns `price_changed`; lack of funds leaves no entitlement/debit. Admin course editor accepts `price_diamonds`.
- `profile.self {}` / `profile.get {id}` / `profile.update {display_name,bio,avatar_media_id?}`; `id,display_name,bio,avatar_media_id,avatar_url,following_count,follower_count,post_count,following,blocked`. Public profile/peer objects retain the stable `avatar_media_id` (nullable) alongside each fresh authorized `avatar_url`, so visible UI can detect real avatar changes without comparing rotating signatures.
- `relations.list {kind: following|followers|blocked,user_id?}`; `relations.follow {user_id,enabled}` / `relations.block {user_id,enabled}`. `reports.create {target_type: user|post|message|comment|course,target_id,reason,details?}`. Comment targets must be published and visible; course targets must be published, but need no paid unlock. Reporting never returns paid media. The server resolves the exact target independently of the details text; at most20 new reports per actor/hour.
- `settings.get {}` / `settings.update {private_profile?}`. `account.delete {request_id}` server workflow, not logout. Notification preferences/device registration were removed.

## Moderation staff actions

`admin.comments {status?,cursor?}` returns a paged comment queue. Active admins/moderators can call `admin.comment.approve {id}` / `admin.comment.hide {id}` and `admin.course.hide {id}`. `admin.report.get {id}` returns the exact stored report, comment plus parent metadata or course metadata, and staff-authorized temporary attachments; ordinary reporting never grants those attachments. `admin.report.update {id,status: reviewed|dismissed}` closes handling. All writes are audited; support-role permissions are not broadened. `admin.post.approve {id}` preserves confirmed-video-fee checks and permits reviewed free photo/text posts. Native author-only `comments.delete` is independent of staff moderation.

## Messaging (root native implementation)

- `conversations.list {requests: bool,cursor?}` -> items `id,state: pending|accepted|rejected,initiator_id,peer:{id,display_name,avatar_url},remark,last_message:{id,body,kind,created_at,sender_id},unread_count,updated_at`.
- `conversations.open {peer_id}` -> conversation, unique pair. `conversations.respond {id,accept:bool}` recipient only. `conversations.delete {id}` own view/history only.
- `conversations.remark {id,remark:string}` -> refreshed conversation. A trimmed personal label of at most40 Unicode code points; an empty/blank string clears it. This field belongs only to the authenticated member's private view, and is returned on their `conversations.get/open/list/respond` results. The peer's `display_name` and `avatar_url` remain their current public profile. Show nonempty `remark` before `peer.display_name` in the current member's chat title/list; the peer cannot read or overwrite it. Membership, active accounts and blocks are checked on every change. Saving a remark creates no message, push, unread count or shared sort timestamp change. Account erasure clears remarks written by the deleted account; it leaves another member's own private labels intact.
- `messages.list {conversation_id,before_id?,after_id?,limit?}` -> items ascending by server identity `id` (numeric), `client_id` UUID, `sender_id,kind:text|image|video|audio|video_share,body,media_url,post_id,created_at,read`. Never expose attachments to nonmembers or blocked conversation.
- `messages.send {conversation_id,client_id,kind,body?,media_id?,post_id?}` -> persisted message. Pending: initiator ONE text, recipient accept first, no attachments/cards; accepted only for all normal sends, block/ban checked. Duplicate client_id returns original.
- `messages.read {conversation_id,message_id}` monotonic server read marker. There is no device registration or system push delivery.
- `realtime.ticket {}` returns the already-verified Supabase Auth `access_token,expires_at,channel` for requested `conversation_id`. Realtime RLS checks live session and topic membership. Native polls real messages while reconnecting.

## Supabase Auth and economy actions

The native entry is `auth.continue {email,password}`: try password sign-in, then only on definite invalid credentials perform a service-only email lookup. Unknown emails return `{registration_required:true}` with no signup or session; existing wrong passwords remain `invalid_credentials`. Native opens an explicit registration page with the email prefilled and empty password/confirmation. Only `auth.register {email,password}` creates an account. Hosted Confirm email stays OFF; explicit signup returns a real session and required basic profile. `profile.update {display_name,bio?,avatar_media_id?,cover_media_id?,complete_profile:true}` finishes that gate. No password is overwritten. Lookup failures/throttling fail safely. Unexpected confirmation-required configuration fails closed. Recovery still uses email. `auth.login/verify/resend`, `auth.forgot/reset`, `auth.refresh/logout` remain; Apple is deferred. Auth success contains `access_token,refresh_token,expires_at,user`; `session.get {}` returns the current community user.

`GET <SUPABASE_URL>/functions/v1/privacy` is a public, read-only UTF-8 text policy with no credentials or persistent cache. `HEAD` is supported; writes return405. `app.config` exposes its `privacy_url`; native login/registration/settings all open it. The policy uses the user-supplied contact `hihey@yhxy.com`, with draft and placeholder copy removed. No private test mailbox is published; contact delivery has not been tested.

`wallet.get` returns `iap_ready` only when the confirmed receipt verifier and database Bundle/environment agree. `wallet.transactions`, `wallet.products`, native SK1 `wallet.confirm {transaction_id,receipt,product_id,request_id}`, `rewards.checkin {request_id}` remain. Receipt is the Base64 App Store receipt; product_id is an expected value, never purchase authority. Supabase owns balances/ledger/rewards and verifies purchase evidence with Apple. The original seven product IDs remain. Gifts, tipping and inventory actions now return HTTP410 `feature_removed` before any spending. Historical financial/gift/inventory audit rows remain, with no gift UI or spending path.

## Private yoga practice — 2026-12-01

All six actions require a live authenticated account and route only through service-role `app_practice`; private tables and direct client RPC execution are denied.

- `practice.plans.list {week_start?}` returns all own `items` (max20). `week_start` is an ISO Monday. Row: `id,title,focus,minutes,weekdays,completed_this_week,created_at,updated_at`.
- `practice.plans.save {id,title,focus,minutes,weekdays}` returns the saved row directly. Client UUID stays stable across retries. Title1..80; focus general/flexibility/strength/balance/calm; minutes5..120; unique weekdays1(Monday)..7(Sunday).
- `practice.plans.delete {id}` returns `{deleted:true}`; linked diary entries remain with null plan link.
- `practice.journal.list {week_start?,cursor?:{practiced_on,id}}` returns25 `items`, object/null `next_cursor`, and `summary:{sessions,minutes,this_week_sessions,this_week_minutes}` over all own rows. Dates are local calendar `YYYY-MM-DD` values, not timestamps.
- `practice.journal.save {id,practiced_on,title,duration_minutes,style,mood,notes?,plan_id?}` returns the saved row directly. Duration1..240; style flow/hatha/yin/restorative/breathwork/other; mood calm/energized/balanced/tired; notes<=2000; optional plan must belong to the same actor. Dates through UTC today+1 allow timezone differences. Retry updates the same UUID.
- `practice.journal.delete {id}` returns `{deleted:true}` and recomputes totals. Account deletion erases private plans/notes; another account cannot access or mutate them.

Native entry: Me → Practice plans / Practice journal. Saved diary sessions drive weekly plan completion counts. No push reminders or local content persistence.

### Friends, covers and revocable sharing — 2026-12-01

`relations.list {kind:"friends"}` returns the current member's mutual follows only. `relations.block` removes both follow directions; unblocking does not restore them. Blacklist remains `relations.list {kind:"blocked"}`.

`media.prepare {purpose:"profile_cover",...}` uploads a real image; `profile.update {cover_media_id}` attaches only the actor's ready image. Profiles include stable `cover_media_id` plus freshly authorized `cover_url`. Null clears a cover.

`posts.publish` accepts boolean `allow_sharing` for video. `posts.sharing.update {id,enabled}` is video-author only. Guest `posts.publicShare {id}` requires current public visibility and sharing permission; authenticated `posts.sharedGet {id}` also checks the switch. `posts.shareLink`, `posts.share` and new `video_share` messages enforce the same switch. Old message projections expose `share_available=false` after revocation; retrying the original delivery does not create another message. Ordinary `posts.get` and community visibility are unchanged by the sharing switch.
