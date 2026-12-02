# HiHey platform product ID handoff

Updated 2026-12-01. **The user's latest correction replaces the earlier platform-verifier handoff: hnopen supplies product IDs only.** StoreKit 1 purchases are verified directly with Apple by Supabase, which owns the only diamond wallet. No hnopen H5 order or PAY endpoint is required by the current native flow.

## Target and catalog

Platform target: 福禄2组 → FL-HiHey → AppID 16491464. This is a platform identifier, not a verified Apple app ID or Bundle ID.

| USD reference | Diamonds | Product ID | Status |
| --- | ---: | --- | --- |
| 0.99 | 400 | `olmadivjathvlxvk` | Preserve |
| 1.99 | 800 | `haafuknpqfhzwgfx` | Preserve |
| 4.99 | 2,450 | `htpgpussncayyktu` | Preserve |
| 9.99 | 5,150 | `pmmcyrvdfibcxwvw` | Preserve |
| 19.99 | 10,800 | `uezmejyciilxoqgu` | Preserve |
| **29.99** | **17,000** | **Awaiting platform-issued ID** | **Inactive** |
| 49.99 | 29,400 | `ddzhwlkqljhqenqn` | Preserve |
| 99.99 | 63,700 | `pxjdtdjxwnsggvnw` | Preserve |

The current console exposes only editing of the seven existing IDs; no add-tier or amount editor was observed. A platform administrator must provide the new tier's actual ID. The earlier self-proposed `vqnmxodrpshtkce` is withdrawn from active configuration. Do not replace an existing row with the new tier.

The new reference diamond quantity has been corrected in Supabase while keeping `product_id=NULL` and `active=false`. Existing seven products are unchanged. Once the platform provides an ID, the same consumable ID must be created and available under the confirmed Apple application before activation. Displayed purchase prices always come from StoreKit.

See [current Apple verification boundary](iap-verification-contract.md) for server configuration and real purchase acceptance requirements. Earlier PAY/callbackResult notes are preserved in historical task findings only; they are no longer integration dependencies. No Apple key, purchase, bank detail or user balance was changed by this catalog correction.
