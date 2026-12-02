-- Local source migration. Keep the privileged RLS helper outside exposed API schemas.
begin;
create schema app_authorization;
revoke all on schema app_authorization from public,anon,authenticated;
grant usage on schema app_authorization to authenticated;
alter default privileges in schema app_authorization revoke execute on functions from public,anon,authenticated;
-- ALTER retains the function OID, so the existing realtime.messages policy
-- dependency follows it without dropping/recreating or widening the policy.
alter function public.app_realtime_member(text) set schema app_authorization;
revoke all on function app_authorization.app_realtime_member(text) from public,anon,authenticated;
grant execute on function app_authorization.app_realtime_member(text) to authenticated;
-- app_private remains inaccessible to authenticated/anon, including its tables.
commit;
