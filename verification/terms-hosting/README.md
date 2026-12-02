# HiHey user agreement hosting — December 2, 2026

Project: `/Users/shangbao666/Desktop/pro/HiHey`.

- User agreement: https://izhhhoaxcbgzvtrdzbhw.supabase.co/functions/v1/privacy/terms
- Existing privacy policy: https://izhhhoaxcbgzvtrdzbhw.supabase.co/functions/v1/privacy
- Source: `supabase/functions/privacy/terms.ts`; metadata: `docs/integration/app-store-metadata.md`.

The user explicitly requested HiHey service Terms to replace the previously suggested Apple Standard EULA link in their app-information draft. The document covers account safety, eligibility, community rules/moderation, reports/blocks, a limited content license, server-backed messages and private practice records, diamonds and Apple purchase/refund rights, video publication charges and moderation refunds, one-time course access, deletion/retention, consumer rights and contact. It uses the user-selected `hihey@yhxy.com` without asserting successful mail delivery. No legal entity, address, jurisdiction, fixed response deadline, arbitration or liability cap was invented. Applicable Apple software licensing is retained; no custom EULA registration is claimed.

## Checks and deployment

1. Confirmed company account HiHey `izhhhoaxcbgzvtrdzbhw` ACTIVE_HEALTHY. Existing privacy v4 had JWT verification disabled. Remote source was checked again before deployment and had no drift.
2. New-route Node suite observed RED: `/privacy/terms` returned the privacy document. After adding the route and Terms, all3focused tests passed: separate public document, HEAD/write-method behavior, exact existing privacy response preservation.
3. Independent read-only review found no blocking business-rule/content inconsistency. The Terms do not assert working RTC, verified purchases, a registration consent checkbox or collected acceptance records.
4. Deployed only the existing `privacy` function as v5 ACTIVE, preserving its public JWT setting. All3deployed source files match local exactly. No new Edge function, database migration or secret is needed.
5. Anonymous live requests: Terms GET200, trailing-slash/query GET200, HEAD200/empty, POST405/Allow GET HEAD; original privacy GET200. Responses have text/plain, no-store and nosniff. Terms body13537bytes, SHA256 `a302df3273ebe4d98f53be342be8e6254270effebdf4e64fd0dfaf175607eb26`. Existing privacy7872bytes, SHA256 `294cec6f3f6dfe40f8376c212e11e1b42b647a5c1f8c8a92a0f37765892c153a`, unchanged.
6. Preservation hashes:123existing application/configuration/migration/function files unchanged; only the legal-document handler changed, with the new Terms file added. Existing unrelated working changes remain. `git diff --check` passed.

The default Supabase gateway serves the document as readable plain text, matching the current privacy endpoint. No native Terms entry or consent mechanism was added. No prior social/payment tests, iOS build/run, simulator, actual purchase, account mutation, commit/push or App Store Connect submission was performed. Hosting a document does not establish legal review, valid acceptance by existing users, working email delivery or broader release readiness.

Official implementation/legal references: [Supabase deployment](https://supabase.com/docs/guides/functions/deploy), [Apple standard license defaults](https://developer.apple.com/help/app-store-connect/manage-app-information/provide-a-custom-license-agreement), [Apple UGC review rules](https://developer.apple.com/app-store/review/guidelines/#user-generated-content).
