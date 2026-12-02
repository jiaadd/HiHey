-- Complete real backpack acquisition and operator review/course page loops.
-- Local source migration; Supabase CLI is unavailable in this authoring environment.
begin;
alter table app_private.wallet_ledger drop constraint wallet_ledger_kind_check;
alter table app_private.wallet_ledger add constraint wallet_ledger_kind_check check(kind in('registration','purchase','checkin','publish_video','publication_refund','gift','gift_purchase'));
create table app_private.inventory_purchases (
 id uuid primary key default gen_random_uuid(), user_id uuid not null references app_private.users,
 gift_id text not null references app_private.gift_catalog, request_id uuid not null,
 max_diamonds bigint not null check(max_diamonds between 0 and 9007199254740991), diamonds bigint not null check(diamonds>0),
 created_at timestamptz not null default now(), unique(user_id,request_id)
);
alter table app_private.inventory_purchases enable row level security;
revoke all on app_private.inventory_purchases from public,anon,authenticated;
grant all on app_private.inventory_purchases to service_role;
alter table app_private.gift_receipts add column payment_source text check(payment_source in('inventory','diamonds'));
alter table app_private.gift_receipts add column max_diamonds bigint check(max_diamonds between 0 and 9007199254740991);

alter function public.app_economy(uuid,text,jsonb) set schema app_private;
alter function app_private.app_economy(uuid,text,jsonb) rename to economy_before_page_loops;
create function public.app_economy(p_actor uuid,p_action text,p_payload jsonb default '{}') returns jsonb language plpgsql security invoker set search_path='' as $$
#variable_conflict use_variable
declare a uuid:=p_actor; p jsonb:=coalesce(p_payload,'{}'); total bigint; stock bigint; ceiling bigint; source text; rid uuid;
 gift app_private.gift_catalog; purchase app_private.inventory_purchases; receipt app_private.gift_receipts; post app_private.posts; recipient_actor uuid; locked_actor uuid;
begin
 if p_action not in('inventory.buy','gifts.send') then return app_private.economy_before_page_loops(a,p_action,p); end if;
 if a is null then perform app_private.fail('unauthorized'); end if;
 if p_action='gifts.send' then
  select author_id into recipient_actor from app_private.posts where id=(p->>'post_id')::uuid;
  if not found then perform app_private.fail('invalid_post'); end if;
  foreach locked_actor in array app_private.actor_lock_order(a,recipient_actor) loop
   perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended('actor:'||locked_actor::text,0));
  end loop;
 else perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended('actor:'||a::text,0)); end if;
 perform 1 from app_private.users where id=a and state='active' for share;
 if not found then perform app_private.fail('account_unavailable'); end if;
 select balance into total from app_private.wallets where user_id=a;
 if p->>'request_id' is null or p->>'gift_id' is null then perform app_private.fail('invalid_request'); end if;
 rid:=(p->>'request_id')::uuid;
 source:=p->>'payment_source';
 if p->>'max_diamonds' is null or p->>'max_diamonds' !~ '^[0-9]{1,16}$' then perform app_private.fail('payment_selection_required'); end if;
 ceiling:=(p->>'max_diamonds')::bigint;
 if ceiling>9007199254740991 then perform app_private.fail('payment_selection_required'); end if;
 if p_action='inventory.buy' then
  select * into purchase from app_private.inventory_purchases where user_id=a and request_id=rid;
  if found then
   if purchase.gift_id is distinct from p->>'gift_id' or purchase.max_diamonds<>ceiling then perform app_private.fail('idempotency_conflict'); end if;
   select quantity into stock from app_private.inventory where user_id=a and gift_id=purchase.gift_id;
   return jsonb_build_object('gift_id',purchase.gift_id,'quantity',coalesce(stock,0),'balance',coalesce(total,0));
  end if;
  select * into gift from app_private.gift_catalog where id=p->>'gift_id' and active for share;
  if not found then perform app_private.fail('gift_unavailable'); end if;
  if gift.diamonds>ceiling then perform app_private.fail('price_changed'); end if;
  insert into app_private.inventory_purchases(user_id,gift_id,request_id,max_diamonds,diamonds) values(a,gift.id,rid,ceiling,gift.diamonds) returning * into purchase;
  total:=app_private.wallet_change(a,-gift.diamonds,'gift_purchase','inventory-buy:'||purchase.id::text);
  insert into app_private.inventory(user_id,gift_id,quantity) values(a,gift.id,1) on conflict(user_id,gift_id) do update set quantity=app_private.inventory.quantity+1 returning quantity into stock;
  return jsonb_build_object('gift_id',gift.id,'quantity',stock,'balance',total);
 end if;
 if source is null or source not in('inventory','diamonds') or (source='inventory' and ceiling<>0) then perform app_private.fail('payment_selection_required'); end if;
 select * into receipt from app_private.gift_receipts where sender_id=a and request_id=rid;
 if found then
  if receipt.post_id is distinct from (p->>'post_id')::uuid or receipt.gift_id is distinct from p->>'gift_id' or receipt.payment_source is distinct from source or receipt.max_diamonds is distinct from ceiling then perform app_private.fail('idempotency_conflict'); end if;
  return jsonb_build_object('id',receipt.id,'status',receipt.state,'balance',total);
 end if;
 select * into gift from app_private.gift_catalog where id=p->>'gift_id' and active for share;
 if not found then perform app_private.fail('gift_unavailable'); end if;
 select * into post from app_private.posts where id=(p->>'post_id')::uuid and kind='video' for share;
 if not found or post.author_id is distinct from recipient_actor or post.author_id=a or not app_private.visible_post(post.id,a) then perform app_private.fail('invalid_post'); end if;
 perform 1 from app_private.users where id=post.author_id and state='active' for share;
 if not found then perform app_private.fail('not_found'); end if;
 select quantity into stock from app_private.inventory where user_id=a and gift_id=gift.id for update;
 if source='inventory' and coalesce(stock,0)<1 then perform app_private.fail('insufficient_inventory'); end if;
 if source='diamonds' and gift.diamonds>ceiling then perform app_private.fail('price_changed'); end if;
 insert into app_private.gift_receipts(sender_id,recipient_id,sender_subject,recipient_subject,post_id,gift_id,request_id,state,gift_name,gift_image_url,amount,payment_source,max_diamonds)
 values(a,post.author_id,a::text,post.author_id::text,post.id,gift.id,rid,'succeeded',gift.name,gift.image_url,case when source='inventory' then 0 else gift.diamonds end,source,ceiling) returning * into receipt;
 if source='inventory' then update app_private.inventory set quantity=quantity-1 where user_id=a and gift_id=gift.id;
 else total:=app_private.wallet_change(a,-gift.diamonds,'gift','gift:'||receipt.id::text); end if;
 return jsonb_build_object('id',receipt.id,'status','succeeded','balance',total);
end $$;

alter function public.app_admin(uuid,text,jsonb) set schema app_private;
alter function app_private.app_admin(uuid,text,jsonb) rename to admin_before_page_loops;
create function public.app_admin(p_actor uuid,p_action text,p_payload jsonb default '{}') returns jsonb language plpgsql security invoker set search_path='' as $$
#variable_conflict use_variable
declare p jsonb:=coalesce(p_payload,'{}'); role text; wanted text; result jsonb; target uuid; report app_private.reports; message app_private.messages; course app_private.courses; med app_private.media; thumb app_private.media; old_media uuid; old_thumbnail uuid; attachment_ids uuid[]:='{}'; target_json jsonb;
begin
 if p_action not in('admin.reports','admin.posts','admin.courses','admin.course.save','admin.report.get','admin.report.update') then return app_private.admin_before_page_loops(p_actor,p_action,p); end if;
 select case when is_admin then 'admin' else staff_role end into role from app_private.users where id=p_actor and state='active';
 if role is null or role='member' or (p_action in('admin.courses','admin.course.save') and role<>'admin') or (p_action='admin.posts' and role='support') then perform app_private.fail('forbidden'); end if;
 if p_action='admin.reports' then
  wanted:=coalesce(p->>'status','open'); if wanted not in('all','open','reviewed','dismissed') then perform app_private.fail('invalid_request'); end if;
  with page as (select * from app_private.reports where (wanted='all' or status=wanted) and (not(p ? 'cursor') or (created_at,id)<((p->'cursor'->>'created_at')::timestamptz,(p->'cursor'->>'id')::uuid)) order by created_at desc,id desc limit 25)
  select jsonb_build_object('items',coalesce(jsonb_agg(to_jsonb(page) order by created_at desc,id desc),'[]'),'next_cursor',case when count(*)=25 then (select jsonb_build_object('created_at',created_at,'id',id) from page order by created_at,id limit 1) else null end) into result from page; return result;
 elsif p_action='admin.posts' then
  wanted:=coalesce(p->>'status','pending_review'); if wanted not in('all','draft','pending_review','published','hidden','deleted') then perform app_private.fail('invalid_request'); end if;
  with page as (select * from app_private.posts where (wanted='all' or status=wanted) and seq<coalesce((p->>'cursor')::bigint,9223372036854775807) order by seq desc limit 25)
  select jsonb_build_object('items',coalesce(jsonb_agg(app_private.post_json(id,p_actor) order by seq desc),'[]'),'next_cursor',case when count(*)=25 then min(seq)::text else null end) into result from page; return result;
 elsif p_action='admin.courses' then
  with page as (select * from app_private.courses where (not(p ? 'cursor') or (created_at,id)<((p->'cursor'->>'created_at')::timestamptz,(p->'cursor'->>'id')::uuid)) order by created_at desc,id desc limit 25)
  select jsonb_build_object('items',coalesce(jsonb_agg(to_jsonb(page) order by created_at desc,id desc),'[]'),'next_cursor',case when count(*)=25 then (select jsonb_build_object('created_at',created_at,'id',id) from page order by created_at,id limit 1) else null end) into result from page; return result;
 elsif p_action='admin.course.save' then
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended('actor:'||p_actor::text,0));
  perform 1 from app_private.users where id=p_actor and state='active' and is_admin for share; if not found then perform app_private.fail('forbidden'); end if;
  target:=coalesce((p->>'id')::uuid,gen_random_uuid());
  select * into course from app_private.courses where id=target for update;
  old_media:=course.media_id; old_thumbnail:=course.thumbnail_media_id;
  select * into med from app_private.media where id=(p->>'media_id')::uuid and owner_id=p_actor and purpose='course_video' and status='ready' for update;
  if not found then perform app_private.fail('invalid_media'); end if;
  if p->>'thumbnail_media_id' is not null then select * into thumb from app_private.media where id=(p->>'thumbnail_media_id')::uuid and owner_id=p_actor and purpose='course_thumbnail' and status='ready' for update; if not found then perform app_private.fail('invalid_media'); end if; end if;
  insert into app_private.courses(id,title,description,media_id,thumbnail_media_id,duration_seconds,status) values(target,p->>'title',coalesce(p->>'description',''),med.id,thumb.id,(p->>'duration_seconds')::integer,coalesce(p->>'status','draft')) on conflict(id) do update set title=excluded.title,description=excluded.description,media_id=excluded.media_id,thumbnail_media_id=excluded.thumbnail_media_id,duration_seconds=excluded.duration_seconds,status=excluded.status;
  update app_private.media set attached=true where id in(med.id,thumb.id);
  update app_private.media m set attached=false where m.id in(old_media,old_thumbnail) and m.id not in(med.id,coalesce(thumb.id,med.id)) and not exists(select 1 from app_private.courses co where m.id in(co.media_id,co.thumbnail_media_id));
 elsif p_action in('admin.report.get','admin.report.update') then
  select * into report from app_private.reports where id=(p->>'id')::uuid for update;
  if not found then perform app_private.fail('not_found'); end if; target:=report.id;
  if p_action='admin.report.update' then
   if p->>'status' is null or p->>'status' not in('open','reviewed','dismissed') then perform app_private.fail('invalid_request'); end if;
   update app_private.reports set status=p->>'status' where id=report.id;
  else
   if report.target_type='message' then
    select * into message from app_private.messages where id=report.target_id::bigint;
    if found then
     target_json:=jsonb_build_object('id',message.id,'kind',message.kind,'body',message.body,'created_at',message.created_at,'sender',(select jsonb_build_object('id',u.id,'display_name',u.display_name) from app_private.users u where u.id=message.sender_id),'attachment_id',message.media_id,'post_id',message.post_id);
     attachment_ids:=array[message.media_id];
    end if;
   elsif report.target_type='post' then
    select jsonb_build_object('id',po.id,'kind',po.kind,'body',po.body,'status',po.status,'author',(select jsonb_build_object('id',u.id,'display_name',u.display_name) from app_private.users u where u.id=po.author_id)),array[po.media_id,po.thumbnail_media_id] into target_json,attachment_ids from app_private.posts po where po.id=report.target_id::uuid;
   else
    select jsonb_build_object('id',u.id,'display_name',u.display_name,'bio',u.bio,'state',u.state),array[u.avatar_media_id,u.cover_media_id] into target_json,attachment_ids from app_private.users u where u.id=report.target_id::uuid;
   end if;
   select jsonb_build_object('report',to_jsonb(report),'target',target_json,'_report_attachments',coalesce((select jsonb_agg(jsonb_build_object('attachment_id',m.id,'path',m.path,'content_type',m.content_type)) from app_private.media m where m.id=any(attachment_ids) and m.status='ready'),'[]')) into result;
   insert into app_private.admin_audit(actor_id,action,target) values(p_actor,p_action,report.id::text);
   return result;
  end if;
 end if;
 insert into app_private.admin_audit(actor_id,action,target) values(p_actor,p_action,target::text);
 return jsonb_build_object('updated',true,'id',target);
end $$;

-- Waiting cleanup statements must recheck the row changed by course attachment.
do $$ declare definition text; before_text text:='(m.purpose<>''profile_cover'' or not m.attached)'; begin
 definition:=pg_get_functiondef('app_private.worker_core(text,jsonb)'::regprocedure);
 if position(before_text in definition)=0 then raise exception 'Course cleanup baseline changed'; end if;
 execute replace(definition,before_text,'(m.purpose not in(''profile_cover'',''course_video'',''course_thumbnail'') or not m.attached)');
end $$;
revoke all on function public.app_economy(uuid,text,jsonb),public.app_admin(uuid,text,jsonb) from public,anon,authenticated;
grant execute on function public.app_economy(uuid,text,jsonb),public.app_admin(uuid,text,jsonb) to service_role;
grant execute on function app_private.economy_before_page_loops(uuid,text,jsonb),app_private.admin_before_page_loops(uuid,text,jsonb) to service_role;
commit;
