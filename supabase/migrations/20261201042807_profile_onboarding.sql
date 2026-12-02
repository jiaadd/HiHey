-- Existing members retain access; newly created identities complete their profile.
begin;
alter table app_private.users add column profile_completed boolean not null default false;
update app_private.users set profile_completed=true;

alter function app_private.profile_json(uuid,uuid) rename to profile_before_onboarding;
create function app_private.profile_json(u uuid,a uuid) returns jsonb language sql stable set search_path='' as $$
 select app_private.profile_before_onboarding(u,a) || case when u=a then
 jsonb_build_object('profile_completed',(select profile_completed from app_private.users where id=u)) else '{}'::jsonb end;
$$;

alter function public.app_rpc(uuid,text,jsonb) set schema app_private;
alter function app_private.app_rpc(uuid,text,jsonb) rename to rpc_before_onboarding;
create function public.app_rpc(p_actor uuid,p_action text,p_payload jsonb default '{}') returns jsonb language plpgsql security invoker set search_path='' as $$
declare p jsonb:=coalesce(p_payload,'{}'); result jsonb;
begin
 if p_action='profile.update' and p ? 'complete_profile' then
  if jsonb_typeof(p->'complete_profile') is distinct from 'boolean' then perform app_private.fail('invalid_profile'); end if;
  if (p->>'complete_profile')::boolean then
   if jsonb_typeof(p->'display_name') is distinct from 'string' or length(trim(p->>'display_name')) not between 1 and 80 then perform app_private.fail('invalid_profile'); end if;
   result:=app_private.rpc_before_onboarding(p_actor,p_action,p-'complete_profile');
   update app_private.users set profile_completed=true where id=p_actor and state='active';
   return app_private.profile_json(p_actor,p_actor);
  end if;
 end if;
 return app_private.rpc_before_onboarding(p_actor,p_action,p-'complete_profile');
end $$;
revoke all on function public.app_rpc(uuid,text,jsonb),app_private.profile_json(uuid,uuid),app_private.rpc_before_onboarding(uuid,text,jsonb) from public,anon,authenticated;
grant execute on function public.app_rpc(uuid,text,jsonb),app_private.profile_json(uuid,uuid),app_private.rpc_before_onboarding(uuid,text,jsonb) to service_role;
commit;
