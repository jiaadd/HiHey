begin;
-- A projection of platform gift operations. Never a wallet, reusable inventory,
-- withdrawable balance, or locally mutable financial authority.
create table app_private.gift_receipts (
 id uuid primary key default gen_random_uuid(), sender_id uuid not null references app_private.users,
 recipient_id uuid not null references app_private.users, sender_subject text not null, recipient_subject text not null,
 post_id uuid not null references app_private.posts, gift_id text not null check(length(gift_id) between 1 and 128),
 request_id uuid not null, state text not null default 'pending' check(state in('pending','succeeded','failed','refunded')),
 gift_name text, gift_image_url text, amount bigint check(amount>=0), platform_reference text,
 created_at timestamptz not null default now(), updated_at timestamptz not null default now(), unique(sender_id,request_id)
);
create index gift_recipient_state on app_private.gift_receipts(recipient_id,state,created_at desc);
create table app_private.gift_events (event_id text primary key check(length(event_id) between 1 and 200),receipt_id uuid not null references app_private.gift_receipts,event_state text not null,created_at timestamptz not null default now());
alter table app_private.gift_receipts enable row level security;
alter table app_private.gift_events enable row level security;
revoke all on app_private.gift_receipts,app_private.gift_events from public,anon,authenticated;
grant all on app_private.gift_receipts,app_private.gift_events to service_role;

create function public.app_gifts(p_actor uuid,p_action text,p_payload jsonb default '{}') returns jsonb language plpgsql security invoker set search_path='' as $$
#variable_conflict use_variable
declare a uuid:=p_actor; p jsonb:=coalesce(p_payload,'{}'); receipt app_private.gift_receipts; author app_private.users; post app_private.posts; target uuid; result jsonb;
begin
 case p_action
 when 'received' then
  target:=coalesce((p->>'user_id')::uuid,a);
  if not app_private.active(target) or app_private.blocked(a,target) or (target is distinct from a and exists(select 1 from app_private.users where id=target and private_profile) and not exists(select 1 from app_private.follows where owner_id=a and target_id=target)) then perform app_private.fail('not_found'); end if;
  with page as (select * from app_private.gift_receipts where recipient_id=target and state='succeeded' and (app_private.visible_post(post_id,a) or a=recipient_id) and not app_private.blocked(a,sender_id) and (not(p ? 'cursor') or (created_at,id)<((p->'cursor'->>'created_at')::timestamptz,(p->'cursor'->>'id')::uuid)) order by created_at desc,id desc limit 25)
  select jsonb_build_object('items',coalesce(jsonb_agg(jsonb_build_object('id',id,'gift_id',gift_id,'name',gift_name,'image_url',gift_image_url,'quantity',1,'post_id',post_id,'created_at',created_at,'sender',app_private.profile_json(sender_id,a)) order by created_at desc,id desc),'[]'),'next_cursor',case when count(*)=25 then (select jsonb_build_object('created_at',created_at,'id',id) from page order by created_at,id limit 1) else null end) into result from page;
  return result;
 when 'prepare' then
  if not app_private.active(a) then perform app_private.fail('unauthorized'); end if;
  select * into post from app_private.posts where id=(p->>'post_id')::uuid and kind='video';
  if not found or not app_private.visible_post(post.id,a) or post.author_id=a then perform app_private.fail('invalid_post'); end if;
  select * into author from app_private.users where id=post.author_id;
  insert into app_private.gift_receipts(sender_id,recipient_id,sender_subject,recipient_subject,post_id,gift_id,request_id,gift_name,gift_image_url) select a,author.id,u.platform_subject,author.platform_subject,post.id,p->>'gift_id',(p->>'request_id')::uuid,p->>'gift_name',p->>'gift_image_url' from app_private.users u where u.id=a on conflict(sender_id,request_id) do nothing;
  select * into receipt from app_private.gift_receipts where sender_id=a and request_id=(p->>'request_id')::uuid;
  if receipt.post_id<>post.id or receipt.gift_id<>p->>'gift_id' then perform app_private.fail('idempotency_conflict'); end if;
  return to_jsonb(receipt);
 when 'confirm','event' then
  select * into receipt from app_private.gift_receipts where id=(p->>'id')::uuid for update;
  if not found then perform app_private.fail('not_found'); end if;
  if p->>'subject' is distinct from receipt.sender_subject or p->>'recipient_subject' is distinct from receipt.recipient_subject or p->>'post_id' is distinct from receipt.post_id::text or p->>'gift_id' is distinct from receipt.gift_id or p->>'operation_id' is distinct from receipt.id::text then perform app_private.fail('idempotency_conflict'); end if;
  if p->>'status' not in('pending','succeeded','failed','refunded') then perform app_private.fail('invalid_state'); end if;
  if p_action='event' then
   insert into app_private.gift_events(event_id,receipt_id,event_state) values(p->>'event_id',receipt.id,p->>'status') on conflict do nothing;
   if not found then
    if exists(select 1 from app_private.gift_events where event_id=p->>'event_id' and (receipt_id<>receipt.id or event_state<>p->>'status')) then perform app_private.fail('idempotency_conflict'); end if;
    return jsonb_build_object('duplicate',true);
   end if;
  elsif a is null or a<>receipt.sender_id then perform app_private.fail('forbidden'); end if;
  if p->>'status'='succeeded' and (p->>'amount')::bigint is null then perform app_private.fail('invalid_request'); end if;
  -- Refund is terminal: an old success response cannot restore its public exhibit.
  if receipt.state<>'refunded' then update app_private.gift_receipts set state=case when state='succeeded' and p->>'status' in('pending','failed') then state else p->>'status' end,amount=coalesce((p->>'amount')::bigint,amount),platform_reference=coalesce(p->>'reference',platform_reference),updated_at=now() where id=receipt.id; end if;
  return jsonb_build_object('id',receipt.id,'status',(select state from app_private.gift_receipts where id=receipt.id));
 else perform app_private.fail('unknown_action');
 end case;
end $$;
revoke all on function public.app_gifts(uuid,text,jsonb) from public,anon,authenticated;
grant execute on function public.app_gifts(uuid,text,jsonb) to service_role;
commit;
