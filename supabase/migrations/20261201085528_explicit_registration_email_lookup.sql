begin;

-- The Edge Auth adapter checks this only after a rejected password grant.
-- Grant the invoker the email column only, never password hashes or sessions.
grant usage on schema auth to service_role;
grant select(email) on auth.users to service_role;

create function public.app_auth_email_exists(p_email text)
returns jsonb language sql stable security invoker set search_path='' as $$
 select pg_catalog.jsonb_build_object('exists',exists(
  select 1 from auth.users u
  where pg_catalog.length(pg_catalog.btrim(p_email))>0
    and pg_catalog.lower(u.email)=pg_catalog.lower(pg_catalog.btrim(p_email))
 ));
$$;

revoke all on function public.app_auth_email_exists(text) from public,anon,authenticated;
grant execute on function public.app_auth_email_exists(text) to service_role;

commit;
