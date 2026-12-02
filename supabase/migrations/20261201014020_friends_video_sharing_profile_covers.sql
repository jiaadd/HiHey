-- Keep the existing chat, moderation and transactional wallet boundary.
alter table app_private.users add column cover_media_id uuid references app_private.media;
alter table app_private.posts add column allow_sharing boolean not null default true;
alter table app_private.media drop constraint media_purpose_check;
alter table app_private.media add constraint media_purpose_check check(purpose in('avatar','profile_cover','post','video','chat_image','chat_video','chat_audio','course_video','course_thumbnail'));

create or replace function app_private.profile_json(u uuid,a uuid) returns jsonb language sql stable set search_path='' as $$
 select jsonb_build_object('id',id,'display_name',display_name,'bio',bio,'avatar_media_id',avatar_media_id,'cover_media_id',cover_media_id,'following_count',(select count(*) from app_private.follows where owner_id=u),'follower_count',(select count(*) from app_private.follows where target_id=u),'post_count',(select count(*) from app_private.posts where author_id=u and status='published'),'following',exists(select 1 from app_private.follows where owner_id=a and target_id=u),'blocked',exists(select 1 from app_private.blocks where owner_id=a and target_id=u),'private_profile',private_profile) from app_private.users where id=u;
$$;
create or replace function app_private.post_json(p uuid,a uuid) returns jsonb language sql stable set search_path='' as $$
 select jsonb_build_object('id',id,'kind',kind,'body',body,'media_id',media_id,'thumbnail_media_id',thumbnail_media_id,'status',status,'created_at',created_at,'allow_sharing',allow_sharing,'author',app_private.profile_json(author_id,a),'liked',exists(select 1 from app_private.post_likes where post_id=p and user_id=a),'saved',exists(select 1 from app_private.post_saves where post_id=p and user_id=a),'like_count',(select count(*) from app_private.post_likes where post_id=p),'comment_count',(select count(*) from app_private.comments where post_id=p and status='published'),'share_count',(select count(*) from app_private.shares where post_id=p)) from app_private.posts where id=p;
$$;
create or replace function app_private.message_json(m bigint,a uuid) returns jsonb language sql stable set search_path='' as $$
 select jsonb_build_object('id',m0.id,'client_id',client_id,'sender_id',sender_id,'kind',kind,'body',body,'media_id',media_id,'post_id',post_id,'created_at',created_at,'share_available',case when kind='video_share' then exists(select 1 from app_private.posts p where p.id=m0.post_id and p.allow_sharing and app_private.visible_post(p.id,a)) else null end,'read',exists(select 1 from app_private.conversation_members where conversation_id=m0.conversation_id and user_id<>sender_id and read_id>=m0.id)) from app_private.messages m0 where m0.id=m;
$$;

-- Extend only the known media-purpose whitelist and cleanup references, with
-- exact source assertions so a changed baseline cannot silently skip a guard.
do $$
declare definition text; before_text text;
begin
 definition:=pg_get_functiondef('app_private.social_core(uuid,text,jsonb)'::regprocedure);
 before_text:='kind not in(''avatar'',''post'',''video'',''chat_image'',''chat_video'',''chat_audio'',''course_video'',''course_thumbnail'')';
 if position(before_text in definition)=0 then raise exception 'media whitelist baseline changed'; end if;
 execute replace(definition,before_text,'kind not in(''avatar'',''profile_cover'',''post'',''video'',''chat_image'',''chat_video'',''chat_audio'',''course_video'',''course_thumbnail'')');
 definition:=pg_get_functiondef('app_private.worker_core(text,jsonb)'::regprocedure);
 before_text:='where avatar_media_id=m.id and state<>''deleted''';
 if position(before_text in definition)=0 then raise exception 'media cleanup baseline changed'; end if;
 definition:=replace(definition,before_text,'where m.id in(avatar_media_id,cover_media_id) and state<>''deleted''');
 before_text:='where m.status in(''pending'',''ready'',''rejected'')';
 if position(before_text in definition)=0 then raise exception 'media cleanup row predicate baseline changed'; end if;
 -- A concurrent attachment may commit after the cleanup statement snapshot.
 -- Recheck the locked media row itself, not just the user-reference subquery.
 definition:=replace(definition,before_text,before_text||' and (m.purpose<>''profile_cover'' or not m.attached)');
 before_text:='avatar_media_id=null,is_admin=false';
 if position(before_text in definition)=0 then raise exception 'account deletion baseline changed'; end if;
 execute replace(definition,before_text,'avatar_media_id=null,cover_media_id=null,is_admin=false');
end $$;

alter function public.app_rpc(uuid,text,jsonb) set schema app_private;
alter function app_private.app_rpc(uuid,text,jsonb) rename to rpc_before_sharing;
create function public.app_rpc(p_actor uuid,p_action text,p_payload jsonb default '{}')
returns jsonb language plpgsql security invoker set search_path='' as $$
declare
 a uuid:=p_actor; p jsonb:=coalesce(p_payload,'{}'); result jsonb; target uuid;
 post app_private.posts; prior app_private.operations; media app_private.media;
 old_cover uuid; new_cover uuid; initial_sharing boolean; existing_post boolean;
begin
 if a is not null then
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended('actor:'||a::text,0));
 end if;
 if p_action in('posts.sharing.update','posts.sharedGet','profile.update') or (p_action='relations.list' and p->>'kind'='friends') then
  if not app_private.active(a) then perform app_private.fail('unauthorized'); end if;
  perform 1 from app_private.users where id=a for share;
 end if;
 if p_action='relations.list' and p->>'kind'='friends' then
  if p ? 'user_id' and (p->>'user_id')::uuid is distinct from a then perform app_private.fail('forbidden'); end if;
  select jsonb_build_object('items',coalesce(jsonb_agg(app_private.profile_json(u.id,a) order by u.display_name,u.id),'[]')) into result
  from app_private.users u where u.state='active' and not app_private.blocked(a,u.id)
   and exists(select 1 from app_private.follows where owner_id=a and target_id=u.id)
   and exists(select 1 from app_private.follows where owner_id=u.id and target_id=a);
  return result;
 end if;
 if p_action='posts.sharing.update' then
  if jsonb_typeof(p->'enabled') is distinct from 'boolean' then perform app_private.fail('invalid_request'); end if;
  select * into post from app_private.posts where id=(p->>'id')::uuid for update;
  if not found or post.status='deleted' then perform app_private.fail('not_found'); end if;
  if post.author_id<>a then perform app_private.fail('forbidden'); end if;
  if post.kind<>'video' then perform app_private.fail('invalid_request'); end if;
  update app_private.posts set allow_sharing=(p->>'enabled')::boolean where id=post.id;
  return app_private.post_json(post.id,a);
 end if;
 if p_action in('posts.publicShare','posts.sharedGet','posts.shareLink','share.public','posts.share')
  or (p_action='messages.send' and p->>'kind'='video_share' and not exists(select 1 from app_private.messages where sender_id=a and client_id=(p->>'client_id')::uuid)) then
  target:=(case when p_action='messages.send' then p->>'post_id' else p->>'id' end)::uuid;
  -- Share creation and author revocation serialize on the same post row.
  select * into post from app_private.posts where id=target for share;
  if not found or not app_private.visible_post(target,a) then perform app_private.fail('not_found'); end if;
  if p_action in('posts.publicShare','posts.shareLink','share.public','posts.share') and not app_private.visible_post(target,null) then perform app_private.fail('not_found'); end if;
  if not post.allow_sharing then perform app_private.fail('sharing_disabled'); end if;
  if p_action in('posts.publicShare','posts.sharedGet') then return app_private.post_json(target,a); end if;
 end if;
 if p_action in('posts.publish','posts.publish.prepare') and p->>'kind'='video' then
  if p ? 'allow_sharing' and jsonb_typeof(p->'allow_sharing') is distinct from 'boolean' then perform app_private.fail('invalid_request'); end if;
  initial_sharing:=coalesce((p->>'allow_sharing')::boolean,true);
  select * into prior from app_private.operations where user_id=a and kind='publish_video' and request_id=(p->>'request_id')::uuid;
  if found and coalesce((prior.payload->>'allow_sharing')::boolean,true) is distinct from initial_sharing then perform app_private.fail('idempotency_conflict'); end if;
  existing_post:=exists(select 1 from app_private.posts where author_id=a and request_id=(p->>'request_id')::uuid);
  result:=app_private.rpc_before_sharing(a,p_action,p);
  if not existing_post then update app_private.posts set allow_sharing=initial_sharing where id=(result->>'id')::uuid; end if;
  return app_private.post_json((result->>'id')::uuid,a)||jsonb_build_object('operation_id',result->'operation_id');
 end if;
 if p_action='profile.update' and p ? 'cover_media_id' then
  if jsonb_typeof(p->'cover_media_id') not in('string','null') then perform app_private.fail('invalid_media'); end if;
  select cover_media_id into old_cover from app_private.users where id=a for update;
  new_cover:=(p->>'cover_media_id')::uuid;
  if new_cover is not null then
   select * into media from app_private.media where id=new_cover and owner_id=a and purpose='profile_cover' and status='ready' for update;
   if not found or (media.attached and new_cover is distinct from old_cover) then perform app_private.fail('invalid_media'); end if;
  end if;
  perform app_private.rpc_before_sharing(a,p_action,p-'cover_media_id');
  update app_private.users set cover_media_id=new_cover,updated_at=now() where id=a;
  update app_private.media set attached=false where id=old_cover and id is distinct from new_cover;
  update app_private.media set attached=true where id=new_cover;
  return app_private.profile_json(a,a);
 end if;
 if p_action='media.access' then
  select * into media from app_private.media where id=(p->>'id')::uuid and purpose='profile_cover' and status='ready';
  if found and exists(select 1 from app_private.users where id=media.owner_id and cover_media_id=media.id and state='active') then
   if app_private.blocked(a,media.owner_id) then perform app_private.fail('forbidden'); end if;
   return jsonb_build_object('path',media.path,'content_type',media.content_type,'expires_in',60);
  end if;
 end if;
 return app_private.rpc_before_sharing(a,p_action,p);
end $$;
revoke all on function app_private.rpc_before_sharing(uuid,text,jsonb),app_private.profile_json(uuid,uuid),app_private.post_json(uuid,uuid),app_private.message_json(bigint,uuid),public.app_rpc(uuid,text,jsonb) from public,anon,authenticated;
grant execute on function app_private.rpc_before_sharing(uuid,text,jsonb),app_private.profile_json(uuid,uuid),app_private.post_json(uuid,uuid),app_private.message_json(bigint,uuid),public.app_rpc(uuid,text,jsonb) to service_role;
