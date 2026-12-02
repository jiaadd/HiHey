# Hala

English native iOS social app. Swift 5, UIKit, iOS 16+. Open `HiHey.xcodeproj` in Xcode. This repository was created from an empty workspace on 2026-11-30.

## Source layout

- `HiHey/App` and `Core`: navigation, protected routes, secure Supabase Auth session, ephemeral networking.
- `HiHey/Features`: community, short videos, uploads, classes, profiles, private practice plans/journal, real private messaging, wallet and display-only calls with real camera/microphone permission requests.
- `supabase`: private Postgres schema/RPCs, Edge gateway, storage authorization, delivery/erasure recovery and transactional diamond economy, moderation/admin and public share routes.
- `docs/integration`: API/IAP verification contracts and the original seven recharge products plus two additional configured tiers.
- `docs/superpowers/specs`: approved product scope. `.planning` records current evidence and remaining work.

## Configuration

1. The user selected company account Thingtill Org. HiHey is at `izhhhoaxcbgzvtrdzbhw` (Singapore). Latest recorded deployment: app-api12, admin6, privacy6, public-share3, delivery-worker3; 20 migrations. See `verification/content-review/README.md` for current scoped evidence; earlier integration reports retain their historical boundaries.
2. Match migrations by recorded name/content; the connector assigns cloud version timestamps. Keep server credentials exclusively in server secrets. Preserve this project destination.
3. Supabase Auth Confirm email is OFF as requested. New email/password Continue opens explicit registration without creating a user; Create account returns a real session and opens required profile completion. Existing emails sign in normally. Password recovery still needs production email delivery. Apple login stays disabled. The original platform supplies product IDs; Supabase directly verifies Apple transactions as documented in `docs/integration/iap-verification-contract.md`. Missing Apple configuration still prevents verified recharge credits.
4. Copy `Configuration/Local.xcconfig.example` to ignored `Local.xcconfig`, setting project URL, public publishable key, registered Bundle ID and developer team. The default Bundle ID is provisional. APNs was removed; Apple sign-in is deferred.
5. The nine-tier recharge catalog preserves the original seven and includes USD29.99/17000 (`tileymwyagilxoqz`) and USD79.99/48800 (`tqeikkhrrowuosmb`). The user authorized generating the two additional IDs locally. Catalog enablement is separate from Apple registration; StoreKit product lookup and server verification remain required. Runtime purchase prices come from StoreKit. See `supabase/operations/configure-recharge-tiers.sql` for the guarded catalog operation.
6. Eight owned community profiles have names, biographies,2original cartoon avatars,6distinct licensed human portraits and8different covers. The21published posts include6short videos,84unique topic-relevant comments with3–5distinct authors per post,26likes and26saves. The approved primary account remains administrator. Courses include a free archival class and an original three-minute breathing class with a permanent30-diamond unlock. Privacy policy is hosted publicly on Supabase and linked in login/registration/settings, using the user-supplied privacy contact hihey@yhxy.com. Native Support/Terms entries, system push and gifts/tipping remain retired. Contact delivery has not been verified; signing/release inputs remain necessary.
7. New posts and comments enter moderation before public display. Courses and individual comments support exact-target reports, staff review and handling; authors can delete their own comments. The hosted admin page includes comment review. Existing published content and financial history are retained. Staff must actually operate the queue and respond to reports.
8. Hala service Terms are publicly hosted at [User agreement](https://izhhhoaxcbgzvtrdzbhw.supabase.co/functions/v1/privacy/terms), replacing the previously suggested Apple EULA link in [app metadata](docs/integration/app-store-metadata.md). The existing [Privacy Policy](https://izhhhoaxcbgzvtrdzbhw.supabase.co/functions/v1/privacy) is unchanged. This adds public document hosting, not a native Terms entry or signup acceptance mechanism; the earlier retirement of those native entries remains in effect.

## Codemagic

Root `codemagic.yaml` provides the native `hala-ios-app-store` workflow for `HiHey.xcodeproj`, shared scheme `HiHey`, and the current Bundle ID `com.hihey.yogacommunity`. The user supplied App Store Connect app ID `6841816265` and integration name `Hala`.

- Codemagic must have the **Hala** Developer Portal integration with access to the Apple application, plus an App Store distribution certificate and matching provisioning profile under Code signing identities. The Apple application's Bundle ID must match the workflow's Bundle ID.
- Add this project's public **SUPABASE_PUBLISHABLE_KEY** to a Codemagic variable group named **Hala**. The project URL is already in the YAML. Never use a service-role/secret key. The ignored local xcconfig is generated only on CI, including URL escaping and the new build number; the developer's local file is unchanged.
- After a successful build and exported-app configuration check, `publishing.app_store_connect.auth: integration` uploads the signed IPA. Both review-submission flags remain false; uploading is separate from automatically submitting beta or App Store review. See [Codemagic publishing](https://docs.codemagic.io/yaml-publishing/app-store-connect/).

Initial Codemagic setup passed YAML/project/shell/Python checks and eight disposable configuration cases on 2026-12-02. The subsequent Hala rename passed fresh name/reference/syntax checks and two disposable exported-name cases. Public privacy and Terms now use Hala through privacy6. No local app build, Codemagic job, signing-resource validation or Apple upload was performed. The file must be present in the repository revision used by Codemagic.

## Data and privacy

Supabase Auth is the account authority. Supabase owns diamond balances/ledger/rewards, social data and private practice records. Signed requests validate remote Auth identity and a live session. Verified Apple transaction IDs are deduplicated before ledger credit; video fees/refunds remain atomic. Gifts/tipping are blocked at API/SQL boundaries; financial audit history remains. Table access is service-only; private media links are authorized. Realtime uses normal Supabase Auth with membership/session RLS. System push delivery was removed; foreground chat remains.

No persistent local content/media cache or offline feed is implemented. URLSession is ephemeral, with URLCache disabled. UI/playback buffers and unsent drafts exist only in memory. Picking, recording and encoding use temporary files that are deleted. Credentials are stored in Keychain; unfinished StoreKit transactions provide purchase recovery. These security/payment records are not content caches.

There is no private-data backup/export feature. File sharing and opening app documents in place are explicitly disabled. At launch and activation, `LocalDataPolicy` excludes the app's Documents and Library directories from system backup, retrying any failed exclusion on the next activation. Supabase remains the source of business data; this does not change cloud retention or public video sharing. Keychain credentials stay bound to this device. Apple documents backup exclusion as guidance, so the app cannot guarantee that no bytes appear in an iOS device backup. Focused host filesystem/static verification is recorded in `verification/local-data-policy/README.md`; these edits have not been built or installed on iOS.

## Verification boundaries

The latest successful Simulator build is44; navigation/report UI acceptance is bound to43, with the subsequent44scope renewing expired Home avatar links. Current evidence is in `verification/content-review/`; prior broad acceptance remains in its dated reports. This is not physical-device/Release readiness or complete prototype fidelity. Real Apple purchases, production password recovery and external share playback retain their recorded verification limits. APNs is removed rather than pending.

Regenerate the project after adding Swift files with `ruby scripts/generate_project.rb` (requires xcodeproj1.27.0). This command only writes project metadata; it does not build or run the app.

Worker schedule deployment material is in `supabase/operations/`; it requires matching Edge/Vault worker secrets and enabled host extensions before running. No cloud schedule is enabled by adding this file.

## Unified email entry (2026-12-01)

The iOS form has one email/password Continue action. Existing members sign in; a confirmed unknown email opens an explicit Create account page without creating a user or session. Only the registration submit enrolls the new member, with no email verification, followed by persisted basic-profile completion. An existing account's wrong password remains an error and never changes the password. Me → Practice plans / Practice journal opens private, server-saved weekly plans and session notes; there is no local content cache.
