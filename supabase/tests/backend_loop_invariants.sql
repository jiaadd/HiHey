-- Page-loop business tests. Fixtures and all financial mutations are rolled back.
begin;
create function pg_temp.loop_denied(actor uuid, action text, payload jsonb, expected text, admin boolean default false) returns void language plpgsql as $$
begin
 begin
  if admin then perform public.app_admin(actor,action,payload); else perform public.app_economy(actor,action,payload); end if;
 exception when sqlstate 'P0001' then
  if sqlerrm<>expected then raise exception 'Expected %, received % for %',expected,sqlerrm,action; end if;
  return;
 end;
 raise exception 'Expected % to fail with %',action,expected;
end $$;
do $$
declare a uuid:='00000000-0000-4000-8000-000000000501'; b uuid:='00000000-0000-4000-8000-000000000502'; c uuid:='00000000-0000-4000-8000-000000000503'; rid uuid:=gen_random_uuid(); send_id uuid:=gen_random_uuid(); post_id uuid:=gen_random_uuid(); r jsonb; again jsonb; media jsonb; course_id uuid; conv uuid; message jsonb; report_id uuid; first_page jsonb; second_page jsonb; n integer; bad boolean; definition text;
begin
 insert into auth.users(id,email_confirmed_at) values(a,now()),(b,now()),(c,now());
 perform public.app_identity(a::text,'Loop A',true); perform public.app_identity(b::text,'Loop B',true); perform public.app_identity(c::text,'Loop C',true);
 update app_private.users set is_admin=true where id=c;
 insert into app_private.posts(id,author_id,kind,status,request_id) values(post_id,b,'video','published',gen_random_uuid());
 -- Buy one gift: actual wallet debit, stock source, stable idempotency and intent.
 r:=public.app_economy(a,'inventory.buy',jsonb_build_object('gift_id','rose','request_id',rid,'max_diamonds',50));
 again:=public.app_economy(a,'inventory.buy',jsonb_build_object('gift_id','rose','request_id',rid,'max_diamonds',50));
 if r->>'quantity'<>'1' or r->>'balance'<>'50' or r<>again then raise exception 'Inventory purchase not atomic/idempotent'; end if;
 if (select count(*) from app_private.wallet_ledger where user_id=a and kind='gift_purchase')<>1 then raise exception 'Inventory purchase ledger missing/duplicate'; end if;
 perform pg_temp.loop_denied(a,'inventory.buy',jsonb_build_object('gift_id','cola','request_id',rid,'max_diamonds',50),'idempotency_conflict');
 perform pg_temp.loop_denied(a,'inventory.buy',jsonb_build_object('gift_id','rose','request_id',rid,'max_diamonds',100),'idempotency_conflict');
 perform pg_temp.loop_denied(a,'inventory.buy',jsonb_build_object('gift_id','treasure_chest','request_id',gen_random_uuid(),'max_diamonds',100),'insufficient_balance');
 if exists(select 1 from app_private.inventory where user_id=a and gift_id='treasure_chest') then raise exception 'Failed inventory buy left stock'; end if;
 perform pg_temp.loop_denied(null,'inventory.buy',jsonb_build_object('gift_id','rose','request_id',gen_random_uuid(),'max_diamonds',50),'unauthorized');
 update app_private.users set state='banned' where id=a;
 perform pg_temp.loop_denied(a,'inventory.buy',jsonb_build_object('gift_id','rose','request_id',gen_random_uuid(),'max_diamonds',50),'account_unavailable');
 update app_private.users set state='active' where id=a;
 update app_private.gift_catalog set active=false where id='rose';
 perform pg_temp.loop_denied(a,'inventory.buy',jsonb_build_object('gift_id','rose','request_id',gen_random_uuid(),'max_diamonds',50),'gift_unavailable');
 update app_private.gift_catalog set active=true where id='rose';
 -- A displayed inventory authorization must never silently become a diamond charge.
 perform pg_temp.loop_denied(a,'gifts.send',jsonb_build_object('post_id',post_id,'gift_id','rose','request_id',gen_random_uuid()),'payment_selection_required');
 r:=public.app_economy(a,'gifts.send',jsonb_build_object('post_id',post_id,'gift_id','rose','request_id',send_id,'payment_source','inventory','max_diamonds',0));
 perform public.app_economy(a,'gifts.send',jsonb_build_object('post_id',post_id,'gift_id','rose','request_id',send_id,'payment_source','inventory','max_diamonds',0));
 perform pg_temp.loop_denied(a,'gifts.send',jsonb_build_object('post_id',post_id,'gift_id','rose','request_id',gen_random_uuid(),'payment_source','inventory','max_diamonds',0),'insufficient_inventory');
 perform pg_temp.loop_denied(a,'gifts.send',jsonb_build_object('post_id',post_id,'gift_id','rose','request_id',send_id,'payment_source','diamonds','max_diamonds',50),'idempotency_conflict');
 perform pg_temp.loop_denied(a,'gifts.send',jsonb_build_object('post_id',post_id,'gift_id','rose','request_id',send_id,'payment_source','inventory','max_diamonds',1),'payment_selection_required');
 if (public.app_economy(a,'wallet.get','{}')->>'balance')::bigint<>50 then raise exception 'Stock depletion silently debited diamonds'; end if;
 update app_private.gift_catalog set diamonds=100 where id='rose';
 perform pg_temp.loop_denied(a,'gifts.send',jsonb_build_object('post_id',post_id,'gift_id','rose','request_id',gen_random_uuid(),'payment_source','diamonds','max_diamonds',50),'price_changed');
 perform pg_temp.loop_denied(a,'inventory.buy',jsonb_build_object('gift_id','rose','request_id',gen_random_uuid(),'max_diamonds',50),'price_changed');
 update app_private.gift_catalog set diamonds=50 where id='rose';
 perform public.app_economy(a,'gifts.send',jsonb_build_object('post_id',post_id,'gift_id','rose','request_id',gen_random_uuid(),'payment_source','diamonds','max_diamonds',50));
 if (public.app_economy(a,'wallet.get','{}')->>'balance')::bigint<>0 or exists(select 1 from app_private.inventory where user_id=b) or jsonb_array_length(public.app_gifts(b,'received','{}')->'items')<>2 then raise exception 'Gift display changed receiver spendable value'; end if;
 -- Licensed course edit/publish/hide uses one existing owned, verified media row.
 media:=public.app_rpc(c,'media.prepare',jsonb_build_object('purpose','course_video','content_type','video/mp4','byte_count',100));
 perform public.app_rpc(c,'media.complete',jsonb_build_object('id',media->>'id','verified_bytes',100,'verified_type','video/mp4','duration_seconds',12,'width',1080,'height',1920));
 r:=public.app_admin(c,'admin.course.save',jsonb_build_object('title','Draft class','media_id',media->>'id','duration_seconds',12,'status','draft')); course_id:=(r->>'id')::uuid;
 if jsonb_array_length(public.app_rpc(null,'courses.list','{}')->'items')<>0 then raise exception 'Draft course leaked'; end if;
 perform pg_temp.loop_denied(a,'admin.course.save',jsonb_build_object('id',course_id,'title','Unauthorized','media_id',media->>'id','duration_seconds',12,'status','published'),'forbidden',true);
 perform public.app_admin(c,'admin.course.save',jsonb_build_object('id',course_id,'title','Published class','media_id',media->>'id','duration_seconds',12,'status','published'));
 if public.app_rpc(null,'courses.get',jsonb_build_object('id',course_id))->>'title'<>'Published class' then raise exception 'Existing course failed to publish'; end if;
 perform public.app_rpc(a,'courses.progress',jsonb_build_object('id',course_id,'seconds',7,'completed',false));
 perform public.app_rpc(a,'courses.progress',jsonb_build_object('id',course_id,'seconds',2,'completed',false));
 r:=public.app_rpc(a,'courses.get',jsonb_build_object('id',course_id)); if r->>'progress_seconds'<>'7' then raise exception 'Course progress regressed'; end if;
 perform public.app_admin(c,'admin.course.save',jsonb_build_object('id',course_id,'title','Hidden class','media_id',media->>'id','duration_seconds',12,'status','hidden'));
 if jsonb_array_length(public.app_rpc(null,'courses.list','{}')->'items')<>0 then raise exception 'Hidden course leaked'; end if;
 -- Report detail has one exact target, never unrelated conversation history/media.
 conv:=(public.app_rpc(a,'conversations.open',jsonb_build_object('peer_id',b))->>'id')::uuid;
 perform public.app_rpc(b,'conversations.respond',jsonb_build_object('id',conv,'accept',true));
 media:=public.app_rpc(a,'media.prepare',jsonb_build_object('purpose','chat_image','content_type','image/jpeg','byte_count',100,'conversation_id',conv));
 perform public.app_rpc(a,'media.complete',jsonb_build_object('id',media->>'id','verified_bytes',100,'verified_type','image/jpeg'));
 message:=public.app_rpc(a,'messages.send',jsonb_build_object('conversation_id',conv,'client_id',gen_random_uuid(),'kind','image','body','Reported attachment','media_id',media->>'id'));
 perform public.app_rpc(a,'messages.send',jsonb_build_object('conversation_id',conv,'client_id',gen_random_uuid(),'kind','text','body','unrelated-private-marker'));
 report_id:=(public.app_rpc(b,'reports.create',jsonb_build_object('target_type','message','target_id',message->>'id','reason','inappropriate_content'))->>'id')::uuid;
 perform pg_temp.loop_denied(a,'admin.report.get',jsonb_build_object('id',report_id),'forbidden',true);
 r:=public.app_admin(c,'admin.report.get',jsonb_build_object('id',report_id));
 if r->'target'->>'id'<>message->>'id' or r->'target'->>'body'<>'Reported attachment' or jsonb_array_length(r->'_report_attachments')<>1 or r::text like '%unrelated-private-marker%' then raise exception 'Report detail missing target or leaked unrelated messages'; end if;
 -- Staff access is scoped to a report, not membership in the conversation.
 update app_private.users set is_admin=false,staff_role='moderator' where id=c;
 r:=public.app_admin(c,'admin.report.get',jsonb_build_object('id',report_id));
 if r->'target'->>'id'<>message->>'id' then raise exception 'Moderator cannot review reported target'; end if;
 perform pg_temp.loop_denied(c,'admin.course.save',jsonb_build_object('id',course_id,'media_id',media->>'id'),'forbidden',true);
 update app_private.users set staff_role='support' where id=c;
 r:=public.app_admin(c,'admin.report.get',jsonb_build_object('id',report_id));
 perform pg_temp.loop_denied(c,'admin.posts','{}','forbidden',true);
 update app_private.users set is_admin=true,staff_role='member' where id=c;
 perform pg_temp.loop_denied(c,'admin.report.update',jsonb_build_object('id',report_id,'status','arbitrary'),'invalid_request',true);
 perform pg_temp.loop_denied(c,'admin.report.get',jsonb_build_object('id',gen_random_uuid()),'not_found',true);
 perform pg_temp.loop_denied(c,'admin.report.update',jsonb_build_object('id',gen_random_uuid(),'status','reviewed'),'not_found',true);
 perform public.app_admin(c,'admin.report.update',jsonb_build_object('id',report_id,'status','reviewed'));
 if (select status from app_private.reports where id=report_id)<>'reviewed' then raise exception 'Report status did not persist'; end if;
 -- Reviewed/newer entries must not starve the open queue; pagination reaches all.
 insert into app_private.reports(reporter_id,target_type,target_id,reason,status,created_at) select b,'user',a::text,'spam','reviewed',now()+g*interval '1 second' from generate_series(1,120) g;
 insert into app_private.reports(reporter_id,target_type,target_id,reason,status,created_at) select b,'user',a::text,'spam','open',now()-g*interval '1 second' from generate_series(1,28) g;
 first_page:=public.app_admin(c,'admin.reports','{}'); second_page:=public.app_admin(c,'admin.reports',jsonb_build_object('cursor',first_page->'next_cursor'));
 if jsonb_array_length(first_page->'items')<>25 or jsonb_array_length(second_page->'items')<>3 or exists(select 1 from jsonb_array_elements(first_page->'items') x where x->>'status'<>'open') then raise exception 'Open report queue is incomplete or unfiltered'; end if;
 insert into app_private.posts(author_id,kind,status,request_id) select b,'video','pending_review',gen_random_uuid() from generate_series(1,28);
 insert into app_private.posts(author_id,kind,status,request_id) select b,'post','published',gen_random_uuid() from generate_series(1,60);
 first_page:=public.app_admin(c,'admin.posts','{}'); second_page:=public.app_admin(c,'admin.posts',jsonb_build_object('cursor',first_page->'next_cursor'));
 if jsonb_array_length(first_page->'items')<>25 or jsonb_array_length(second_page->'items')<>3 or exists(select 1 from jsonb_array_elements(first_page->'items') x where x->>'status'<>'pending_review') then raise exception 'Pending post queue is incomplete or unfiltered'; end if;
 definition:=pg_get_functiondef('app_private.worker_core(text,jsonb)'::regprocedure);
 if position('course_video' in definition)=0 or position('course_thumbnail' in definition)=0 then raise exception 'Course cleanup missing attachment recheck'; end if;
 if has_function_privilege('authenticated','public.app_admin(uuid,text,jsonb)','execute') or has_table_privilege('authenticated','app_private.inventory_purchases','insert') then raise exception 'Private purchase/admin boundary exposed'; end if;
end $$;
rollback;
