-- Real PostgreSQL/RPC behavior only; all fixtures and charges roll back.
-- Catches payment/access bypasses, repeated charges, price races and erasure leaks.
begin;
do $$ begin
 if not exists(select 1 from information_schema.columns where table_schema='app_private' and table_name='courses' and column_name='price_diamonds')
  or to_regclass('app_private.course_unlocks') is null then
  raise exception 'Paid course schema missing: diamond unlocks are not implemented';
 end if;
end $$;

create function pg_temp.course_error(actor uuid,action text,payload jsonb,wanted text)
returns void language plpgsql as $$
begin
 begin
  perform public.app_rpc(actor,action,payload);
 exception when sqlstate 'P0001' then
  if sqlerrm=wanted then return; end if;
  raise;
 end;
 raise exception 'Course RPC accepted % (wanted %)',action,wanted;
end $$;
create function pg_temp.course_admin_error(actor uuid,payload jsonb,wanted text)
returns void language plpgsql as $$
begin
 begin
  perform public.app_admin(actor,'admin.course.save',payload);
 exception when sqlstate 'P0001' then
  if sqlerrm=wanted then return; end if;
  raise;
 end;
 raise exception 'Course editor accepted invalid/unauthorized save (wanted %)',wanted;
end $$;
grant execute on function pg_temp.course_error(uuid,text,jsonb,text),pg_temp.course_admin_error(uuid,jsonb,text) to service_role;

-- Force the second half of a real unlock transaction to fail. A debit that
-- survives this receipt error would make payment and entitlement non-atomic.
create function pg_temp.reject_fixture_course_receipt() returns trigger language plpgsql as $$
begin
 raise exception 'fixture_receipt_failure' using errcode='P0001';
end $$;
create trigger reject_fixture_course_receipt before insert on app_private.course_unlocks
for each row when(new.request_id='cc400000-0000-4000-8000-000000000003'::uuid)
execute function pg_temp.reject_fixture_course_receipt();
grant execute on function pg_temp.reject_fixture_course_receipt() to service_role;

-- Entitlements and every callable boundary must remain service-only.
do $$ declare routine text; begin
 if not (select relrowsecurity from pg_class where oid='app_private.course_unlocks'::regclass)
  or has_table_privilege('anon','app_private.course_unlocks','SELECT,INSERT,UPDATE,DELETE')
  or has_table_privilege('authenticated','app_private.course_unlocks','SELECT,INSERT,UPDATE,DELETE') then
  raise exception 'Course unlock table is exposed';
 end if;
 foreach routine in array array['public.app_rpc(uuid,text,jsonb)','public.app_admin(uuid,text,jsonb)',
  'app_private.rpc_before_paid_courses(uuid,text,jsonb)','app_private.admin_before_paid_courses(uuid,text,jsonb)'] loop
  if has_function_privilege('anon',routine,'EXECUTE') or has_function_privilege('authenticated',routine,'EXECUTE')
   or not has_function_privilege('service_role',routine,'EXECUTE') then raise exception 'Course routine privilege leak: %',routine; end if;
 end loop;
 if exists(select 1 from pg_proc where oid in('public.app_rpc(uuid,text,jsonb)'::regprocedure,'public.app_admin(uuid,text,jsonb)'::regprocedure) and prosecdef) then
  raise exception 'Public privileged course entry point introduced';
 end if;
end $$;

insert into auth.users(id,email_confirmed_at) values
 ('cc100000-0000-4000-8000-000000000001',now()),('cc100000-0000-4000-8000-000000000002',now()),
 ('cc100000-0000-4000-8000-000000000003',now()),('cc100000-0000-4000-8000-000000000004',now());
set local role service_role;
do $$
declare
 admin_id uuid:='cc100000-0000-4000-8000-000000000001'; buyer uuid:='cc100000-0000-4000-8000-000000000002';
 poor uuid:='cc100000-0000-4000-8000-000000000003'; other_id uuid:='cc100000-0000-4000-8000-000000000004';
 free_id uuid:='cc200000-0000-4000-8000-000000000001'; paid uuid:='cc200000-0000-4000-8000-000000000002';
 draft_id uuid:='cc200000-0000-4000-8000-000000000003';
 free_media uuid:='cc300000-0000-4000-8000-000000000001'; paid_media uuid:='cc300000-0000-4000-8000-000000000002';
 draft_media uuid:='cc300000-0000-4000-8000-000000000003'; image_id uuid:='cc300000-0000-4000-8000-000000000004';
 request_id uuid:='cc400000-0000-4000-8000-000000000001'; failed_request uuid:='cc400000-0000-4000-8000-000000000002';
 actor uuid; bad jsonb; saved jsonb; free_payload jsonb; paid_payload jsonb; purchase_payload jsonb; r jsonb; item jsonb; op uuid;
begin
 foreach actor in array array[admin_id,buyer,poor,other_id] loop
  perform public.app_identity(actor::text,'Course fixture',true);
 end loop;
 update app_private.users set is_admin=true where id=admin_id;
 perform app_private.wallet_change(poor,-71,'publish_video','fixture-spend');
 insert into app_private.media(id,owner_id,purpose,path,content_type,byte_count,status) values
  (free_media,admin_id,'course_video','fixtures/free.mp4','video/mp4',100,'ready'),
  (paid_media,admin_id,'course_video','fixtures/paid.mp4','video/mp4',100,'ready'),
  (draft_media,admin_id,'course_video','fixtures/draft.mp4','video/mp4',100,'ready'),
  (image_id,admin_id,'course_thumbnail','fixtures/cover.jpg','image/jpeg',100,'ready');
 free_payload:=jsonb_build_object('id',free_id,'title','Free fixture','description','Free breathing practice','duration_seconds',120,
  'media_id',free_media,'thumbnail_media_id',image_id,'status','published');
 paid_payload:=free_payload||jsonb_build_object('id',paid,'title','Paid fixture','media_id',paid_media,'price_diamonds',30);
 perform public.app_admin(admin_id,'admin.course.save',free_payload);
 perform public.app_admin(admin_id,'admin.course.save',paid_payload);
 perform public.app_admin(admin_id,'admin.course.save',free_payload||jsonb_build_object('id',draft_id,'media_id',draft_media,'status','draft','price_diamonds',30));
 r:=public.app_admin(admin_id,'admin.courses','{}');
 if not exists(select 1 from jsonb_array_elements(r->'items') entry where entry->>'id'=paid::text and entry->>'price_diamonds'='30') then
  raise exception 'Admin did not persist/read diamond price';
 end if;
 -- An old editor omitting price must never turn an existing paid class free.
 perform public.app_admin(admin_id,'admin.course.save',paid_payload-'price_diamonds');
 if (select price_diamonds from app_private.courses where id=paid)<>30 then raise exception 'Omitted price reset a paid class'; end if;
 foreach bad in array array['-1'::jsonb,'1.5'::jsonb,'"30"'::jsonb,'null'::jsonb,'true'::jsonb,'9007199254740992'::jsonb] loop
  perform pg_temp.course_admin_error(admin_id,paid_payload||jsonb_build_object('price_diamonds',bad),'invalid_request');
 end loop;
 perform pg_temp.course_admin_error(buyer,paid_payload,'forbidden');

 -- Public metadata is readable; paid video identifiers/paths and progress are protected.
 r:=public.app_rpc(null,'courses.get',jsonb_build_object('id',paid));
 if r->>'title'<>'Paid fixture' or r->>'price_diamonds'<>'30' or r->>'is_unlocked'<>'false'
  or r ? 'media_id' or r ? 'media_url' or r ? 'path' or r->>'thumbnail_media_id'<>image_id::text then
  raise exception 'Locked course metadata/video boundary failed: %',r;
 end if;
 r:=public.app_rpc(buyer,'courses.list','{}');
 select entry into item from jsonb_array_elements(r->'items') entry where entry->>'id'=paid::text;
 if item is null or item->>'is_unlocked'<>'false' or item ? 'media_id' then raise exception 'List leaked paid playback'; end if;
 r:=public.app_rpc(null,'courses.get',jsonb_build_object('id',free_id));
 if r->>'is_unlocked'<>'true' or r->>'price_diamonds'<>'0' or r->>'media_id'<>free_media::text then raise exception 'Existing free class regressed'; end if;
 r:=public.app_rpc(null,'media.access',jsonb_build_object('id',free_media));
 if r->>'path'<>'fixtures/free.mp4' then raise exception 'Free playback denied'; end if;
 r:=public.app_rpc(null,'media.access',jsonb_build_object('id',image_id));
 if r->>'path'<>'fixtures/cover.jpg' then raise exception 'Public course preview denied'; end if;
 perform pg_temp.course_error(null,'media.access',jsonb_build_object('id',paid_media),'course_locked');
 perform pg_temp.course_error(buyer,'media.access',jsonb_build_object('id',paid_media),'course_locked');
 perform pg_temp.course_error(buyer,'courses.progress',jsonb_build_object('id',paid,'seconds',20),'course_locked');
 perform pg_temp.course_error(null,'courses.get',jsonb_build_object('id',draft_id),'not_found');
 perform pg_temp.course_error(buyer,'courses.unlock',jsonb_build_object('id',draft_id,'request_id',gen_random_uuid(),'max_diamonds',30),'not_found');

 purchase_payload:=jsonb_build_object('id',paid,'request_id',request_id,'max_diamonds',30);
 perform pg_temp.course_error(null,'courses.unlock',purchase_payload,'unauthorized');
 foreach bad in array array['-1'::jsonb,'0.5'::jsonb,'"30"'::jsonb,'null'::jsonb,'true'::jsonb,'9007199254740992'::jsonb] loop
  perform pg_temp.course_error(buyer,'courses.unlock',purchase_payload||jsonb_build_object('max_diamonds',bad),'invalid_request');
 end loop;
 perform pg_temp.course_error(buyer,'courses.unlock',purchase_payload-'request_id','invalid_request');
 perform pg_temp.course_error(buyer,'courses.unlock',purchase_payload||jsonb_build_object('max_diamonds',29),'price_changed');
 perform pg_temp.course_error(buyer,'courses.unlock',purchase_payload||jsonb_build_object('request_id','cc400000-0000-4000-8000-000000000003'),'fixture_receipt_failure');
 perform pg_temp.course_error(poor,'courses.unlock',purchase_payload||jsonb_build_object('request_id',failed_request),'insufficient_balance');
 if (select balance from app_private.wallets where user_id=buyer)<>100 or (select balance from app_private.wallets where user_id=poor)<>29
  or exists(select 1 from app_private.course_unlocks) or exists(select 1 from app_private.wallet_ledger where kind='course_unlock') then
  raise exception 'Failed unlock left a debit or entitlement';
 end if;

 r:=public.app_rpc(buyer,'courses.unlock',purchase_payload);
 if r->>'unlocked'<>'true' or r->>'charged_diamonds'<>'30' or r->>'balance'<>'70' then raise exception 'Unlock result is incorrect: %',r; end if;
 if (select count(*) from app_private.course_unlocks where user_id=buyer and course_id=paid)<>1
  or (select count(*) from app_private.wallet_ledger where user_id=buyer and kind='course_unlock' and amount=-30 and balance_after=70)<>1 then
  raise exception 'Unlock not paired with exactly one ledger debit';
 end if;
 -- Lost response retry and a second request for the same permanent entitlement cost zero.
 for n in 1..8 loop
  r:=public.app_rpc(buyer,'courses.unlock',purchase_payload);
  if r->>'charged_diamonds'<>'0' or r->>'balance'<>'70' then raise exception 'Retry charged twice'; end if;
 end loop;
 r:=public.app_rpc(buyer,'courses.unlock',purchase_payload||jsonb_build_object('request_id',gen_random_uuid()));
 if r->>'charged_diamonds'<>'0' or (select count(*) from app_private.wallet_ledger where user_id=buyer and kind='course_unlock')<>1 then
  raise exception 'New request charged existing permanent entitlement';
 end if;
 perform pg_temp.course_error(buyer,'courses.unlock',purchase_payload||jsonb_build_object('max_diamonds',40),'idempotency_conflict');
 perform pg_temp.course_error(buyer,'courses.unlock',purchase_payload||jsonb_build_object('id',free_id),'idempotency_conflict');
 r:=public.app_rpc(buyer,'courses.get',jsonb_build_object('id',paid));
 if r->>'is_unlocked'<>'true' or r->>'media_id'<>paid_media::text or r->>'unlocked_at' is null then raise exception 'Owned entitlement not read back'; end if;
 r:=public.app_rpc(buyer,'media.access',jsonb_build_object('id',paid_media));
 if r->>'path'<>'fixtures/paid.mp4' then raise exception 'Owned playback denied'; end if;
 perform pg_temp.course_error(other_id,'media.access',jsonb_build_object('id',paid_media),'course_locked');
 r:=public.app_rpc(other_id,'courses.get',jsonb_build_object('id',paid));
 if r->>'is_unlocked'<>'false' or r ? 'media_id' then raise exception 'Entitlement leaked to another user'; end if;

 perform public.app_rpc(buyer,'courses.progress',jsonb_build_object('id',paid,'seconds',200,'completed',true));
 perform public.app_rpc(buyer,'courses.progress',jsonb_build_object('id',paid,'seconds',12,'completed',false));
 r:=public.app_rpc(buyer,'courses.get',jsonb_build_object('id',paid));
 if r->>'progress_seconds'<>'120' or r->>'completed'<>'true' then raise exception 'Owned progress did not clamp/persist monotonically'; end if;
 r:=public.app_rpc(other_id,'courses.get',jsonb_build_object('id',paid));
 if r->>'progress_seconds'<>'0' or r->>'completed'<>'false' then raise exception 'Course progress crossed accounts'; end if;
 perform public.app_rpc(buyer,'courses.progress',jsonb_build_object('id',free_id,'seconds',18));
 r:=public.app_rpc(buyer,'courses.get',jsonb_build_object('id',free_id));
 if r->>'progress_seconds'<>'18' then raise exception 'Free progress regressed'; end if;

 -- Price edits serialize with unlock; existing owners retain permanent access.
 perform public.app_admin(admin_id,'admin.course.save',paid_payload||jsonb_build_object('price_diamonds',40));
 perform pg_temp.course_error(other_id,'courses.unlock',purchase_payload||jsonb_build_object('request_id',gen_random_uuid()),'price_changed');
 r:=public.app_rpc(buyer,'courses.unlock',purchase_payload);
 if r->>'charged_diamonds'<>'0' or r->>'balance'<>'70' then raise exception 'Price edit charged an existing owner'; end if;
 perform public.app_admin(admin_id,'admin.course.save',paid_payload||jsonb_build_object('status','hidden'));
 perform pg_temp.course_error(buyer,'courses.get',jsonb_build_object('id',paid),'not_found');
 perform pg_temp.course_error(buyer,'media.access',jsonb_build_object('id',paid_media),'not_found');
 perform public.app_admin(admin_id,'admin.course.save',paid_payload);

 -- A successful free unlock never creates a monetary receipt or debit.
 r:=public.app_rpc(other_id,'courses.unlock',jsonb_build_object('id',free_id,'request_id',gen_random_uuid(),'max_diamonds',0));
 if r->>'charged_diamonds'<>'0' or r->>'balance'<>'100' or exists(select 1 from app_private.course_unlocks where user_id=other_id) then raise exception 'Free class charged'; end if;
 -- A failed insufficient-balance request can succeed once funds actually exist.
 perform app_private.wallet_change(poor,10,'checkin','fixture-reward');
 r:=public.app_rpc(poor,'courses.unlock',purchase_payload||jsonb_build_object('request_id',failed_request));
 if r->>'charged_diamonds'<>'30' or r->>'balance'<>'9' then raise exception 'Failed request poisoned retry'; end if;

 -- Deletion revokes access immediately and erases entitlement at finalized soft deletion.
 r:=public.app_rpc(buyer,'account.delete.prepare',jsonb_build_object('request_id',gen_random_uuid())); op:=(r->>'operation_id')::uuid;
 perform pg_temp.course_error(buyer,'courses.unlock',purchase_payload,'account_unavailable');
 perform pg_temp.course_error(buyer,'media.access',jsonb_build_object('id',paid_media),'account_unavailable');
 perform public.app_worker('operation.state',jsonb_build_object('id',op,'state','charged'));
 perform public.app_worker('account.finish',jsonb_build_object('id',op));
 if exists(select 1 from app_private.course_unlocks where user_id=buyer) or exists(select 1 from app_private.course_progress where user_id=buyer)
  or not exists(select 1 from app_private.course_unlocks where user_id=poor and course_id=paid)
  or (select count(*) from app_private.wallet_ledger where user_id=buyer and kind='course_unlock')<>1 then
  raise exception 'Deletion retained entitlement/progress, erased another owner or altered financial history';
 end if;
 -- New wrapper must preserve the retired service boundaries.
 perform pg_temp.course_error(other_id,'gifts.catalog','{}','feature_removed');
 perform pg_temp.course_error(other_id,'devices.register','{}','feature_removed');
end $$;
reset role;
rollback;
