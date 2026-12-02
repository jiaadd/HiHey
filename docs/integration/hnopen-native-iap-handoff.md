# HiHey platform product ID handoff

Updated 2026-12-02. **For this catalog change, the user authorized two locally generated product IDs and the same app presentation as the original seven.** StoreKit 1 purchases are verified directly with Apple by Supabase, which owns the only diamond wallet. No hnopen H5 order or PAY endpoint is required by the current native flow.

## Target and catalog

Platform target: 福禄2组 → FL-HiHey → AppID 16491464. This is a platform identifier, not a verified Apple app ID or Bundle ID.

| USD reference | Diamonds | Product ID | Status |
| --- | ---: | --- | --- |
| 0.99 | 400 | `olmadivjathvlxvk` | Preserve |
| 1.99 | 800 | `haafuknpqfhzwgfx` | Preserve |
| 4.99 | 2,450 | `htpgpussncayyktu` | Preserve |
| 9.99 | 5,150 | `pmmcyrvdfibcxwvw` | Preserve |
| 19.99 | 10,800 | `uezmejyciilxoqgu` | Preserve |
| 29.99 | 17,000 | `tileymwyagilxoqz` | Configured |
| 49.99 | 29,400 | `ddzhwlkqljhqenqn` | Preserve |
| 79.99 | 48,800 | `tqeikkhrrowuosmb` | Configured |
| 99.99 | 63,700 | `pxjdtdjxwnsggvnw` | Preserve |

The original seven rows retain their exact IDs, reference prices and diamond amounts. The additional IDs were generated locally on 2026-12-02, rather than issued by hnopen. Both additions use `active=true` in the Supabase catalog and appear as normal selectable packs; no pending or unavailable label is introduced.

The catalog is mirrored in `recharge-catalog.json` and `app-store-connect-products-draft.json`. `supabase/operations/configure-recharge-tiers.sql` provides the exact guarded operation and stops if an original tier or an additional tier has conflicting values. It does not touch balances, ledger entries or receipts. The earlier self-proposed `vqnmxodrpshtkce` remains withdrawn.

Catalog enablement is separate from Apple product registration: no platform or Apple product was created by this change. StoreKit still requires a real returned product before starting payment, and server verification remains mandatory before diamond credit. Actual purchase prices come from StoreKit.

See [current Apple verification boundary](iap-verification-contract.md) for server configuration and real purchase acceptance requirements. Earlier PAY/callbackResult notes are preserved in historical task findings only; they are no longer integration dependencies. No Apple key, purchase, bank detail or user balance was changed by this catalog correction.
