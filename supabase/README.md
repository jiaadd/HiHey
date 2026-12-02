# HiHey Supabase backend

All backend source is in `/Users/shangbao666/Desktop/pro/HiHey/supabase`. The user selected company account Thingtill Org; project `izhhhoaxcbgzvtrdzbhw` is created in Singapore. Six migrations and four Edge functions are deployed. No Apple product or original-platform account was changed.

## Ownership

Supabase owns email/password and Apple Auth, profiles, community, short videos, chat, courses, Storage/Realtime, the single diamond wallet/immutable ledger, registration/check-in rewards, publishing fees/refunds, gifts/inventory and moderation. The supplied platform supplies **product IDs only**. Supabase verifies StoreKit 1 transactions directly with Apple, using the boundary in `../docs/integration/iap-verification-contract.md`. Existing team-console login is not used by app accounts.

## Entry points

| Source | Responsibility |
| --- | --- |
| `functions/app-api/index.ts` | Native/web API; `{action,payload}` → `{data}` or `{error}`; explicit public reads and protected writes |
| `functions/_shared/auth.ts` | Supabase Auth signup/password/verify/recovery/Apple/link/refresh/logout; remote GET user then live auth.sessions validation |
| `functions/_shared/iap.ts` | External verifier for Apple signed purchase evidence only; no amount/balance authority |
| `functions/delivery-worker/index.ts` | Auth/Storage/account erasure recovery, APNs delivery and orphan media cleanup |
| `functions/admin/index.ts` | Optional English admin HTML shell; privileged data checked by API/SQL |
| `functions/public-share/index.ts` | Public published-post share HTML, optional custom domain |
| `functions/_shared/media.ts` / `media-probe.ts` | Signed private media authorization, actual file/container metadata validation |
| `functions/_shared/realtime.ts` | Authorized conversation channel using Supabase Auth token |
| `migrations/` | Twelve ordered SQL migrations; current versions match cloud history |
| `tests/` | Auth/IAP/media boundary tests and transactional access/economy invariants |

## Auth and access

Email confirmations and English hosted templates are enabled. Configure production SMTP separately; Apple sign-in and its provider remain deferred/disabled by the user. Use these explicit email template links (token hashes are one-use secrets, never log them):

- Confirmation: `yoga-community://auth/verify?token_hash={{ .TokenHash }}`
- Recovery: `yoga-community://auth/reset?token_hash={{ .TokenHash }}`

The native API keeps normalized sessions with ISO8601 expires_at and stores only credentials in Keychain. No content/media cache. Auth GET `/user` is checked on every signed request; decoded claims only bind that verified user to its current auth.sessions row. User metadata never authorizes actions. Community UUID equals Auth UUID. Private service-only RPCs check current business permissions; unverified accounts cannot write social/financial content. Apple linking requires current bearer, correct raw nonce and recent password AMR, and must return the same UUID.

All business tables live in `app_private`, use RLS and deny ordinary client grants. Public RPCs are executable only by service_role, except the narrow Realtime policy helper. A private restricted SECURITY DEFINER helper reads Auth-managed tables without granting clients broad access. Realtime topics check Auth subject/session plus real conversation membership, state and block status. Disable public Realtime access. Broadcast data only tells clients to refresh from protected API.

## Economy

The database is the sole wallet authority. A trusted verified registration receives100 once. Daily UTC rewards cycle10/20/30/40/50/60/70/80 and reset after a missed day. Publishing a video debits50 and creates pending-review content in one transaction; errors roll back, stable request IDs prevent duplicate charges. A moderation rejection refunds the original fee once; voluntary deletion after publication has no refund. Gift sends consume server inventory or server-priced diamonds atomically and create received exhibits. Received gifts do not create reusable inventory, wallet credit or cash-out.

Apple confirmation passes trusted verifier fields only to service-only `app_economy`. SQL pins bundle/environment, obtains quantity from its enabled SKU catalog and globally deduplicates transaction_id. Existing seven prices/SKUs stay unchanged. The new29.99/17000 tier has no SKU and remains disabled until created/configured. Wallet rows and immutable ledger are never client-writable. Post-credit Apple refund notification/reconciliation is not implemented; see the IAP document. The platform supplies IDs only. No real financial action has occurred.

## Deployment configuration

Only the confirmed project's secret store may hold service credentials.

| Secret | Purpose |
| --- | --- |
| `SUPABASE_URL` | Confirmed exact project origin |
| `SUPABASE_PUBLISHABLE_KEY` | Public Auth API key; legacy ANON_KEY compatibility |
| `SUPABASE_SECRET_KEY` | Server API key; legacy SERVICE_ROLE_KEY fallback, never client-exposed |
| `APPLE_IAP_KEY_ID`, `APPLE_IAP_ISSUER_ID`, `APPLE_IAP_PRIVATE_KEY` | Actual App Store Connect In-App Purchase key, server only; hnopen PAY is not used |
| `APPLE_IAP_APP_APPLE_ID` | Actual numeric Apple app ID required in production; not hnopen AppID |
| `IAP_BUNDLE_ID`, `IAP_ENVIRONMENT` | Real registered bundle and sandbox or production |
| `WORKER_SECRET` | Authenticate scheduler worker POSTs |
| `ALLOWED_WEB_ORIGINS` | Exact HTTPS admin/share origins |
| `APNS_KEY_ID`, `APNS_TEAM_ID`, `APNS_PRIVATE_KEY`, `APNS_BUNDLE_ID` | Real Apple notification credentials/topic |
| `APNS_DELIVERY_ENABLED=true` | Enable after Apple environment/topic verification |

Set `app_private.config` key `iap` to `{"bundle_id":"<registered bundle>","environment":"sandbox"}` (production when appropriate), matching Edge secrets; blank defaults prevent credits. Configure public support/privacy/terms/share HTTPS links in key `public`. Assign trusted administrators explicitly after a real Auth user signs in; user-owned profile updates cannot grant roles. Courses and real user content must be licensed uploads, not fixtures.

Schedule worker tasks `operations`, `push`, `cleanup` or `all`. Publication/gift money no longer requires a platform recovery worker. Account deletion immediately disables community interaction, deletes private files and Auth identity, then erases community records through a durable retryable operation. Existing JWTs cannot recreate deleted data. Minimal tombstones/financial records have a deployment retention policy; deletion is not logout. Apple authorization revocation must be configured/validated with the final Apple sign-in setup before release.

Private Storage validates owner, purpose, actual MIME/container metadata, H.264/AAC, duration/size/resolution limits; it is not an antivirus or transcoding service. Chat attachments check accepted membership and current blocks at prepare/complete/send/download. Short signed URLs can remain usable until expiry; course URLs last course duration plus5min with a cap. Cleanup removes only unreferenced old uploads.

The default Supabase function domain can rewrite HTML to text/plain. Deploy `../web/` on a real HTTPS static host and set CORS/share_base_url, or enable a suitable custom domain for Edge HTML. No hosting/add-on was purchased.

## Verification boundary

Current verification: 51 Node boundary tests, 3 offline real Apple SDK/Deno tests, strict TypeScript and 11 locally applicable business migrations/6 SQL suites pass. The hosted pg_cron/pg_net extension migration is explicitly excluded locally. Cloud app-api v7 is ACTIVE and returned source matches local files. Normal API login/wallet succeeds; absent Apple configuration keeps iap_ready=false and purchase confirmation returns configuration_required with zero purchase receipts. Debug Simulator build16 and real permission prompts/denied/allowed/chat return were checked. No real Apple successful transaction, real-device/Release acceptance, production SMTP recovery or APNs acceptance is implied. Detailed evidence and remaining gates: ../docs/integration/implementation-status.md.

Official references: [password Auth](https://supabase.com/docs/guides/auth/passwords), [native Apple](https://supabase.com/docs/guides/auth/social-sign-in/auth-apple), [identity linking](https://supabase.com/docs/guides/auth/auth-identity-linking), [sessions](https://supabase.com/docs/guides/auth/sessions), [Realtime authorization](https://supabase.com/docs/guides/realtime/authorization), [Edge HTML limits](https://supabase.com/docs/guides/functions/limits).
