# Supabase ownership revision / 2026-11-30

This revision supersedes the earlier external identity/wallet plan below. The user explicitly limits the supplied platform to Apple in-app purchase verification; all other backend behavior belongs to Supabase. All backend source remains in this HiHey project.

- [x] Auth: Supabase password/signup/verify/recovery/refresh/logout and Apple ID-token/link flows, verified server-side user plus live auth.sessions check; no user_metadata authorization.
- [x] Economy: service-only transactional wallet/immutable ledger; verified registration100 once, UTC daily10..80, publication50 with atomic content creation, moderation refunds once, gifts/inventory. No client-set amounts or credits.
- [x] IAP: retain original seven SKUs; add29.99/16800 only when real SKU supplied. External verifier validates Apple signed transaction and bound appAccountToken; Supabase enforces product amount and unique Apple transaction globally.
- [x] Native: preserve app-api normalized session envelope and protected routes; email templates use token_hash deep links, Keychain namespace changes, purchase ownership remains authoritative.
- [x] Root integration: replace platform imports in app-api/workers/deletion; remove obsolete gift callback; update README/contracts/config/examples.
- [x] Verify: new Auth/IAP boundary tests, isolated PostgreSQL economic/security scenarios, strict TS, Swift syntax only, independent source review. No iOS build. User later selected company Thingtill Org; six migrations/four functions deployed to HiHey izhhhoaxcbgzvtrdzbhw.

Current implementation file owners: root auth.ts/app-api/operations/worker/docs; database worker migration5/SQL tests; native worker auth/session/deep-links; IAP worker verifier adapter/tests/contract. Existing migrations remain ordered history; migration5 transitions ownership.

## Earlier implementation plan (superseded where it conflicts)

# Yoga Community implementation plan

## Goal

Implement the approved English iOS social app and Supabase backend, with genuine chat, server persisted community operations and platform-owned identity/wallet. No persistent local content or media cache.

## Architecture

Native Swift/UIKit, iOS16+, URLSession/AVKit/PhotosUI/StoreKit2/AuthenticationServices. Supabase Edge BFF validates external platform sessions and calls service-only Postgres RPCs. Explicitly private DB and storage; no client service key. Imported-key realtime bridge only after signing configuration; visible chat uses server refresh until that configuration exists. English web admin/public share rendering from same authorized backend.

## Spec / interfaces

`../specs/2026-11-30-yoga-app-design.md`; `../../integration/app-api-contract.md` defines shared fields and actions. Root owns App/Core/Chat/Auth/Wallet/Preview/project generation. UI worker owns Features/Community (home/feed/video/publish/courses/profile/settings). Backend worker owns SQL + app-api/shared social modules. Platform worker owns _shared/platform and platform contract evidence. No overlapping edits.

## Global constraints

- User explicitly authorized implementation. No iOS build/test/run or simulator without later instruction. Static syntax/plist/project checks only; report limitations.
- No credentials, private keys, bank info or raw config in source/docs/logs. No mock production data, fake send, fake price, fake auth or financial success.
- No cloud write until exact project/org confirmed. No commits/pushes. New empty repo has no HEAD; create codex branch in place instead of manufacturing initial commit for worktree.
- Latest no-cache overrides earlier caching suggestion. Ephemeral networking; visible memory only, temporary picked/uploaded/recorded files deleted. Keychain credentials and unfinished purchase identities are recovery state.

## Tasks

1. Core/project: app scene/root nav, shared API JSON contract, ephemeral networking, Keychain session, protected navigation/deep links and account changes; generate .xcodeproj via installed xcodeproj gem. Verify plist JSON/project references and Swift syntax.
2. Platform: inspect exact direct auth/payment contracts. Implement documented capabilities only; missing email/Apple/wallet capability reports configuration_required. Keep official contract evidence and input checklist.
3. Community backend: schema constraints/private grants/RLS, identity mapping, message request+send/read/history transactional RPC, storage ownership, feed/interactions/comments/courses/progress/moderation/admin, durable charged-operation state and outbox. Verify source and invariants; deploy only confirmed target.
4. Native screens: match prototype direction (purple/yellow, black tab, rounded cards), real feeds/video/actions/publish/course/profile/settings; root real chat attachments/history/requests/read and StoreKit recovery, auth forms/Apple, preview call self-window in Debug only. Verify every action to contract and empty/error/reload behavior.
5. Operations: authenticated English admin, usable public share route, push delivery worker/configuration, account deletion coordinator, no unused room/RTC business. No sample public UGC or unlicensed course assets.
6. Integration review: read all generated files; check endpoints and input validation, content visibility/block/recipient gates, send idempotency, money coordination, no local cache/no secrets. Fresh review by independent worker. Fix material findings. Record exact static checks and external dependencies.

## Review focus

Do not mistake source scaffold for deployed service. Review external-token verification, service-only execution and media authorization; unique pair/client IDs; one pending introduction only; rejected/blocked/member boundaries at every send entry. No stale account UI after logout. Signed media TTL and share visibility. Never accept a client claimed balance/price/role/user ID. Cross-platform retries require stable operation key; no silent free video publish or client diamond grant. English UI only; no disk cache, no production RTC buttons.
