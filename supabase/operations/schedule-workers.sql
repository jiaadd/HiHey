-- Run manually as postgres in the confirmed HiHey project. This is not a migration.
-- Store the same random value in Edge WORKER_SECRET and Vault hihey_worker_secret first.
-- Named cron.schedule calls upsert these two jobs for the current database role.
begin;

do $preflight$
declare
  secret_count integer;
  secret_valid boolean;
begin
  -- Check host extension APIs without installing extensions or scheduling partial jobs.
  if to_regprocedure('cron.schedule(text,text,text)') is null then
    raise exception 'Enable pg_cron before scheduling HiHey workers.';
  end if;
  if to_regprocedure('net.http_post(text,jsonb,jsonb,jsonb,integer)') is null then
    raise exception 'Enable pg_net before scheduling HiHey workers.';
  end if;
  if to_regclass('vault.decrypted_secrets') is null then
    raise exception 'Enable Supabase Vault before scheduling HiHey workers.';
  end if;

  -- Validate internally; never return the decrypted value or include it in an error.
  select count(*), bool_and(decrypted_secret is not null and length(decrypted_secret) >= 32
                           and decrypted_secret !~ '[[:space:]]')
    into secret_count, secret_valid
    from vault.decrypted_secrets
   where name = 'hihey_worker_secret';
  if secret_count <> 1 or not coalesce(secret_valid, false) then
    raise exception 'Create exactly one valid Vault hihey_worker_secret matching Edge WORKER_SECRET before scheduling.';
  end if;
end;
$preflight$;

select cron.schedule(
  'hihey-worker-operations',
  '* * * * *',
  $operations$
  do $job$
  declare
    worker_secret text;
  begin
    select decrypted_secret into strict worker_secret
      from vault.decrypted_secrets where name = 'hihey_worker_secret';
    if worker_secret is null or length(worker_secret) < 32 or worker_secret ~ '[[:space:]]' then
      raise exception 'A valid Vault hihey_worker_secret is required; no worker request was sent.';
    end if;
    perform net.http_post(
      url := 'https://izhhhoaxcbgzvtrdzbhw.supabase.co/functions/v1/delivery-worker',
      headers := jsonb_build_object('Content-Type', 'application/json', 'Authorization', 'Bearer ' || worker_secret),
      body := '{"task":"operations"}'::jsonb,
      timeout_milliseconds := 30000
    );
  end;
  $job$;
  $operations$
);

select cron.schedule(
  'hihey-worker-cleanup',
  '*/5 * * * *',
  $cleanup$
  do $job$
  declare
    worker_secret text;
  begin
    select decrypted_secret into strict worker_secret
      from vault.decrypted_secrets where name = 'hihey_worker_secret';
    if worker_secret is null or length(worker_secret) < 32 or worker_secret ~ '[[:space:]]' then
      raise exception 'A valid Vault hihey_worker_secret is required; no worker request was sent.';
    end if;
    perform net.http_post(
      url := 'https://izhhhoaxcbgzvtrdzbhw.supabase.co/functions/v1/delivery-worker',
      headers := jsonb_build_object('Content-Type', 'application/json', 'Authorization', 'Bearer ' || worker_secret),
      body := '{"task":"cleanup"}'::jsonb,
      timeout_milliseconds := 30000
    );
  end;
  $job$;
  $cleanup$
);

-- Push is deliberately not scheduled until real APNs configuration is validated.
commit;
