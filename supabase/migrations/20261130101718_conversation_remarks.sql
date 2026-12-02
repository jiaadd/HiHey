-- Personal chat labels are stored on the requesting member's private row.
-- They never replace the peer's public name or generate conversation activity.
alter table app_private.conversation_members
 add column remark text not null default ''
 constraint conversation_member_remark_length check(char_length(remark)<=40);

create function app_private.erase_member_remarks_on_deletion()
returns trigger language plpgsql security invoker set search_path='' as $$
begin
 update app_private.conversation_members set remark='' where user_id=new.id and remark<>'';
 return new;
end $$;

create trigger erase_member_remarks_on_deletion
after update of state on app_private.users
for each row when (new.state='deleted' and old.state is distinct from new.state)
execute function app_private.erase_member_remarks_on_deletion();

create or replace function app_private.conversation_json(c uuid,a uuid)
returns jsonb language sql stable security invoker set search_path='' as $$
 select jsonb_build_object(
  'id',c0.id,'state',state,'initiator_id',initiator_id,
  'peer',app_private.profile_json(case when member_low=a then member_high else member_low end,a),
  'remark',cm.remark,
  'peer_last_read_id',(select read_id from app_private.conversation_members where conversation_id=c and user_id<>a),
  'last_message',(select app_private.message_json(id,a) from app_private.messages where conversation_id=c and id>cm.deleted_through order by id desc limit 1),
  'unread_count',case when state='accepted' then (select count(*) from app_private.messages where conversation_id=c and sender_id<>a and id>greatest(cm.read_id,cm.deleted_through)) else 0 end,
  'updated_at',updated_at)
 from app_private.conversations c0
 join app_private.conversation_members cm on cm.conversation_id=c0.id and cm.user_id=a
 where c0.id=c;
$$;

create or replace function public.app_rpc(p_actor uuid,p_action text,p_payload jsonb default '{}')
returns jsonb language plpgsql security invoker set search_path='' as $$
declare r jsonb; op app_private.operations; c app_private.conversations; label text;
begin
 if p_actor is not null then
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended('actor:'||p_actor::text,0));
 end if;
 if p_action='conversations.remark' then
  if p_actor is null then perform app_private.fail('unauthorized'); end if;
  perform 1 from app_private.users where id=p_actor for share;
  if not app_private.active(p_actor) then perform app_private.fail('unauthorized'); end if;
  if jsonb_typeof(p_payload->'remark') is distinct from 'string'
   or p_payload->>'id' is null then perform app_private.fail('invalid_request'); end if;
  label:=regexp_replace(p_payload->>'remark','^[[:space:]]+|[[:space:]]+$','','g');
  if char_length(label)>40 then perform app_private.fail('invalid_request'); end if;
  select * into c from app_private.conversations where id=(p_payload->>'id')::uuid;
  if not found or p_actor not in(c.member_low,c.member_high) then perform app_private.fail('conversation_unavailable'); end if;
  -- Use the same pair lock as block/send so a concurrent block cannot race this update.
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(c.member_low::text||c.member_high::text,0));
  c:=app_private.require_conversation(c.id,p_actor);
  update app_private.conversation_members set remark=label
   where conversation_id=c.id and user_id=p_actor;
  if not found then perform app_private.fail('conversation_unavailable'); end if;
  return app_private.conversation_json(c.id,p_actor);
 end if;

 -- Preserve the existing social/economy transaction boundary unchanged.
 r:=app_private.social_core(p_actor,p_action,p_payload);
 if p_action in('posts.publish','posts.publish.prepare') and p_payload->>'kind'='video' then
  select * into op from app_private.operations where id=(r->>'operation_id')::uuid for update;
  if op.state='created' then
   perform app_private.wallet_change(p_actor,-50,'publish_video','publication:'||op.id::text);
   update app_private.posts set status='pending_review' where id=op.post_id and status='draft';
   if not found then perform app_private.fail('invalid_state'); end if;
   update app_private.operations set state='completed',platform_reference=null,updated_at=now() where id=op.id;
  elsif op.state not in('completed','refunded') then perform app_private.fail('invalid_state'); end if;
  return app_private.post_json(op.post_id,p_actor)||jsonb_build_object('operation_id',op.id);
 end if;
 return r;
end $$;

-- Keep RLS and the original service-only privilege boundary explicit.
alter table app_private.conversation_members enable row level security;
revoke all on app_private.conversation_members from public,anon,authenticated;
revoke all on function app_private.conversation_json(uuid,uuid),app_private.erase_member_remarks_on_deletion(),public.app_rpc(uuid,text,jsonb) from public,anon,authenticated;
grant execute on function app_private.conversation_json(uuid,uuid),app_private.erase_member_remarks_on_deletion(),public.app_rpc(uuid,text,jsonb) to service_role;
