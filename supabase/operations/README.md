# HiHey operations

## Recharge catalog

`configure-recharge-tiers.sql` configures USD29.99/17000 (`tileymwyagilxoqz`) and USD79.99/48800 (`tqeikkhrrowuosmb`) in HiHey / `izhhhoaxcbgzvtrdzbhw`. The user authorized generating these two IDs on 2026-12-02. It verifies the exact original seven tiers and rejects conflicting additions before upserting only these two rows. Both use `active=true`, matching normal catalog presentation. The operation is repeatable and does not change user balances, ledger entries or purchase receipts. It does not create Apple or hnopen products or bypass StoreKit/Apple verification. Source-of-truth preparation is in `../../docs/integration/recharge-catalog.json`.

## Worker schedules

`schedule-workers.sql` is a manual deployment script for project `izhhhoaxcbgzvtrdzbhw`. It creates or updates these jobs in one transaction:

| Job | Schedule | Worker task |
| --- | --- | --- |
| `hihey-worker-operations` | Every minute | `operations`: retry pending account deletion operations |
| `hihey-worker-cleanup` | Every five minutes | `cleanup`: remove eligible unreferenced uploads |

Push is not scheduled. Configure and validate real APNs credentials, bundle/topic and environment before adding a separate push job. Do not replace these tasks with `all` while APNs is unavailable: `all` also requires working push configuration.

## Setup

1. Confirm the selected Supabase project is **HiHey / `izhhhoaxcbgzvtrdzbhw`**. Use its `postgres` database role for setup and subsequent reruns.
2. Enable `pg_cron`, `pg_net` and Supabase Vault (`supabase_vault`) in the project's extension settings. The script checks their required function/view APIs and stops before scheduling if any are absent.
3. Generate one internal random secret with at least 32 random bytes, encoded as hexadecimal or base64url without whitespace. Save the exact same value in the Edge secret **`WORKER_SECRET`** and the Vault secret named **`hihey_worker_secret`**, through their protected secret settings. Do not paste it into this script, source control, query history or logs. Do not print or select decrypted Vault values to confirm a match.
4. Confirm `delivery-worker` is deployed with `verify_jwt = false` as in `../config.toml`. The function itself requires `Authorization: Bearer <WORKER_SECRET>`; a publishable key is not worker authentication.
5. Run the complete `schedule-workers.sql` in the confirmed project's SQL editor. Preflight requires exactly one valid named Vault secret. Each job also checks the secret at execution time and stops before sending HTTP if it is missing or invalid.

Rerun the same file as the same database role to update the same job names without duplicates. It does not unschedule jobs. Authentication is read from Vault when each job runs, so a secret rotation requires updating both protected stores to the same new value, with no secret embedded in Cron commands.

## Check the deployment

Inspect only schedule metadata:

```sql
select jobid, jobname, schedule, active
from cron.job
where jobname in ('hihey-worker-operations', 'hihey-worker-cleanup')
order by jobname;
```

Expect the two schedules above and `active = true`. Then check Cron run status and `delivery-worker` invocation results for real HTTP success and the returned processing counts. A successful Cron run only establishes that `pg_net` accepted the HTTP request; it does not prove the worker completed.

Keep decrypted Vault values and queued HTTP authorization headers out of diagnostics. `pg_net` temporarily stores request headers while sending; limit access to database operators who need it.

This file alone does not enable extensions, provision either secret store, deploy functions or prove a scheduled cloud invocation. Verify those steps on the actual project after setup.

References: [Scheduling Edge Functions](https://supabase.com/docs/guides/functions/schedule-functions), [Cron quickstart](https://supabase.com/docs/guides/cron/quickstart), [Vault](https://supabase.com/docs/guides/database/vault), [pg_net](https://supabase.com/docs/guides/database/extensions/pg_net).
