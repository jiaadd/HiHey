-- Retirement-specific regression suite only. All fixtures and the host Realtime spy roll back.
begin;
create temporary table retirement_realtime_events(payload jsonb,event text,topic text,is_private boolean);
create or replace function realtime.send(jsonb,text,text,boolean) returns void language sql as $$
 insert into pg_temp.retirement_realtime_events values($1,$2,$3,$4);
$$;
do $$
declare
 a uuid:=gen_random_uuid(); b uuid:=gen_random_uuid(); clip uuid:=gen_random_uuid();
 conversation uuid; client uuid:=gen_random_uuid(); historical uuid:=gen_random_uuid();
 operation uuid:=gen_random_uuid(); unused_media uuid:=gen_random_uuid();
 payload jsonb; r jsonb; sent jsonb; action text; endpoint text; denied boolean;
 failures text[]:='{}'; balance_before bigint; ledger_before bigint; receipts_before bigint;
 inventory_before bigint; purchases_before bigint; fn regprocedure;
begin
 insert into auth.users(id,email_confirmed_at) values(a,now()),(b,now());
 perform public.app_identity(a::text,'Retirement sender',true);
 perform public.app_identity(b::text,'Retirement admin',true);
 update app_private.users set is_admin=true where id=b;
 insert into app_private.posts(id,author_id,kind,body,request_id,status)
 values(clip,b,'video','Retained historical video',gen_random_uuid(),'published');
 -- Existing financial and gift history must remain readable and unchanged.
 perform app_private.wallet_change(a,-10,'gift','retirement-history');
 insert into app_private.inventory(user_id,gift_id,quantity) values(a,'rose',2);
 insert into app_private.gift_receipts(id,sender_id,recipient_id,sender_subject,recipient_subject,post_id,gift_id,request_id,state,gift_name,amount,payment_source,max_diamonds)
 values(historical,a,b,a::text,b::text,clip,'rose',gen_random_uuid(),'succeeded','Rose',10,'diamonds',10);
 insert into app_private.gift_events(event_id,receipt_id,event_state) values('retirement-history',historical,'succeeded');
 insert into app_private.inventory_purchases(user_id,gift_id,request_id,max_diamonds,diamonds) values(a,'rose',gen_random_uuid(),50,50);
 insert into app_private.purchase_receipts(transaction_id,user_id,product_id,app_account_token,bundle_id,environment,diamonds,purchased_at)
 values('retirement-history',a,'olmadivjathvlxvk',a,'test.retirement','sandbox',400,now());
 select balance into balance_before from app_private.wallets where user_id=a;
 select count(*) into ledger_before from app_private.wallet_ledger;
 select count(*) into receipts_before from app_private.gift_receipts;
 select quantity into inventory_before from app_private.inventory where user_id=a and gift_id='rose';
 select count(*) into purchases_before from app_private.purchase_receipts;
 payload:=jsonb_build_object('post_id',clip,'gift_id','rose','payment_source','diamonds','max_diamonds',50,'request_id',gen_random_uuid());

 perform set_config('role','service_role',true);
 foreach endpoint in array array['app_economy','app_rpc'] loop
  foreach action in array array['gifts.list','gifts.send','gifts.received','gifts.future','inventory.list','inventory.buy','inventory.future'] loop
   begin
    execute format('select public.%I($1,$2,$3)',endpoint) using a,action,payload;
    raise exception 'retired action unexpectedly succeeded';
   exception when others then
    if sqlerrm<>'feature_removed' then failures:=array_append(failures,endpoint||':'||action||' returned '||sqlerrm); end if;
   end;
  end loop;
 end loop;
 foreach action in array array['received','prepare','confirm','event','gifts.received'] loop
  begin
   perform public.app_gifts(a,action,payload);
   raise exception 'retired action unexpectedly succeeded';
  exception when others then
   if sqlerrm<>'feature_removed' then failures:=array_append(failures,'app_gifts:'||action||' returned '||sqlerrm); end if;
  end;
 end loop;
 foreach action in array array['devices.register','devices.unregister','devices.future'] loop
  begin
   perform public.app_rpc(a,action,jsonb_build_object('token',repeat('a',64),'environment','sandbox'));
   raise exception 'retired action unexpectedly succeeded';
  exception when others then
   if sqlerrm<>'feature_removed' then failures:=array_append(failures,'device route:'||action||' returned '||sqlerrm); end if;
  end;
 end loop;
 foreach action in array array['push.claim','push.device.authorize','push.device.finish','push.finish','push.future','device.remove','devices.register','gift.recipient'] loop
  begin
   perform public.app_worker(action,jsonb_build_object('id',1,'token',repeat('a',64),'environment','sandbox','state','sent','actor_id',a,'post_id',clip));
   raise exception 'retired action unexpectedly succeeded';
  exception when others then
   if sqlerrm<>'feature_removed' then failures:=array_append(failures,'worker:'||action||' returned '||sqlerrm); end if;
  end;
 end loop;
 if (public.app_economy(a,'wallet.get','{}')->>'balance')::bigint<>balance_before then failures:=array_append(failures,'retired actions changed wallet balance'); end if;
 r:=public.app_economy(a,'wallet.transactions','{}');
 if not exists(select 1 from jsonb_array_elements(r->'items') item where item->>'kind'='gift' and item->>'amount'='-10') then failures:=array_append(failures,'historical gift ledger disappeared from wallet history'); end if;
 if jsonb_array_length(public.app_economy(a,'wallet.products','{}')->'items')<>7 then failures:=array_append(failures,'retirement changed active recharge tiers'); end if;

 -- Keep private-profile preferences while removing notification preferences.
 r:=public.app_rpc(a,'settings.get','{}');
 if r ? 'notifications_enabled' then failures:=array_append(failures,'settings still exposes notification preference'); end if;
 r:=public.app_rpc(a,'settings.update','{"private_profile":true}');
 if r->>'private_profile' is distinct from 'true' then failures:=array_append(failures,'private-profile settings no longer work'); end if;
 begin
  perform public.app_rpc(a,'settings.update','{"notifications_enabled":true,"private_profile":false}');
  raise exception 'retired notification update unexpectedly succeeded';
 exception when sqlstate 'P0001' then
  if sqlerrm<>'feature_removed' then failures:=array_append(failures,'notification update returned '||sqlerrm); end if;
 end;
 perform set_config('role','none',true);
 if not (select private_profile from app_private.users where id=a) then failures:=array_append(failures,'rejected notification update changed privacy'); end if;
 if (select notifications_enabled from app_private.users where id=a) then failures:=array_append(failures,'new accounts still enable push'); end if;

 -- Real message writes, reads and idempotent sends survive push retirement.
 perform set_config('role','service_role',true);
 conversation:=(public.app_rpc(a,'conversations.open',jsonb_build_object('peer_id',b))->>'id')::uuid;
 perform public.app_rpc(b,'conversations.respond',jsonb_build_object('id',conversation,'accept',true));
 payload:=jsonb_build_object('conversation_id',conversation,'client_id',client,'kind','text','body','Foreground chat remains live');
 sent:=public.app_rpc(a,'messages.send',payload);
 r:=public.app_rpc(a,'messages.send',payload);
 if sent->>'id' is distinct from r->>'id' then failures:=array_append(failures,'chat retry duplicated message'); end if;
 r:=public.app_rpc(b,'messages.list',jsonb_build_object('conversation_id',conversation));
 if jsonb_array_length(r->'items')<>1 or r->'items'->0->>'body'<>'Foreground chat remains live' then failures:=array_append(failures,'foreground chat message unavailable'); end if;
 perform public.app_rpc(b,'messages.read',jsonb_build_object('conversation_id',conversation,'message_id',sent->>'id'));
 perform set_config('role','none',true);
 if exists(select 1 from app_private.push_outbox where conversation_id=conversation) then failures:=array_append(failures,'message send still enqueues push'); end if;
 if (select count(*) from pg_temp.retirement_realtime_events e where e.topic='conversation:'||conversation::text and e.event='messages_changed' and e.payload='{"refresh":true}'::jsonb and e.is_private)<>1 then failures:=array_append(failures,'message Realtime invalidation missing or duplicated'); end if;
 -- The private outbox itself suppresses writes from older dispatch paths.
 insert into app_private.push_outbox(recipient_id,conversation_id,message_id) values(b,conversation,(sent->>'id')::bigint) on conflict do nothing;
 if exists(select 1 from app_private.push_outbox where conversation_id=conversation) then failures:=array_append(failures,'direct legacy push enqueue was accepted'); end if;
 if exists(select 1 from app_private.devices) then failures:=array_append(failures,'retirement left registered devices'); end if;

 -- Only the sharing URL remains configurable; an empty update preserves it.
 insert into app_private.config(key,value) values('public','{"share_base_url":"https://share.test/original","support_url":"https://old.test/support","privacy_url":"https://old.test/privacy","terms_url":"https://old.test/terms"}')
 on conflict(key) do update set value=excluded.value;
 perform set_config('role','service_role',true);
 r:=public.app_rpc(null,'app.config','{}');
 if r ?| array['support_url','privacy_url','terms_url'] or r->>'share_base_url'<>'https://share.test/original' then failures:=array_append(failures,'public config exposes retired hosting or loses share URL'); end if;
 foreach action in array array['support_url','privacy_url','terms_url'] loop
  begin
   perform public.app_admin(b,'admin.config.update',jsonb_build_object(action,'https://old.test/retired'));
   raise exception 'retired hosting update unexpectedly succeeded';
  exception when sqlstate 'P0001' then
   if sqlerrm<>'feature_removed' then failures:=array_append(failures,'retired admin config:'||action||' returned '||sqlerrm); end if;
  end;
 end loop;
 denied:=false;
 begin perform public.app_admin(a,'admin.config.update','{"share_base_url":"https://unauthorized.test"}'); exception when sqlstate 'P0001' then if sqlerrm='forbidden' then denied:=true; else raise; end if; end;
 if not denied then failures:=array_append(failures,'nonadmin changed share configuration'); end if;
 perform public.app_admin(b,'admin.config.update','{"share_base_url":"https://share.test/new"}');
 perform public.app_admin(b,'admin.config.update','{}');
 r:=public.app_rpc(null,'app.config','{}');
 if r->>'share_base_url' is distinct from 'https://share.test/new' or r ?| array['support_url','privacy_url','terms_url'] then failures:=array_append(failures,'share configuration update or omission handling failed'); end if;
 denied:=false;
 begin perform public.app_admin(b,'admin.config.update','{"unexpected_url":"https://extra.test"}'); exception when sqlstate 'P0001' then if sqlerrm='invalid_request' then denied:=true; else raise; end if; end;
 if not denied then failures:=array_append(failures,'unknown public configuration key accepted'); end if;
 perform set_config('role','none',true);
 if (select value ?| array['support_url','privacy_url','terms_url'] from app_private.config where key='public') then failures:=array_append(failures,'admin config retained retired keys in storage'); end if;

 -- Existing Cron entry points still delegate to operations and media cleanup.
 insert into app_private.operations(id,user_id,subject,request_id,kind,payload) values(operation,a,a::text,gen_random_uuid(),'delete_account','{}');
 insert into app_private.media(id,owner_id,purpose,path,content_type,byte_count,created_at)
 values(unused_media,a,'post','retirement/'||unused_media::text,'image/jpeg',10,now()-interval '2 days');
 perform set_config('role','service_role',true);
 r:=public.app_worker('operation.pending','{}');
 if not exists(select 1 from jsonb_array_elements(r->'items') item where item->>'id'=operation::text) then failures:=array_append(failures,'operation worker no longer delegates'); end if;
 r:=public.app_worker('cleanup.claim','{}');
 if not exists(select 1 from jsonb_array_elements(r->'items') item where item->>'id'=unused_media::text) then failures:=array_append(failures,'cleanup worker no longer delegates'); end if;
 r:=public.app_worker('cleanup.finish',jsonb_build_object('id',unused_media));
 if r->>'updated' is distinct from 'true' then failures:=array_append(failures,'cleanup finish failed'); end if;
 perform set_config('role','none',true);

 if (select count(*) from app_private.wallet_ledger)<>ledger_before
  or (select balance from app_private.wallets where user_id=a)<>balance_before
  or (select count(*) from app_private.gift_receipts)<>receipts_before
  or (select quantity from app_private.inventory where user_id=a and gift_id='rose')<>inventory_before
  or (select count(*) from app_private.purchase_receipts)<>purchases_before
  or not exists(select 1 from app_private.inventory_purchases where user_id=a)
  or not exists(select 1 from app_private.gift_events where receipt_id=historical) then
  failures:=array_append(failures,'retirement endpoints mutated retained financial/gift history');
 end if;
 foreach fn in array array['public.app_rpc(uuid,text,jsonb)'::regprocedure,'public.app_economy(uuid,text,jsonb)'::regprocedure,'public.app_gifts(uuid,text,jsonb)'::regprocedure,'public.app_worker(text,jsonb)'::regprocedure,'public.app_admin(uuid,text,jsonb)'::regprocedure] loop
  if has_function_privilege('anon',fn,'execute') or has_function_privilege('authenticated',fn,'execute') or not has_function_privilege('service_role',fn,'execute')
   or (select prosecdef from pg_proc where oid=fn) then failures:=array_append(failures,'RPC privilege boundary changed: '||fn::text); end if;
 end loop;
 if cardinality(failures)>0 then raise exception 'Retirement invariants failed: %',array_to_string(failures,'; '); end if;
end $$;
rollback;
