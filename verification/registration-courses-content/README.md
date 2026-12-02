# Registration, paid courses, community content and privacy

Verified December1,2026 in `/Users/shangbao666/Desktop/pro/HiHey`.

## Delivered

- Existing email/password sign-in is preserved. Unknown email returns `registration_required` without enrollment or a session; native pushes Create account with the email and empty password/confirmation fields. Explicit signup has no email challenge, then the existing mandatory basic-profile gate. Existing wrong passwords do not create an account or change its password.
- Courses support free access or a permanent diamond unlock. Existing archival class stays free. New **Three-Minute Breathing Reset** contains original timed English cues,180seconds of silent H.264 video and licensed landscape imagery, priced30diamonds. Admin can edit course price. Server gates protected video and progress independently of UI.
- Four new owned profiles plus four earlier accounts have completed names, bios, avatars and covers. Invented English names and licensed still-life/scenic avatars avoid appropriating Instagram identities. Added11posts (8photos/3videos),23likes,23saves,13comments and8follow actions through real business APIs/RPCs. Original content licensing/credits and course renderer are in `docs/content/`.
- Public English privacy policy is hosted at [Supabase privacy](https://izhhhoaxcbgzvtrdzbhw.supabase.co/functions/v1/privacy), with the user-supplied contact **hihey@yhxy.com**. Finalv3 has no draft/example-address copy. Login, registration and Settings have native policy readers. No phone was invented or private test mailbox published. No email was sent to test this contact.

## Verification

- Focused Auth29 and privacy2 checks passed. Auth enrollment/routing failures and policy contact mismatch were observed RED before their corresponding changes. Integrated local19migration chain plus only `paid_course_invariants.sql` and `registration_invariants.sql` passed with rollback/no remaining test identities. Course suite includes an injected receipt-write failure rolling back debit/ledger/entitlement. Deno checks passed.
- Hosted migrations `paid_course_unlocks` and `explicit_registration_email_lookup` applied; total19. app-api11/admin5/privacy3 ACTIVE; all reachable deployed source files match local. Security/performance/health coverage complete and no warning-or-critical issues. Email existence lookup grants service role only email-column SELECT, not password-hash SELECT; no client RPC grant.
- Actual concurrent unlock: three same-account requests returned charges30/0/0; retry0; balance100→70. Guest and another member received no video URL. Entitled media returned HTTP206. A separate owned native fixture unlocked normally through the service-only business RPC for30, and native playback persisted32seconds. Native confirmation was displayed and canceled; final GUI debit was not submitted. Total legitimate course debits60 and video publication fees150; no Apple payment or fabricated credit.
- Build41 Debug Simulator succeeded; `build41-identity.json` records104 source/resource hashes and all19 installed artifact files matching, including debug.dylib. Existing Swift6 migration and AppIntents metadata warnings remain. No physical-device/Release claim.
- Native observed: populated Home, free/paid list, locked course, balance/price confirmation, permanent access and playback/progress, policy from Settings and registration, and unknown-email→Create account. Native Continue left the unknown address unregistered (confirmed in DB); all8 real Auth users have no pending verification. Final signup submission was exercised through normal APIs, not the final native Create account button. Four new credential pairs passed normal postdeployment login with completed profiles. Work/verification sessions were locally signed out; no credentials are saved in this report or repo.

## Screenshots

- [Populated Home](home-build41.jpg)
- [Independent registration](registration-build41.jpg)
- [Locked course](course-locked-build41.jpg)
- [Confirmation, canceled](course-confirmation-build41.jpg)
- [Unlocked playback](course-unlocked-build41.jpg)
- [Published policyv3 top](privacy-contact-build41.jpg)

`privacy-build41.jpg` is historicalv1 draft rendering, superseded byv3. The current policy image records its top, not a scrolled footer; current contact was confirmed by native full-text accessibility and anonymous HTTP body. Native scroll/drag did not advance the text view during optional footer capture; no footer-screenshot claim is made.

## Boundaries

Only this changed scope was checked. Prior Apple purchase/credit, production password recovery, external-share browser playback, full prototype fidelity and Release limits remain in their earlier evidence. No Apple login/purchase, deletion or broad chat reacceptance was repeated. No commit/push.
