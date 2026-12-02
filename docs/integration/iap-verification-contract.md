# HiHey Apple purchase verification

Updated 2026-12-02: **hnopen supplied the original seven product IDs; the user authorized locally generating two additional IDs for this catalog change**. It does not log in app users, verify purchases, create native payment orders or maintain a wallet. Older hnopen PAY/H5 handoff notes are historical and no longer block this implementation. Supabase Auth and the existing Supabase wallet remain authoritative. Apple / one-click sign-in is still deferred.

## Purchase flow

1. The UIKit app uses StoreKit 1 consumables, a single `SKPaymentQueue` observer, quantity one and a Supabase UUID in `applicationUsername`. Product IDs come from the server catalog; actual localized prices come from `SKProductsRequest`.
2. The app submits the real Apple transaction ID, expected product ID and bounded Base64 app receipt to authenticated `wallet.confirm`. No client amount, balance, user ID or claimed verification result is accepted.
3. The Supabase Edge Function requests that transaction directly from Apple's **Get Transaction Info** API, using the App Store Connect In-App Purchase key. Apple's official App Store Server Library verifies the returned signed transaction against Apple root certificates, Bundle and environment. Receipt shape is checked for SK1 compatibility; it is not used as a trusted claim.
4. The verified Apple transaction must match the requested transaction, expected product, current account UUID, configured Bundle/environment, quantity one and consumable product type. Revoked or malformed transactions are rejected. A missing Apple account token is never replaced with the requesting user.
5. Only verified facts reach the service-only SQL wallet function. Its active catalog determines diamonds; a unique Apple transaction key plus transactional locking protects retries and rejects cross-account replay. Native `finishTransaction` follows confirmed idempotent credit. Failed/deferred/cancelled or uncertain purchases never create local diamonds.

Apple documents that a UUID provided through SK1 `applicationUsername` is returned as the app account token. Get Transaction Info also supports finished consumable transactions. Sources: [applicationUsername](https://developer.apple.com/documentation/storekit/skmutablepayment/applicationusername), [Get Transaction Info](https://developer.apple.com/documentation/appstoreserverapi/get-transaction-info), [Apple server library](https://github.com/apple/app-store-server-library-node).

## Server-only configuration

| Variable | Required value |
| --- | --- |
| `APPLE_IAP_KEY_ID` | Actual App Store Connect In-App Purchase Key ID |
| `APPLE_IAP_ISSUER_ID` | Actual issuer UUID for that key |
| `APPLE_IAP_PRIVATE_KEY` | That key's PKCS#8 P-256 PEM; not an APNs key or another app's unconfirmed key |
| `APPLE_IAP_APP_APPLE_ID` | Actual numeric Apple app ID, required in production; **not** hnopen AppID 16491464 |
| `IAP_BUNDLE_ID` | Confirmed Apple application Bundle ID |
| `IAP_ENVIRONMENT` | Exactly `sandbox` or `production` |

Database `app_private.config` key `iap` must independently contain matching `bundle_id` and `environment`. Missing or mismatched configuration keeps `wallet.get.iap_ready=false`; only this boolean is public. No private key is bundled in iOS. The fixed Apple API endpoints have no hnopen URL, H5 order or platform success JSON. No automatic switch from production to sandbox is allowed by this single-environment wallet design. Sandbox balances must be kept out of a production economy when preparing review and production deployment.

Current configured Bundle `com.hihey.yogacommunity` is a development value, not independent evidence of the registered Apple app. Local `.p8` filenames found for other apps do not establish HiHey ownership. No such private keys were read or copied.

## Catalog

Original seven platform IDs, reference USD prices and diamond amounts remain unchanged. Two additional products are enabled in the Supabase catalog with the same app presentation: **USD29.99 / 17,000 diamonds** (`tileymwyagilxoqz`, internal `tier_2999`) and **USD79.99 / 48,800 diamonds** (`tqeikkhrrowuosmb`, internal `tier_7999`). The user authorized generating these IDs locally on 2026-12-02, superseding the earlier platform-only sourcing requirement for these additions. The prior self-proposed `vqnmxodrpshtkce` remains withdrawn. This catalog change does not register products in Apple; StoreKit still requires a returned product before purchase and real Apple verification before credit. See [catalog](recharge-catalog.json) and [the guarded catalog operation](../../supabase/operations/configure-recharge-tiers.sql).

## Verification limits

Local boundary tests, SQL tests, deployment and Simulator build do not constitute a real purchase. Formal Apple Bundle/products/key configuration, sandbox purchase/retry/account-switch flows, real localized product loading and eventual refunds remain acceptance gates. The existing model rejects revoked transactions before initial credit; it does not yet implement post-credit refund notifications or clawback. No real money purchase or diamond grant is performed by the local tests.

## Historical replacement

The earlier `hihey.iap.v1` / `hihey.iap.receipt.v1`, `IAP_VERIFIER_*` settings, `/hihey/iap/confirm` preparation and hnopen H5 `callbackResult` investigation are superseded by the user's product-ID-only correction. They are not valid production configuration for this verifier and no new platform PAY route is required.
