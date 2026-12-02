# Nine-tier recharge catalog / 2026-12-02

User authorized two locally generated IDs and normal presentation alongside the original seven. Enabled USD29.99 / 17,000 diamonds / `tileymwyagilxoqz` and USD79.99 / 48,800 diamonds / `tqeikkhrrowuosmb` in the confirmed company HiHey project `izhhhoaxcbgzvtrdzbhw`.

## Checks performed

- Guarded SQL compares the original seven complete rows before upserting only `tier_2999` and `tier_7999`; conflicting additions abort the transaction. No financial rows or schema are mutated by the script.
- Cloud readback confirms nine active ordered rows and nine unique IDs. The exact seven original rows match the before snapshot.
- Actual `public.app_economy(..., 'wallet.products', ...)` read returns all nine matching products.
- Local catalog and Apple preparation JSON each contain the same nine IDs, amounts and prices, all consumable types in the latter. Original seven catalog entries remain unchanged against Git HEAD. Diff whitespace check passed.
- Source review confirms the existing three-column dynamic UI supports nine items and has no pending label. StoreKit product lookup, Apple transaction verification and idempotent server credit are preserved.

Configuration snapshots and the returned runtime catalog are in [2026-12-02.json](2026-12-02.json). Exact repeatable SQL is [configure-recharge-tiers.sql](../../supabase/operations/configure-recharge-tiers.sql).

## Scope

This verifies catalog configuration, not Apple product registration or successful purchase. No platform console, Apple setup, native build, Simulator, old payment acceptance or other previously accepted feature was exercised. Existing user balances and purchase delivery were not modified by this operation.
