-- Retire gifts, APNs and hosted support/legal configuration at the database boundary.
-- Historical wallets, ledger entries, purchase/gift receipts and inventory stay intact.
begin;

-- Suppress legacy enqueue calls without rolling back the real message or its
-- independent message_broadcast / notify_message Realtime invalidation trigger.
create function app_private.suppress_retired_push() returns trigger
language plpgsql security invoker set search_path='' as $$
begin
 return null;
end $$;
create trigger suppress_retired_push before insert on app_private.push_outbox
for each row execute function app_private.suppress_retired_push();

-- Also prevent an already-running legacy device request from restoring a token
-- after this migration's purge. Account deletion may still delete device rows.
create function app_private.reject_retired_device() returns trigger
language plpgsql security invoker set search_path='' as $$
begin
 perform app_private.fail('feature_removed');
 return null;
end $$;
create trigger reject_retired_device before insert or update on app_private.devices
for each row execute function app_private.reject_retired_device();

update app_private.push_outbox set state='cancelled',last_error='feature_removed'
where state in('pending','retry','processing');
delete from app_private.devices;
alter table app_private.users alter column notifications_enabled set default false;
update app_private.users set notifications_enabled=false where notifications_enabled;
update app_private.config set value=value-array['support_url','privacy_url','terms_url'] where key='public';

alter function public.app_rpc(uuid,text,jsonb) set schema app_private;
alter function app_private.app_rpc(uuid,text,jsonb) rename to rpc_before_retirement;
create function public.app_rpc(p_actor uuid,p_action text,p_payload jsonb default '{}')
returns jsonb language plpgsql security invoker set search_path='' as $$
declare p jsonb:=coalesce(p_payload,'{}'); result jsonb;
begin
 if split_part(p_action,'.',1) in('gifts','inventory','devices') then perform app_private.fail('feature_removed'); end if;
 if p_action in('settings.get','settings.update') then
  if not app_private.active(p_actor) then perform app_private.fail('unauthorized'); end if;
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended('actor:'||p_actor::text,0));
  perform 1 from app_private.users where id=p_actor and state='active' for share;
  if not found then perform app_private.fail('account_unavailable'); end if;
  if p_action='settings.update' then
   if p ? 'notifications_enabled' then perform app_private.fail('feature_removed'); end if;
   if p ? 'private_profile' and jsonb_typeof(p->'private_profile') is distinct from 'boolean' then perform app_private.fail('invalid_request'); end if;
   update app_private.users set private_profile=coalesce((p->>'private_profile')::boolean,private_profile) where id=p_actor;
  end if;
  return (select jsonb_build_object('private_profile',private_profile) from app_private.users where id=p_actor);
 end if;
 result:=app_private.rpc_before_retirement(p_actor,p_action,p);
 if p_action='app.config' then return result-array['support_url','privacy_url','terms_url']; end if;
 return result;
end $$;

alter function public.app_economy(uuid,text,jsonb) set schema app_private;
alter function app_private.app_economy(uuid,text,jsonb) rename to economy_before_retirement;
create function public.app_economy(p_actor uuid,p_action text,p_payload jsonb default '{}')
returns jsonb language plpgsql security invoker set search_path='' as $$
begin
 if split_part(p_action,'.',1) in('gifts','inventory') then perform app_private.fail('feature_removed'); end if;
 return app_private.economy_before_retirement(p_actor,p_action,p_payload);
end $$;

-- All old direct gift entry points, including the former public received list,
-- fail before reading receipts or mutating any financial state.
create or replace function public.app_gifts(p_actor uuid,p_action text,p_payload jsonb default '{}')
returns jsonb language plpgsql security invoker set search_path='' as $$
begin
 perform app_private.fail('feature_removed');
 return null;
end $$;

alter function public.app_worker(text,jsonb) set schema app_private;
alter function app_private.app_worker(text,jsonb) rename to worker_before_retirement;
create function public.app_worker(p_action text,p_payload jsonb default '{}')
returns jsonb language plpgsql security invoker set search_path='' as $$
begin
 if split_part(p_action,'.',1) in('push','device','devices','gift','gifts','inventory') then perform app_private.fail('feature_removed'); end if;
 return app_private.worker_before_retirement(p_action,p_payload);
end $$;

alter function public.app_admin(uuid,text,jsonb) set schema app_private;
alter function app_private.app_admin(uuid,text,jsonb) rename to admin_before_retirement;
create function public.app_admin(p_actor uuid,p_action text,p_payload jsonb default '{}')
returns jsonb language plpgsql security invoker set search_path='' as $$
declare p jsonb:=coalesce(p_payload,'{}'); current_config jsonb;
begin
 if p_action<>'admin.config.update' then return app_private.admin_before_retirement(p_actor,p_action,p); end if;
 if p_actor is null then perform app_private.fail('forbidden'); end if;
 perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended('actor:'||p_actor::text,0));
 perform 1 from app_private.users where id=p_actor and state='active' and is_admin for share;
 if not found then perform app_private.fail('forbidden'); end if;
 if jsonb_typeof(p) is distinct from 'object' then perform app_private.fail('invalid_request'); end if;
 if p ?| array['support_url','privacy_url','terms_url'] then perform app_private.fail('feature_removed'); end if;
 if p-'share_base_url'<>'{}'::jsonb then perform app_private.fail('invalid_request'); end if;
 if p ? 'share_base_url' and p->'share_base_url'<>'null'::jsonb then
  if jsonb_typeof(p->'share_base_url') is distinct from 'string' or p->>'share_base_url' !~ '^https://[^/[:space:]?#]+(/[^[:space:]]*)?$' then perform app_private.fail('invalid_request'); end if;
 end if;
 insert into app_private.config(key,value) values('public','{}') on conflict do nothing;
 select value into current_config from app_private.config where key='public' for update;
 current_config:=current_config-array['support_url','privacy_url','terms_url'];
 if p ? 'share_base_url' then current_config:=jsonb_strip_nulls(current_config||p); end if;
 update app_private.config set value=current_config where key='public';
 insert into app_private.admin_audit(actor_id,action,target) values(p_actor,p_action,null);
 return jsonb_build_object('updated',true,'id',null);
end $$;

-- Existing RPC names remain service-only invokers. No privileged public bypass
-- is introduced, and the new trigger helpers live only in the private schema.
revoke all on function public.app_rpc(uuid,text,jsonb),public.app_economy(uuid,text,jsonb),public.app_gifts(uuid,text,jsonb),public.app_worker(text,jsonb),public.app_admin(uuid,text,jsonb),
 app_private.rpc_before_retirement(uuid,text,jsonb),app_private.economy_before_retirement(uuid,text,jsonb),app_private.worker_before_retirement(text,jsonb),app_private.admin_before_retirement(uuid,text,jsonb),app_private.suppress_retired_push(),app_private.reject_retired_device()
from public,anon,authenticated;
grant execute on function public.app_rpc(uuid,text,jsonb),public.app_economy(uuid,text,jsonb),public.app_gifts(uuid,text,jsonb),public.app_worker(text,jsonb),public.app_admin(uuid,text,jsonb),
 app_private.rpc_before_retirement(uuid,text,jsonb),app_private.economy_before_retirement(uuid,text,jsonb),app_private.worker_before_retirement(text,jsonb),app_private.admin_before_retirement(uuid,text,jsonb),app_private.suppress_retired_push(),app_private.reject_retired_device()
to service_role;
commit;
