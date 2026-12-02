-- Transactional fixtures only: no production identities, purchases or storage.
begin;
create function pg_temp.expect_denied(actor uuid,action text,payload jsonb,code text)
returns void language plpgsql as $$begin
 begin
  perform public.app_rpc(actor,action,payload);
 exception when sqlstate 'P0001' then
  if sqlerrm<>code then raise; end if;
  return;
 end;
 raise exception 'unexpected authorization success: %',action;
end $$;
do $$
declare
 a uuid:='20000000-0000-4000-8000-000000000001';
 b uuid:='20000000-0000-4000-8000-000000000002';
 outsider uuid:='20000000-0000-4000-8000-000000000003';
 cover uuid:=gen_random_uuid(); wrong_cover uuid:=gen_random_uuid(); protected_cover uuid:=gen_random_uuid();
 clip uuid:=gen_random_uuid(); v uuid; conv uuid; msg jsonb; r jsonb;
 publication uuid:=gen_random_uuid(); message_request uuid:=gen_random_uuid();
begin
 insert into auth.users(id,email_confirmed_at) values(a,now()),(b,now()),(outsider,now());
 perform public.app_identity(a::text,'Alice',true);
 perform public.app_identity(b::text,'Bob',true);
 perform public.app_identity(outsider::text,'Outside',true);
 perform public.app_rpc(a,'relations.follow',jsonb_build_object('user_id',b,'enabled',true));
 if jsonb_array_length(public.app_rpc(a,'relations.list','{"kind":"friends"}')->'items')<>0 then raise exception 'one-way follow became a friend'; end if;
 perform public.app_rpc(b,'relations.follow',jsonb_build_object('user_id',a,'enabled',true));
 if jsonb_array_length(public.app_rpc(a,'relations.list','{"kind":"friends"}')->'items')<>1 then raise exception 'mutual friend missing'; end if;
 perform pg_temp.expect_denied(outsider,'relations.list',jsonb_build_object('kind','friends','user_id',a),'forbidden');

 insert into app_private.media(id,owner_id,purpose,path,content_type,byte_count,status,created_at)
 values(cover,a,'profile_cover',a||'/'||cover,'image/jpeg',12,'ready',now()-interval '2 days'),
       (wrong_cover,b,'profile_cover',b||'/'||wrong_cover,'image/jpeg',12,'ready',now());
 r:=public.app_rpc(a,'profile.update',jsonb_build_object('cover_media_id',cover));
 if r->>'cover_media_id' is distinct from cover::text then raise exception 'cover not saved'; end if;
 perform pg_temp.expect_denied(b,'profile.update',jsonb_build_object('cover_media_id',cover),'invalid_media');
 perform pg_temp.expect_denied(a,'profile.update',jsonb_build_object('cover_media_id',wrong_cover),'invalid_media');
 perform public.app_rpc(b,'media.access',jsonb_build_object('id',cover));
 -- The row predicate also protects a newly attached cover when a cleanup
 -- statement's older snapshot has not yet observed the user's new reference.
 insert into app_private.media(id,owner_id,purpose,path,content_type,byte_count,status,attached,created_at)
 values(protected_cover,a,'profile_cover',a||'/'||protected_cover,'image/jpeg',12,'ready',true,now()-interval '2 days');
 perform public.app_worker('cleanup.claim');
 if (select status from app_private.media where id=cover)<>'ready' then raise exception 'cleanup claimed attached profile cover'; end if;
 if (select status from app_private.media where id=protected_cover)<>'ready' then raise exception 'cleanup ignored attached cover row predicate'; end if;
 update app_private.media set attached=false where id=protected_cover;
 perform public.app_worker('cleanup.claim');
 if (select status from app_private.media where id=protected_cover)<>'rejected' then raise exception 'detached orphan cover was not reclaimed'; end if;

 insert into app_private.media(id,owner_id,purpose,path,content_type,byte_count,status,duration_seconds,width,height)
 values(clip,a,'video',a||'/'||clip,'video/mp4',12,'ready',10,1080,1920);
 r:=public.app_rpc(a,'posts.publish',jsonb_build_object('kind','video','request_id',publication,'media_ids',jsonb_build_array(clip),'body','Flow','allow_sharing',false));
 v:=(r->>'id')::uuid;
 if (r->>'allow_sharing')::boolean is distinct from false then raise exception 'initial sharing preference lost'; end if;
 update app_private.posts set status='published' where id=v;
 perform public.app_rpc(b,'posts.get',jsonb_build_object('id',v));
 perform pg_temp.expect_denied(null,'posts.publicShare',jsonb_build_object('id',v),'sharing_disabled');
 perform pg_temp.expect_denied(b,'posts.shareLink',jsonb_build_object('id',v),'sharing_disabled');
 perform pg_temp.expect_denied(b,'posts.sharing.update',jsonb_build_object('id',v,'enabled',true),'forbidden');
 perform pg_temp.expect_denied(null,'posts.sharing.update',jsonb_build_object('id',v,'enabled',true),'unauthorized');
 perform public.app_rpc(a,'posts.sharing.update',jsonb_build_object('id',v,'enabled',true));
 perform public.app_rpc(null,'posts.publicShare',jsonb_build_object('id',v));
 r:=public.app_rpc(a,'posts.publish',jsonb_build_object('kind','video','request_id',publication,'media_ids',jsonb_build_array(clip),'body','Flow','allow_sharing',false));
 if (r->>'allow_sharing')::boolean is distinct from true then raise exception 'publication replay overwrote changed sharing setting'; end if;
 perform pg_temp.expect_denied(a,'posts.publish',jsonb_build_object('kind','video','request_id',publication,'media_ids',jsonb_build_array(clip),'body','Flow','allow_sharing',true),'idempotency_conflict');

 conv:=(public.app_rpc(a,'conversations.open',jsonb_build_object('peer_id',b))->>'id')::uuid;
 perform public.app_rpc(b,'conversations.respond',jsonb_build_object('id',conv,'accept',true));
 msg:=public.app_rpc(a,'messages.send',jsonb_build_object('conversation_id',conv,'client_id',message_request,'kind','video_share','post_id',v));
 if (msg->>'share_available')::boolean is distinct from true then raise exception 'share card not available'; end if;
 perform public.app_rpc(a,'posts.sharing.update',jsonb_build_object('id',v,'enabled',false));
 perform pg_temp.expect_denied(b,'posts.sharedGet',jsonb_build_object('id',v),'sharing_disabled');
 perform pg_temp.expect_denied(null,'share.public',jsonb_build_object('id',v),'sharing_disabled');
 perform pg_temp.expect_denied(b,'posts.share',jsonb_build_object('id',v,'request_id',gen_random_uuid(),'channel','copy'),'sharing_disabled');
 perform pg_temp.expect_denied(a,'messages.send',jsonb_build_object('conversation_id',conv,'client_id',gen_random_uuid(),'kind','video_share','post_id',v),'sharing_disabled');
 r:=public.app_rpc(b,'messages.get',jsonb_build_object('id',msg->>'id','conversation_id',conv));
 if (r->>'share_available')::boolean is distinct from false then raise exception 'old share card stayed available'; end if;
 r:=public.app_rpc(a,'messages.send',jsonb_build_object('conversation_id',conv,'client_id',message_request,'kind','video_share','post_id',v));
 if r->>'id'<>msg->>'id' or (r->>'share_available')::boolean is distinct from false then raise exception 'replayed share delivery was not idempotent'; end if;
 perform public.app_rpc(a,'posts.get',jsonb_build_object('id',v));
 perform public.app_rpc(a,'posts.sharing.update',jsonb_build_object('id',v,'enabled',true));
 perform public.app_rpc(a,'settings.update','{"private_profile":true}');
 perform pg_temp.expect_denied(null,'posts.publicShare',jsonb_build_object('id',v),'not_found');

 perform public.app_rpc(a,'relations.block',jsonb_build_object('user_id',b,'enabled',true));
 if jsonb_array_length(public.app_rpc(a,'relations.list','{"kind":"friends"}')->'items')<>0 then raise exception 'blocked friend stayed in friends'; end if;
 if jsonb_array_length(public.app_rpc(a,'relations.list','{"kind":"blocked"}')->'items')<>1 then raise exception 'blacklist missing blocked friend'; end if;
 perform pg_temp.expect_denied(b,'media.access',jsonb_build_object('id',cover),'forbidden');
 perform public.app_rpc(a,'relations.block',jsonb_build_object('user_id',b,'enabled',false));
 if jsonb_array_length(public.app_rpc(a,'relations.list','{"kind":"friends"}')->'items')<>0 then raise exception 'unblock silently re-followed'; end if;
 if has_function_privilege('authenticated','public.app_rpc(uuid,text,jsonb)','execute') then raise exception 'privileged sharing RPC exposed'; end if;
end $$;
rollback;
