-- Focused real-RPC tests for community review and exact comment/course reports.
-- Every fixture, moderation action and wallet entry is rolled back.
begin;
create function pg_temp.ugc_check(ok boolean, label text) returns void language plpgsql as $$
begin if ok is distinct from true then raise exception 'UGC invariant: %',label; end if; end $$;
create function pg_temp.ugc_denied(actor uuid, action text, payload jsonb, expected text, staff boolean default false) returns void language plpgsql as $$
begin
 begin
  if staff then perform public.app_admin(actor,action,payload); else perform public.app_rpc(actor,action,payload); end if;
 exception when sqlstate 'P0001' then
  if sqlerrm<>expected then raise exception 'Expected % for %, received %',expected,action,sqlerrm; end if;
  return;
 end;
 raise exception 'Expected % to reject with %',action,expected;
end $$;
do $$
declare
 a uuid:='00000000-0000-4000-8000-000000000901'; b uuid:='00000000-0000-4000-8000-000000000902';
 outsider uuid:='00000000-0000-4000-8000-000000000903'; moderator uuid:='00000000-0000-4000-8000-000000000904';
 administrator uuid:='00000000-0000-4000-8000-000000000905'; support uuid:='00000000-0000-4000-8000-000000000906';
 private_author uuid:='00000000-0000-4000-8000-000000000907';
 parent uuid:=gen_random_uuid(); private_parent uuid:=gen_random_uuid(); hidden_parent uuid:=gen_random_uuid();
 legacy_request uuid:=gen_random_uuid(); text_request uuid:=gen_random_uuid(); comment_request uuid:=gen_random_uuid(); video_request uuid:=gen_random_uuid();
 text_post uuid; image_post uuid; video_post uuid; unpaid_video uuid; comment_id uuid; published_comment uuid; private_comment uuid;
 photo uuid:=gen_random_uuid(); video uuid:=gen_random_uuid(); course_video uuid:=gen_random_uuid();
 course_id uuid:=gen_random_uuid(); draft_course uuid:=gen_random_uuid(); hidden_course uuid:=gen_random_uuid();
 report_id uuid; course_report uuid; r jsonb; again jsonb; first_page jsonb; second_page jsonb; n integer;
begin
 insert into app_private.users(id,platform_subject,display_name) values(a,a::text,'Author'),(b,b::text,'Parent author'),
  (outsider,outsider::text,'Other member'),(moderator,moderator::text,'Moderator'),(administrator,administrator::text,'Administrator'),
  (support,support::text,'Support'),(private_author,private_author::text,'Private member');
 update app_private.users set staff_role='moderator' where id=moderator;
 update app_private.users set is_admin=true where id=administrator;
 update app_private.users set staff_role='support' where id=support;
 update app_private.users set private_profile=true where id=private_author;
 insert into app_private.wallets(user_id,balance) values(a,100);
 insert into app_private.posts(id,author_id,kind,body,status,request_id) values
  (parent,b,'post','Existing public post','published',legacy_request),
  (private_parent,private_author,'post','Private parent','published',gen_random_uuid()),
  (hidden_parent,b,'post','Hidden parent','hidden',gen_random_uuid());
 perform set_config('role','service_role',true);

 -- New text/photo posts enter review, old published requests stay published.
 r:=public.app_rpc(a,'posts.publish',jsonb_build_object('kind','post','body','A new text update','request_id',text_request));
 text_post:=(r->>'id')::uuid;
 perform pg_temp.ugc_check(r->>'status'='pending_review','new text post bypassed review');
 again:=public.app_rpc(a,'posts.publish',jsonb_build_object('kind','post','body','A new text update','request_id',text_request));
 perform pg_temp.ugc_check(r=again,'text publication retry changed the submission');
 r:=public.app_rpc(b,'posts.publish',jsonb_build_object('kind','post','body','Existing public post','request_id',legacy_request));
 perform pg_temp.ugc_check(r->>'status'='published','legacy publication was sent back to review');
 insert into app_private.media(id,owner_id,purpose,path,content_type,byte_count,status) values
  (photo,a,'post','ugc/photo.jpg','image/jpeg',100,'ready'),(video,a,'video','ugc/clip.mp4','video/mp4',100,'ready'),
  (course_video,administrator,'course_video','ugc/class.mp4','video/mp4',100,'ready');
 r:=public.app_rpc(a,'posts.publish',jsonb_build_object('kind','post','body','An image update','media_ids',jsonb_build_array(photo),'request_id',gen_random_uuid()));
 image_post:=(r->>'id')::uuid;
 perform pg_temp.ugc_check(r->>'status'='pending_review','new photo post bypassed review');
 perform pg_temp.ugc_check(not app_private.visible_post(text_post,outsider) and not app_private.visible_post(image_post,null),'pending post is public');
 perform pg_temp.ugc_denied(a,'admin.post.approve',jsonb_build_object('id',text_post),'forbidden',true);
 perform pg_temp.ugc_denied(support,'admin.post.approve',jsonb_build_object('id',text_post),'forbidden',true);
 perform public.app_admin(moderator,'admin.post.approve',jsonb_build_object('id',text_post));
 perform public.app_admin(administrator,'admin.post.approve',jsonb_build_object('id',image_post));
 perform pg_temp.ugc_check(app_private.visible_post(text_post,null) and app_private.visible_post(image_post,null),'text/photo approval failed');
 perform pg_temp.ugc_check((select balance=100 from app_private.wallets where user_id=a) and not exists(select 1 from app_private.wallet_ledger where user_id=a),'free posts changed wallet');

 -- Video review still requires the one 50-diamond payment and refunds once.
 r:=public.app_rpc(a,'posts.publish',jsonb_build_object('kind','video','body','Video update','media_ids',jsonb_build_array(video),'request_id',video_request));
 video_post:=(r->>'id')::uuid;
 again:=public.app_rpc(a,'posts.publish',jsonb_build_object('kind','video','body','Video update','media_ids',jsonb_build_array(video),'request_id',video_request));
 perform pg_temp.ugc_check(r=again and r->>'status'='pending_review','video submission is not stable/pending');
 perform pg_temp.ugc_check((select balance=50 from app_private.wallets where user_id=a) and (select count(*)=1 from app_private.wallet_ledger where user_id=a and kind='publish_video'),'video fee changed or duplicated');
 perform public.app_admin(moderator,'admin.post.approve',jsonb_build_object('id',video_post));
 unpaid_video:=gen_random_uuid();
 insert into app_private.posts(id,author_id,kind,status,request_id) values(unpaid_video,a,'video','pending_review',gen_random_uuid());
 perform pg_temp.ugc_denied(moderator,'admin.post.approve',jsonb_build_object('id',unpaid_video),'payment_not_confirmed',true);
 perform public.app_admin(moderator,'admin.post.reject',jsonb_build_object('id',video_post));
 perform public.app_admin(moderator,'admin.post.reject',jsonb_build_object('id',video_post));
 perform pg_temp.ugc_check((select balance=100 from app_private.wallets where user_id=a) and (select count(*)=1 from app_private.wallet_ledger where user_id=a and kind='publication_refund'),'video refund duplicated or missing');

 -- Accepted comments are private pending review, with stable IDs and intent.
 r:=public.app_rpc(a,'comments.create',jsonb_build_object('post_id',parent,'body','Could you explain the breathing cue?','request_id',comment_request));
 comment_id:=(r->>'id')::uuid;
 perform pg_temp.ugc_check(comment_id is not null and r->>'status'='pending_review','comment acceptance has no review status');
 again:=public.app_rpc(a,'comments.create',jsonb_build_object('post_id',parent,'body','Could you explain the breathing cue?','request_id',comment_request));
 perform pg_temp.ugc_check(r=again and (select count(*)=1 from app_private.comments where author_id=a and request_id=comment_request),'comment retry duplicated or changed');
 perform pg_temp.ugc_denied(a,'comments.create',jsonb_build_object('post_id',parent,'body','Different body','request_id',comment_request),'idempotency_conflict');
 perform pg_temp.ugc_denied(null,'comments.create',jsonb_build_object('post_id',parent,'body','Anon','request_id',gen_random_uuid()),'unauthorized');
 perform pg_temp.ugc_denied(a,'comments.create',jsonb_build_object('post_id',private_parent,'body','Private','request_id',gen_random_uuid()),'not_found');
 perform pg_temp.ugc_check(jsonb_array_length(public.app_rpc(a,'comments.list',jsonb_build_object('post_id',parent))->'items')=1,'author cannot see pending comment');
 perform pg_temp.ugc_check(jsonb_array_length(public.app_rpc(outsider,'comments.list',jsonb_build_object('post_id',parent))->'items')=0 and jsonb_array_length(public.app_rpc(null,'comments.list',jsonb_build_object('post_id',parent))->'items')=0,'pending comment leaked');
 perform pg_temp.ugc_check(public.app_rpc(outsider,'posts.get',jsonb_build_object('id',parent))->>'comment_count'='0','pending count leaked');
 perform pg_temp.ugc_denied(support,'admin.comments','{}','forbidden',true);
 r:=public.app_admin(moderator,'admin.comments','{}');
 perform pg_temp.ugc_check(jsonb_array_length(r->'items')=1 and r->'items'->0->>'id'=comment_id::text and r->'items'->0->'post'->>'id'=parent::text,'pending comment queue missing parent');
 perform pg_temp.ugc_denied(support,'admin.comment.approve',jsonb_build_object('id',comment_id),'forbidden',true);
 perform pg_temp.ugc_denied(outsider,'admin.comment.hide',jsonb_build_object('id',comment_id),'forbidden',true);
 update app_private.users set state='banned' where id=moderator;
 perform pg_temp.ugc_denied(moderator,'admin.comments','{}','forbidden',true);
 update app_private.users set state='active' where id=moderator;
 perform public.app_admin(moderator,'admin.comment.approve',jsonb_build_object('id',comment_id));
 perform pg_temp.ugc_check(jsonb_array_length(public.app_rpc(null,'comments.list',jsonb_build_object('post_id',parent))->'items')=1,'approved comment is absent');
 update app_private.users set state='banned' where id=a;
 perform pg_temp.ugc_check(jsonb_array_length(public.app_rpc(null,'comments.list',jsonb_build_object('post_id',parent))->'items')=0 and public.app_rpc(null,'posts.get',jsonb_build_object('id',parent))->>'comment_count'='0','banned author comment/count leaked');
 update app_private.users set state='active' where id=a;
 insert into app_private.blocks(owner_id,target_id) values(outsider,a);
 perform pg_temp.ugc_check(jsonb_array_length(public.app_rpc(outsider,'comments.list',jsonb_build_object('post_id',parent))->'items')=0,'blocked comment author leaked');
 perform pg_temp.ugc_denied(outsider,'reports.create',jsonb_build_object('target_type','comment','target_id',comment_id,'reason','abuse'),'not_found');
 delete from app_private.blocks where owner_id=outsider;

 -- Report the actual comment, with strict target and parent visibility.
 report_id:=(public.app_rpc(outsider,'reports.create',jsonb_build_object('target_type','comment','target_id',comment_id,'reason','abuse','details','Untrusted Comment ID: someone else'))->>'id')::uuid;
 perform pg_temp.ugc_check((select target_type='comment' and target_id=comment_id::text from app_private.reports where id=report_id),'report did not retain exact comment target');
 r:=public.app_admin(moderator,'admin.report.get',jsonb_build_object('id',report_id));
 perform pg_temp.ugc_check(r->'target'->>'body'='Could you explain the breathing cue?' and r->'target'->'author'->>'id'=a::text and r->'target'->'post'->>'id'=parent::text,'comment report omitted actual text/author/parent');
 perform pg_temp.ugc_denied(support,'admin.report.get',jsonb_build_object('id',report_id),'forbidden',true);
 insert into app_private.comments(id,post_id,author_id,body,request_id,status) values(gen_random_uuid(),private_parent,private_author,'Private response',gen_random_uuid(),'published') returning id into private_comment;
 perform pg_temp.ugc_denied(outsider,'reports.create',jsonb_build_object('target_type','comment','target_id',private_comment,'reason','abuse'),'not_found');
 update app_private.posts set status='hidden' where id=parent;
 perform pg_temp.ugc_denied(outsider,'reports.create',jsonb_build_object('target_type','comment','target_id',comment_id,'reason','abuse'),'not_found');
 update app_private.posts set status='published' where id=parent;
 perform public.app_admin(moderator,'admin.comment.hide',jsonb_build_object('id',comment_id));
 perform pg_temp.ugc_check((select status='published' from app_private.posts where id=parent) and jsonb_array_length(public.app_rpc(a,'comments.list',jsonb_build_object('post_id',parent))->'items')=0,'individual hide changed parent or leaked hidden comment');
 perform pg_temp.ugc_denied(outsider,'reports.create',jsonb_build_object('target_type','comment','target_id',comment_id,'reason','abuse'),'not_found');
 perform pg_temp.ugc_denied(outsider,'comments.delete',jsonb_build_object('id',comment_id),'forbidden');
 perform public.app_rpc(a,'comments.delete',jsonb_build_object('id',comment_id));
 again:=public.app_rpc(a,'comments.delete',jsonb_build_object('id',comment_id));
 perform pg_temp.ugc_check(again->>'deleted'='true' and (select status='deleted' from app_private.comments where id=comment_id),'author deletion is not idempotent');
 r:=public.app_rpc(a,'comments.create',jsonb_build_object('post_id',parent,'body','Could you explain the breathing cue?','request_id',comment_request));
 perform pg_temp.ugc_check(r->>'status'='deleted','retry resurrected a deleted comment');
 perform pg_temp.ugc_denied(moderator,'admin.comment.approve',jsonb_build_object('id',comment_id),'not_found',true);
 perform pg_temp.ugc_denied(moderator,'admin.comment.hide',jsonb_build_object('id',comment_id),'not_found',true);

 -- Pending rows cannot be reported or re-published by retrying a deletion.
 r:=public.app_rpc(a,'comments.create',jsonb_build_object('post_id',parent,'body','Pending question','request_id',gen_random_uuid()));
 published_comment:=(r->>'id')::uuid;
 perform pg_temp.ugc_denied(outsider,'reports.create',jsonb_build_object('target_type','comment','target_id',published_comment,'reason','spam'),'not_found');
 update app_private.users set state='banned' where id=a;
 perform pg_temp.ugc_denied(moderator,'admin.comment.approve',jsonb_build_object('id',published_comment),'not_found',true);
 perform pg_temp.ugc_denied(a,'comments.delete',jsonb_build_object('id',published_comment),'account_unavailable');
 update app_private.users set state='active' where id=a;

 -- A locked, published course can be reported without revealing its paid video.
 insert into app_private.courses(id,title,description,media_id,duration_seconds,status,price_diamonds) values
  (course_id,'Reported class','The exact class description',course_video,60,'published',30),
  (draft_course,'Draft class','Private draft',course_video,60,'draft',0),
  (hidden_course,'Hidden class','Offline',course_video,60,'hidden',0);
 r:=public.app_rpc(outsider,'courses.get',jsonb_build_object('id',course_id));
 perform pg_temp.ugc_check(r->>'media_id' is null and r->>'is_unlocked'='false','locked course revealed its video');
 course_report:=(public.app_rpc(outsider,'reports.create',jsonb_build_object('target_type','course','target_id',course_id,'reason','other'))->>'id')::uuid;
 perform pg_temp.ugc_denied(null,'reports.create',jsonb_build_object('target_type','course','target_id',course_id,'reason','other'),'unauthorized');
 perform pg_temp.ugc_denied(outsider,'reports.create',jsonb_build_object('target_type','course','target_id',draft_course,'reason','other'),'not_found');
 perform pg_temp.ugc_denied(outsider,'reports.create',jsonb_build_object('target_type','course','target_id',hidden_course,'reason','other'),'not_found');
 update app_private.users set state='banned' where id=outsider;
 perform pg_temp.ugc_denied(outsider,'reports.create',jsonb_build_object('target_type','course','target_id',course_id,'reason','other'),'account_unavailable');
 update app_private.users set state='active' where id=outsider;
 r:=public.app_admin(moderator,'admin.report.get',jsonb_build_object('id',course_report));
 perform pg_temp.ugc_check(r->'target'->>'title'='Reported class' and r->'target'->>'description'='The exact class description' and jsonb_array_length(r->'_report_attachments')=1,'course report missing exact metadata/video');
 perform pg_temp.ugc_denied(outsider,'admin.report.get',jsonb_build_object('id',course_report),'forbidden',true);
 perform pg_temp.ugc_denied(support,'admin.report.get',jsonb_build_object('id',course_report),'forbidden',true);
 perform pg_temp.ugc_denied(support,'admin.course.hide',jsonb_build_object('id',course_id),'forbidden',true);
 perform pg_temp.ugc_denied(outsider,'admin.course.hide',jsonb_build_object('id',course_id),'forbidden',true);
 perform pg_temp.ugc_denied(outsider,'media.access',jsonb_build_object('id',course_video),'course_locked');
 perform public.app_admin(moderator,'admin.course.hide',jsonb_build_object('id',course_id));
 perform pg_temp.ugc_denied(outsider,'courses.get',jsonb_build_object('id',course_id),'not_found');
 perform pg_temp.ugc_denied(outsider,'media.access',jsonb_build_object('id',course_video),'not_found');

 -- Same report hourly limit, and queue pagination does not expose pending rows.
 select count(*) into n from app_private.reports where reporter_id=outsider;
 insert into app_private.reports(reporter_id,target_type,target_id,reason) select outsider,'user',a::text,'spam' from generate_series(1,20-n);
 perform pg_temp.ugc_denied(outsider,'reports.create',jsonb_build_object('target_type','course','target_id',draft_course,'reason','spam'),'not_found');
 perform pg_temp.ugc_denied(outsider,'reports.create',jsonb_build_object('target_type','comment','target_id',published_comment,'reason','spam'),'not_found');
 update app_private.courses set status='published' where id=course_id;
 perform pg_temp.ugc_denied(outsider,'reports.create',jsonb_build_object('target_type','course','target_id',course_id,'reason','spam'),'rate_limited');
 perform public.app_admin(moderator,'admin.comment.approve',jsonb_build_object('id',published_comment));
 perform pg_temp.ugc_denied(outsider,'reports.create',jsonb_build_object('target_type','comment','target_id',published_comment,'reason','spam'),'rate_limited');
 insert into app_private.comments(post_id,author_id,body,request_id,status) select parent,a,'Queued '||g,gen_random_uuid(),'pending_review' from generate_series(1,27) g;
 first_page:=public.app_admin(moderator,'admin.comments','{}');
 second_page:=public.app_admin(moderator,'admin.comments',jsonb_build_object('cursor',first_page->'next_cursor'));
 perform pg_temp.ugc_check(jsonb_array_length(first_page->'items')=25 and jsonb_array_length(second_page->'items')=2,'pending comment queue pagination skipped rows');
 perform pg_temp.ugc_check(jsonb_array_length(public.app_rpc(outsider,'comments.list',jsonb_build_object('post_id',parent))->'items')=1,'pending rows leaked into member pagination');
 -- A flooded review queue is capped per author; accepted retries still work.
 comment_request:=gen_random_uuid();
 r:=public.app_rpc(b,'comments.create',jsonb_build_object('post_id',parent,'body','Rate limit retry','request_id',comment_request));
 insert into app_private.comments(post_id,author_id,body,request_id) select parent,b,'Rate limit fixture '||g,gen_random_uuid() from generate_series(1,9) g;
 again:=public.app_rpc(b,'comments.create',jsonb_build_object('post_id',parent,'body','Rate limit retry','request_id',comment_request));
 perform pg_temp.ugc_check(r=again,'rate limit rejected an accepted retry');
 perform pg_temp.ugc_denied(b,'comments.create',jsonb_build_object('post_id',parent,'body','Eleventh comment','request_id',gen_random_uuid()),'rate_limited');
 perform pg_temp.ugc_check(exists(select 1 from app_private.admin_audit where actor_id=moderator and action='admin.comment.hide' and target=comment_id::text)
  and exists(select 1 from app_private.admin_audit where actor_id=moderator and action='admin.course.hide' and target=course_id::text),'moderation audit entries missing');
 perform pg_temp.ugc_check(not has_function_privilege('anon','public.app_rpc(uuid,text,jsonb)','execute') and not has_function_privilege('authenticated','public.app_admin(uuid,text,jsonb)','execute'),'public callers gained RPC execution');
 perform pg_temp.ugc_check(not has_table_privilege('authenticated','app_private.comments','select') and (select relrowsecurity from pg_class where oid='app_private.comments'::regclass),'private comment RLS/grants regressed');
 perform set_config('role','none',true);
end $$;
rollback;
