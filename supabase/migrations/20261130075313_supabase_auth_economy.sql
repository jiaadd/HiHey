-- Local source migration; Supabase CLI unavailable in authoring environment.
-- Supersedes external identity/wallet ownership from migrations 1-4. IAP only is external.
begin;
create table app_private.wallets (
 user_id uuid primary key references app_private.users,
 balance bigint not null default 0 check(balance>=0), created_at timestamptz not null default now()
);
create table app_private.wallet_ledger (
 seq bigint generated always as identity primary key, user_id uuid not null references app_private.users,
 amount bigint not null check(amount<>0), kind text not null check(kind in('registration','purchase','checkin','publish_video','publication_refund','gift')),
 operation_key text not null, balance_after bigint not null check(balance_after>=0), created_at timestamptz not null default now(),
 unique(user_id,operation_key)
);
create index wallet_ledger_owner_seq on app_private.wallet_ledger(user_id,seq desc);
create table app_private.recharge_products (
 id text primary key, product_id text unique, diamonds bigint not null check(diamonds>0), usd numeric(8,2) not null check(usd>0), active boolean not null default false,
 check(not active or product_id is not null)
);
insert into app_private.recharge_products(id,product_id,diamonds,usd,active) values
 ('tier_099','olmadivjathvlxvk',400,0.99,true),('tier_199','haafuknpqfhzwgfx',800,1.99,true),
 ('tier_499','htpgpussncayyktu',2450,4.99,true),('tier_999','pmmcyrvdfibcxwvw',5150,9.99,true),
 ('tier_1999','uezmejyciilxoqgu',10800,19.99,true),('tier_2999',null,16800,29.99,false),
 ('tier_4999','ddzhwlkqljhqenqn',29400,49.99,true),('tier_9999','pxjdtdjxwnsggvnw',63700,99.99,true);
create table app_private.purchase_receipts (
 transaction_id text primary key check(length(transaction_id) between 1 and 128), user_id uuid not null references app_private.users,
 product_id text not null, app_account_token uuid not null, bundle_id text not null, environment text not null check(environment in('sandbox','production')),
 diamonds bigint not null check(diamonds>0), purchased_at timestamptz not null, created_at timestamptz not null default now()
);
create index purchase_receipts_user on app_private.purchase_receipts(user_id,created_at desc);
create table app_private.checkins (
 user_id uuid primary key references app_private.users, claimed_date date not null, day integer not null check(day between 1 and 8), request_id uuid not null
);
create table app_private.checkin_claims (
 user_id uuid not null references app_private.users, claimed_date date not null, day integer not null check(day between 1 and 8), request_id uuid not null, primary key(user_id,claimed_date), unique(user_id,request_id)
);
create table app_private.gift_catalog (
 id text primary key check(length(id) between 1 and 128), name text not null, image_url text, diamonds bigint not null check(diamonds>0), active boolean not null default true
);
insert into app_private.gift_catalog(id,name,diamonds) values('lotus','Lotus',50),('sun_salutation','Sun salutation',100),('yoga_mat','Yoga mat',200);
create table app_private.inventory (
 user_id uuid not null references app_private.users,gift_id text not null references app_private.gift_catalog,quantity bigint not null check(quantity>=0),primary key(user_id,gift_id)
);
-- Immutable receipts remain display only; receiving never creates inventory or balance.
insert into app_private.config(key,value) values('iap','{}') on conflict do nothing;

create function app_private.wallet_change(a uuid,delta bigint,p_kind text,p_key text) returns bigint language plpgsql security invoker set search_path='' as $$
declare old app_private.wallet_ledger; total bigint;
begin
 if delta=0 or delta is null or p_key is null then perform app_private.fail('invalid_request'); end if;
 insert into app_private.wallets(user_id) values(a) on conflict do nothing;
 select balance into total from app_private.wallets where user_id=a for update;
 select * into old from app_private.wallet_ledger where user_id=a and operation_key=p_key;
 if found then
  if old.amount<>delta or old.kind<>p_kind then perform app_private.fail('idempotency_conflict'); end if;
  return total;
 end if;
 if total+delta<0 then perform app_private.fail('insufficient_balance'); end if;
 update app_private.wallets set balance=total+delta where user_id=a returning balance into total;
 insert into app_private.wallet_ledger(user_id,amount,kind,operation_key,balance_after) values(a,delta,p_kind,p_key,total);
 return total;
end $$;

create function app_private.checkin_day(last_date date,last_day integer,today date) returns integer language sql immutable set search_path='' as $$
 select case when last_date=today then last_day when last_date=today-1 then (last_day%8)+1 else 1 end;
$$;

-- Only this private helper reads Supabase-managed Auth tables. Do not grant
-- service_role broad SELECT on auth.sessions or expose auth state in Data API.
create function app_private.auth_state(p_subject uuid,p_session_id uuid default null) returns jsonb language plpgsql stable security definer set search_path='' as $$
declare confirmed boolean;
begin
 select email_confirmed_at is not null into confirmed from auth.users where id=p_subject and (banned_until is null or banned_until<=now());
 if not found then perform app_private.fail('unauthorized'); end if;
 if p_session_id is not null and not exists(select 1 from auth.sessions where id=p_session_id and user_id=p_subject) then perform app_private.fail('unauthorized'); end if;
 return jsonb_build_object('email_verified',confirmed);
end $$;
revoke all on function app_private.auth_state(uuid,uuid) from public,anon,authenticated;

create function public.app_auth_session(p_subject uuid,p_session_id uuid) returns jsonb language plpgsql security invoker set search_path='' as $$
begin
 if p_subject is null or p_session_id is null then perform app_private.fail('unauthorized'); end if;
 perform app_private.auth_state(p_subject,p_session_id);
 if exists(select 1 from app_private.users where id=p_subject and state in('banned','deleted')) then perform app_private.fail('account_unavailable'); end if;
 return jsonb_build_object('active',true);
end $$;

create or replace function public.app_identity(p_subject text,p_name text,p_verified boolean) returns jsonb language plpgsql security invoker set search_path='' as $$
declare u app_private.users; auth_id uuid; confirmed boolean;
begin
 begin auth_id:=p_subject::uuid; exception when invalid_text_representation then perform app_private.fail('unauthorized'); end;
 if auth_id is null then perform app_private.fail('unauthorized'); end if;
 confirmed:=(app_private.auth_state(auth_id)->>'email_verified')::boolean;
 perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended('actor:'||auth_id::text,0));
 perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended('subject:'||p_subject,0));
 if exists(select 1 from app_private.revoked_subjects where subject_hash=encode(sha256(convert_to(p_subject,'UTF8')),'hex')) then perform app_private.fail('account_unavailable'); end if;
 insert into app_private.users(id,platform_subject,display_name) values(auth_id,auth_id::text,coalesce(nullif(left(trim(p_name),80),''),'Yoga member')) on conflict(id) do nothing;
 select * into u from app_private.users where id=auth_id;
 if u.state in('banned','deleted') then perform app_private.fail('account_unavailable'); end if;
 insert into app_private.wallets(user_id) values(u.id) on conflict do nothing;
 if p_verified and confirmed and u.state='active' then perform app_private.wallet_change(u.id,100,'registration','registration'); end if;
 return app_private.profile_json(u.id,u.id)||jsonb_build_object('state',u.state);
end $$;

-- Move previous implementation into the private schema; no bypass route is exposed.
alter function public.app_rpc(uuid,text,jsonb) set schema app_private;
alter function app_private.app_rpc(uuid,text,jsonb) rename to social_core;
alter function public.app_admin(uuid,text,jsonb) set schema app_private;
alter function app_private.app_admin(uuid,text,jsonb) rename to admin_core;
alter function public.app_worker(text,jsonb) set schema app_private;
alter function app_private.app_worker(text,jsonb) rename to worker_core;
alter function public.app_gifts(uuid,text,jsonb) set schema app_private;
alter function app_private.app_gifts(uuid,text,jsonb) rename to gifts_core;

create function public.app_rpc(p_actor uuid,p_action text,p_payload jsonb default '{}') returns jsonb language plpgsql security invoker set search_path='' as $$
declare r jsonb; op app_private.operations;
begin
 if p_actor is not null then perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended('actor:'||p_actor::text,0)); end if;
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

create function app_private.refund_publication(p_id uuid) returns jsonb language plpgsql security invoker set search_path='' as $$
declare op app_private.operations;
begin
 select * into op from app_private.operations where id=p_id and kind='publish_video';
 if not found then perform app_private.fail('not_found'); end if;
 perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended('actor:'||op.user_id::text,0));
 select * into op from app_private.operations where id=p_id for update;
 if op.state='refunded' then return jsonb_build_object('status','refunded','operation_id',op.id); end if;
 if op.state<>'refund_required' then perform app_private.fail('invalid_state'); end if;
 if not exists(select 1 from app_private.wallet_ledger where user_id=op.user_id and operation_key='publication:'||op.id::text and amount=-50) then perform app_private.fail('payment_not_confirmed'); end if;
 perform app_private.wallet_change(op.user_id,50,'publication_refund','publication-refund:'||op.id::text);
 update app_private.operations set state='refunded',updated_at=now() where id=op.id;
 return jsonb_build_object('status','refunded','operation_id',op.id);
end $$;

create function public.app_admin(p_actor uuid,p_action text,p_payload jsonb default '{}') returns jsonb language plpgsql security invoker set search_path='' as $$
declare r jsonb; owner_id uuid; op app_private.operations;
begin
 if p_action in('admin.post.hide','admin.post.reject','admin.post.approve') then
  select author_id into owner_id from app_private.posts where id=(p_payload->>'id')::uuid;
  if owner_id is not null then perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended('actor:'||owner_id::text,0)); end if;
 end if;
 r:=app_private.admin_core(p_actor,p_action,p_payload);
 if p_action in('admin.post.hide','admin.post.reject') then
  for op in select * from app_private.operations where post_id=(p_payload->>'id')::uuid and kind='publish_video' and state='refund_required' loop perform app_private.refund_publication(op.id); end loop;
 end if;
 return r;
end $$;

create function public.app_worker(p_action text,p_payload jsonb default '{}') returns jsonb language plpgsql security invoker set search_path='' as $$
declare op app_private.operations;
begin
 if p_action='publication.refund' then return app_private.refund_publication((p_payload->>'id')::uuid); end if;
 if p_action='account.blockers' then
  select * into op from app_private.operations where id=(p_payload->>'id')::uuid and kind='delete_account';
  if not found then perform app_private.fail('not_found'); end if;
  -- New publications debit and commit synchronously. There is no external charge to reconcile.
  return jsonb_build_object('count',0);
 end if;
 if p_action='account.finish' then
  select * into op from app_private.operations where id=(p_payload->>'id')::uuid and kind='delete_account';
  if not found then perform app_private.fail('not_found'); end if;
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended('actor:'||op.user_id::text,0));
  delete from app_private.inventory where user_id=op.user_id;
  -- Ledger and purchase IDs are retained for refund/idempotency; they are not user content.
 end if;
 return app_private.worker_core(p_action,p_payload);
end $$;

create function public.app_gifts(p_actor uuid,p_action text,p_payload jsonb default '{}') returns jsonb language plpgsql security invoker set search_path='' as $$
begin
 if p_action<>'received' then perform app_private.fail('unknown_action'); end if;
 return app_private.gifts_core(p_actor,p_action,p_payload);
end $$;
-- No external gift status or callbacks remain in this architecture.
drop function public.app_gift_pending();

-- Every cross-account gift acquires actor locks in this same UUID order,
-- before locking users/posts. Deletion/identity/moderation use the same actor keys.
create function app_private.actor_lock_order(a uuid,b uuid) returns uuid[] language sql immutable set search_path='' as $$
 select coalesce(array_agg(distinct x order by x),'{}'::uuid[]) from unnest(array[a,b]) x where x is not null;
$$;

create function public.app_economy(p_actor uuid,p_action text,p_payload jsonb default '{}') returns jsonb language plpgsql security invoker set search_path='' as $$
#variable_conflict use_variable
declare a uuid:=p_actor; p jsonb:=coalesce(p_payload,'{}'); r jsonb; total bigint; prior app_private.purchase_receipts; product app_private.recharge_products; cfg jsonb; checkin app_private.checkins; claim app_private.checkin_claims; today date:=(now() at time zone 'UTC')::date; next_day integer; gift app_private.gift_catalog; receipt app_private.gift_receipts; post app_private.posts; stock_quantity bigint; recipient_actor uuid; locked_actor uuid;
begin
 if a is null then perform app_private.fail('unauthorized'); end if;
 if p_action='gifts.send' then
  -- A nonlocking lookup establishes lock keys only; authorization is rechecked
  -- against the locked post/recipient below. Post author IDs are immutable.
  select author_id into recipient_actor from app_private.posts where id=(p->>'post_id')::uuid;
  if not found then perform app_private.fail('invalid_post'); end if;
  foreach locked_actor in array app_private.actor_lock_order(a,recipient_actor) loop
   perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended('actor:'||locked_actor::text,0));
  end loop;
 else
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended('actor:'||a::text,0));
 end if;
 perform 1 from app_private.users where id=a and state='active' for share;
 if not found then perform app_private.fail('account_unavailable'); end if;
 select balance into total from app_private.wallets where user_id=a;
 case p_action
 when 'wallet.get' then return jsonb_build_object('balance',coalesce(total,0),'app_account_token',a);
 when 'wallet.products' then
  return jsonb_build_object('items',coalesce((select jsonb_agg(jsonb_build_object('id',id,'product_id',product_id,'diamonds',diamonds,'usd',usd) order by usd) from app_private.recharge_products where active),'[]'));
 when 'wallet.transactions' then
  with page as (select * from app_private.wallet_ledger where user_id=a and seq<coalesce((p->>'cursor')::bigint,9223372036854775807) order by seq desc limit 25)
  select jsonb_build_object('items',coalesce(jsonb_agg(jsonb_build_object('id',seq,'amount',amount,'kind',kind,'balance_after',balance_after,'created_at',created_at) order by seq desc),'[]'),'next_cursor',case when count(*)=25 then min(seq)::text else null end) into r from page;
  return r;
 when 'wallet.confirm' then
  -- Edge supplies ONLY a fully verified trusted verifier result. The client cannot call this RPC.
  if p->>'app_account_token' is distinct from a::text or length(coalesce(p->>'transaction_id','')) not between 1 and 128 or p->>'purchased_at' is null then perform app_private.fail('invalid_request'); end if;
  cfg:=(select value from app_private.config where key='iap');
  if coalesce(cfg->>'bundle_id','')='' or cfg->>'environment' not in('sandbox','production') then perform app_private.fail('configuration_required'); end if;
  if p->>'bundle_id' is distinct from cfg->>'bundle_id' or p->>'environment' is distinct from cfg->>'environment' then perform app_private.fail('purchase_mismatch'); end if;
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended('apple-transaction:'||(p->>'transaction_id'),0));
  select * into prior from app_private.purchase_receipts where transaction_id=p->>'transaction_id';
  if found then
   if prior.user_id<>a or prior.product_id is distinct from p->>'product_id' or prior.app_account_token<>a or prior.bundle_id is distinct from p->>'bundle_id' or prior.environment is distinct from p->>'environment' or prior.purchased_at is distinct from (p->>'purchased_at')::timestamptz then perform app_private.fail('idempotency_conflict'); end if;
   return jsonb_build_object('status','confirmed','credited',true,'balance',total,'transaction_id',prior.transaction_id);
  end if;
  select * into product from app_private.recharge_products where product_id=p->>'product_id' and active;
  if not found then perform app_private.fail('product_unavailable'); end if;
  insert into app_private.purchase_receipts(transaction_id,user_id,product_id,app_account_token,bundle_id,environment,diamonds,purchased_at) values(p->>'transaction_id',a,product.product_id,a,p->>'bundle_id',p->>'environment',product.diamonds,(p->>'purchased_at')::timestamptz);
  total:=app_private.wallet_change(a,product.diamonds,'purchase','apple:'||(p->>'transaction_id'));
  return jsonb_build_object('status','confirmed','credited',true,'balance',total,'transaction_id',p->>'transaction_id');
 when 'rewards.status','rewards.checkin' then
  select * into checkin from app_private.checkins where user_id=a;
  next_day:=app_private.checkin_day(checkin.claimed_date,checkin.day,today);
  if p_action='rewards.checkin' then
   if p->>'request_id' is null then perform app_private.fail('invalid_request'); end if;
   perform (p->>'request_id')::uuid;
   select * into claim from app_private.checkin_claims where user_id=a and request_id=(p->>'request_id')::uuid;
   if found then return jsonb_build_object('day',claim.day,'claimed_today',claim.claimed_date=today,'diamonds',claim.day*10,'balance',total); end if;
   if checkin.claimed_date is distinct from today then
    insert into app_private.checkin_claims(user_id,claimed_date,day,request_id) values(a,today,next_day,(p->>'request_id')::uuid);
    total:=app_private.wallet_change(a,next_day*10,'checkin','checkin:'||today::text);
    insert into app_private.checkins(user_id,claimed_date,day,request_id) values(a,today,next_day,(p->>'request_id')::uuid) on conflict(user_id) do update set claimed_date=excluded.claimed_date,day=excluded.day,request_id=excluded.request_id;
   end if;
  end if;
  return jsonb_build_object('day',next_day,'claimed_today',p_action='rewards.checkin' or coalesce(checkin.claimed_date=today,false),'diamonds',next_day*10,'balance',total);
 when 'gifts.list' then return jsonb_build_object('items',coalesce((select jsonb_agg(jsonb_build_object('id',id,'name',name,'image_url',image_url,'diamonds',diamonds) order by diamonds,id) from app_private.gift_catalog where active),'[]'));
 when 'inventory.list' then
  with page as (select gift_id,quantity from app_private.inventory where user_id=a and quantity>0 and (not(p ? 'cursor') or gift_id>p->>'cursor') order by gift_id limit 25)
  select jsonb_build_object('items',coalesce(jsonb_agg(to_jsonb(page) order by gift_id),'[]'),'next_cursor',case when count(*)=25 then max(gift_id) else null end) into r from page; return r;
 when 'gifts.send' then
  if p->>'request_id' is null or p->>'gift_id' is null or p->>'post_id' is null then perform app_private.fail('invalid_request'); end if;
  select * into receipt from app_private.gift_receipts where sender_id=a and request_id=(p->>'request_id')::uuid;
  if found then
   if receipt.post_id is distinct from (p->>'post_id')::uuid or receipt.gift_id is distinct from p->>'gift_id' then perform app_private.fail('idempotency_conflict'); end if;
   return jsonb_build_object('id',receipt.id,'status',receipt.state,'balance',total);
  end if;
  select * into gift from app_private.gift_catalog where id=p->>'gift_id' and active;
  if not found then perform app_private.fail('gift_unavailable'); end if;
  select * into post from app_private.posts where id=(p->>'post_id')::uuid and kind='video' for share;
  if not found or post.author_id is distinct from recipient_actor or post.author_id=a or not app_private.visible_post(post.id,a) then perform app_private.fail('invalid_post'); end if;
  perform 1 from app_private.users where id=post.author_id and state='active' for share;
  if not found then perform app_private.fail('not_found'); end if;
  select i.quantity into stock_quantity from app_private.inventory i where user_id=a and gift_id=gift.id for update;
  insert into app_private.gift_receipts(sender_id,recipient_id,sender_subject,recipient_subject,post_id,gift_id,request_id,state,gift_name,gift_image_url,amount)
   select a,post.author_id,a::text,post.author_id::text,post.id,gift.id,(p->>'request_id')::uuid,'succeeded',gift.name,gift.image_url,case when coalesce(stock_quantity,0)>0 then 0 else gift.diamonds end returning * into receipt;
  if coalesce(stock_quantity,0)>0 then update app_private.inventory set quantity=app_private.inventory.quantity-1 where user_id=a and gift_id=gift.id;
  else total:=app_private.wallet_change(a,-gift.diamonds,'gift','gift:'||receipt.id::text); end if;
  return jsonb_build_object('id',receipt.id,'status','succeeded','balance',total);
 else perform app_private.fail('unknown_action');
 end case;
end $$;

-- Supabase Auth tokens authenticate Realtime directly. User-editable metadata
-- and the removed community_user_id ticket claim never establish membership.
create or replace function public.app_realtime_member(p_topic text) returns boolean language plpgsql stable security definer set search_path='' as $$
declare a uuid; c uuid; sid uuid;
begin
 a:=nullif(auth.jwt()->>'sub','')::uuid;
 sid:=nullif(auth.jwt()->>'session_id','')::uuid;
 if a is null or sid is null or p_topic !~ '^conversation:[0-9a-f-]{36}$' or not app_private.active(a) then return false; end if;
 if not exists(select 1 from auth.sessions where id=sid and user_id=a) or not exists(select 1 from auth.users where id=a and (banned_until is null or banned_until<=now())) then return false; end if;
 c:=substring(p_topic from 14)::uuid;
 return exists(select 1 from app_private.conversations where id=c and a in(member_low,member_high) and state='accepted' and not app_private.blocked(member_low,member_high) and app_private.active(member_low) and app_private.active(member_high));
exception when invalid_text_representation then return false;
end $$;
revoke all on function public.app_realtime_member(text) from public,anon;
grant execute on function public.app_realtime_member(text) to authenticated;

do $$ declare t text; begin foreach t in array array['wallets','wallet_ledger','recharge_products','purchase_receipts','checkins','checkin_claims','gift_catalog','inventory'] loop execute format('alter table app_private.%I enable row level security',t); execute format('revoke all on app_private.%I from public,anon,authenticated',t); execute format('grant all on app_private.%I to service_role',t); end loop; end $$;
revoke all on function public.app_economy(uuid,text,jsonb), public.app_auth_session(uuid,uuid),public.app_rpc(uuid,text,jsonb),public.app_admin(uuid,text,jsonb),public.app_worker(text,jsonb),public.app_gifts(uuid,text,jsonb) from public,anon,authenticated;
grant execute on function public.app_economy(uuid,text,jsonb),public.app_auth_session(uuid,uuid),public.app_rpc(uuid,text,jsonb),public.app_admin(uuid,text,jsonb),public.app_worker(text,jsonb),public.app_gifts(uuid,text,jsonb) to service_role;
grant execute on all functions in schema app_private to service_role;
grant usage,select on all sequences in schema app_private to service_role;
commit;
