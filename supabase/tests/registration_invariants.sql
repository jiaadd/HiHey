-- Service-only email lookup; temporary identities and grants are rolled back.
begin;
do $$
begin
 if to_regprocedure('public.app_auth_email_exists(text)') is null then
  raise exception 'Email existence lookup migration is not applied';
 end if;
 if has_function_privilege('anon','public.app_auth_email_exists(text)','execute')
    or has_function_privilege('authenticated','public.app_auth_email_exists(text)','execute')
    or not has_function_privilege('service_role','public.app_auth_email_exists(text)','execute') then
  raise exception 'Email existence lookup is not restricted to service_role';
 end if;
 if (select prosecdef from pg_proc where oid='public.app_auth_email_exists(text)'::regprocedure) then
  raise exception 'Public email lookup must use invoker privileges';
 end if;
end $$;
insert into auth.users(id,email,email_confirmed_at)
 values('22000000-0000-4000-8000-000000000001','Registration.Member@example.com',now()),
       ('22000000-0000-4000-8000-000000000002','registration.unconfirmed@example.com',null);
set local role service_role;
do $$
begin
 if public.app_auth_email_exists('  REGISTRATION.MEMBER@example.com  ')<>'{"exists":true}'::jsonb then
  raise exception 'Existing email must match case insensitively without exposing account data';
 end if;
 if public.app_auth_email_exists('registration.unconfirmed@example.com')<>'{"exists":true}'::jsonb then
  raise exception 'Unconfirmed account must not be offered as new registration';
 end if;
 if public.app_auth_email_exists('registration.unknown@example.com')<>'{"exists":false}'::jsonb
    or public.app_auth_email_exists('  ')<>'{"exists":false}'::jsonb
    or public.app_auth_email_exists(null)<>'{"exists":false}'::jsonb then
  raise exception 'Unknown or missing email must not match an account';
 end if;
end $$;
reset role;
set local role anon;
do $$
begin
 begin
  perform public.app_auth_email_exists('registration.member@example.com');
 exception when insufficient_privilege then return;
 end;
 raise exception 'Anonymous caller enumerated email addresses';
end $$;
reset role;
set local role authenticated;
do $$
begin
 begin
  perform public.app_auth_email_exists('registration.member@example.com');
 exception when insufficient_privilege then return;
 end;
 raise exception 'Authenticated caller enumerated email addresses';
end $$;
reset role;
rollback;
