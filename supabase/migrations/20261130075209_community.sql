-- CLI unavailable in authoring environment: local file only; not applied remotely.
-- All user tables are private. The Edge BFF is the only service-role caller.
begin;
create schema if not exists app_private;
revoke all on schema app_private from public, anon, authenticated;
grant usage on schema app_private to service_role;
alter default privileges in schema app_private revoke all on tables from public, anon, authenticated;
alter default privileges in schema app_private revoke execute on functions from public, anon, authenticated;

create table app_private.users (
 id uuid primary key default gen_random_uuid(), platform_subject text not null unique,
 display_name text not null default 'Yoga member' check (length(display_name) between 1 and 80), bio text not null default '' check(length(bio)<=500),
 avatar_media_id uuid, state text not null default 'active' check(state in ('active','banned','deletion_pending','deleted')),
 is_admin boolean not null default false, staff_role text not null default 'member' check(staff_role in('member','moderator','support')), notifications_enabled boolean not null default true, private_profile boolean not null default false,
 created_at timestamptz not null default now(), updated_at timestamptz not null default now()
);
create table app_private.blocks (owner_id uuid not null references app_private.users, target_id uuid not null references app_private.users, created_at timestamptz not null default now(), primary key(owner_id,target_id), check(owner_id<>target_id));
create index blocks_target on app_private.blocks(target_id,owner_id);
create table app_private.follows (owner_id uuid not null references app_private.users, target_id uuid not null references app_private.users, created_at timestamptz not null default now(), primary key(owner_id,target_id), check(owner_id<>target_id));
create index follows_target on app_private.follows(target_id,owner_id);
create table app_private.conversations (
 id uuid primary key default gen_random_uuid(), member_low uuid not null references app_private.users, member_high uuid not null references app_private.users,
 initiator_id uuid not null references app_private.users, state text not null default 'pending' check(state in ('pending','accepted','rejected')),
 intro_sent boolean not null default false, created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
 unique(member_low,member_high), check(member_low<member_high), check(initiator_id in (member_low,member_high))
);
create table app_private.conversation_members (
 conversation_id uuid not null references app_private.conversations on delete cascade, user_id uuid not null references app_private.users,
 read_id bigint not null default 0, deleted_through bigint not null default 0, hidden boolean not null default false,
 primary key(conversation_id,user_id)
);
create index conversation_member_user on app_private.conversation_members(user_id,conversation_id);
create table app_private.media (
 id uuid primary key default gen_random_uuid(), owner_id uuid not null references app_private.users,
 purpose text not null check(purpose in ('avatar','post','video','chat_image','chat_video','chat_audio','course_video','course_thumbnail')),
 conversation_id uuid references app_private.conversations, path text not null unique, content_type text not null,
 byte_count bigint not null check(byte_count between 1 and 104857600), status text not null default 'pending' check(status in ('pending','ready','rejected','deleted')),
 attached boolean not null default false, duration_seconds numeric, width integer, height integer, created_at timestamptz not null default now(), completed_at timestamptz
);
create index media_owner_created on app_private.media(owner_id,created_at);
alter table app_private.users add constraint user_avatar foreign key(avatar_media_id) references app_private.media;
create table app_private.posts (
 id uuid primary key default gen_random_uuid(), seq bigint generated always as identity unique,
 author_id uuid not null references app_private.users, kind text not null check(kind in ('post','video')),
 body text not null default '' check(length(body)<=5000), media_id uuid references app_private.media, thumbnail_media_id uuid references app_private.media,
 status text not null default 'published' check(status in ('draft','pending_review','published','hidden','deleted')),
 request_id uuid not null, created_at timestamptz not null default now(), unique(author_id,request_id)
);
create index posts_feed on app_private.posts(status,seq desc);
create index posts_author on app_private.posts(author_id,seq desc);
create table app_private.post_likes (post_id uuid not null references app_private.posts on delete cascade, user_id uuid not null references app_private.users, primary key(post_id,user_id));
create table app_private.post_saves (post_id uuid not null references app_private.posts on delete cascade, user_id uuid not null references app_private.users, primary key(post_id,user_id));
create index saves_user on app_private.post_saves(user_id,post_id);
create table app_private.comments (id uuid primary key default gen_random_uuid(), seq bigint generated always as identity unique, post_id uuid not null references app_private.posts on delete cascade, author_id uuid not null references app_private.users, body text not null check(length(trim(body)) between 1 and 2000), request_id uuid not null, status text not null default 'published' check(status in('published','hidden','deleted')), created_at timestamptz not null default now(), unique(author_id,request_id));
create index comments_post on app_private.comments(post_id,seq desc);
create table app_private.shares (post_id uuid not null references app_private.posts, user_id uuid not null references app_private.users, request_id uuid not null, channel text not null check(channel in('copy','system','chat')), created_at timestamptz not null default now(), primary key(user_id,request_id));
create table app_private.courses (id uuid primary key default gen_random_uuid(), title text not null check(length(title) between 1 and 160), description text not null default '', media_id uuid references app_private.media, thumbnail_media_id uuid references app_private.media, duration_seconds integer not null check(duration_seconds>0), status text not null default 'draft' check(status in('draft','published','hidden')), created_at timestamptz not null default now());
create table app_private.course_progress (course_id uuid not null references app_private.courses, user_id uuid not null references app_private.users, seconds integer not null default 0 check(seconds>=0), completed boolean not null default false, updated_at timestamptz not null default now(), primary key(course_id,user_id));
create table app_private.messages (
 id bigint generated always as identity primary key, conversation_id uuid not null references app_private.conversations, sender_id uuid not null references app_private.users,
 client_id uuid not null, kind text not null check(kind in('text','image','video','audio','video_share')),
 body text not null default '' check(length(body)<=4000), media_id uuid references app_private.media, post_id uuid references app_private.posts,
 created_at timestamptz not null default now(), unique(sender_id,client_id),
 check((kind='text' and length(trim(body))>0 and media_id is null and post_id is null) or (kind in('image','video','audio') and media_id is not null and post_id is null) or (kind='video_share' and post_id is not null and media_id is null))
);
create index messages_conversation_id on app_private.messages(conversation_id,id desc);
create table app_private.reports (id uuid primary key default gen_random_uuid(), reporter_id uuid not null references app_private.users, target_type text not null check(target_type in('user','post','message')), target_id text not null, reason text not null check(length(reason) between 1 and 100), details text not null default '' check(length(details)<=2000), status text not null default 'open' check(status in('open','reviewed','dismissed')), created_at timestamptz not null default now());
create index reports_queue on app_private.reports(status,created_at);
create table app_private.devices (user_id uuid not null references app_private.users, token text not null check(token ~ '^[0-9a-fA-F]{64}$'), environment text not null check(environment in('sandbox','production')), updated_at timestamptz not null default now(), primary key(token,environment));
create table app_private.push_outbox (id bigint generated always as identity primary key, recipient_id uuid not null references app_private.users, conversation_id uuid not null references app_private.conversations, message_id bigint not null references app_private.messages, state text not null default 'pending' check(state in('pending','processing','sent','retry','cancelled','failed')), attempts integer not null default 0, available_at timestamptz not null default now(), last_error text, created_at timestamptz not null default now(), unique(recipient_id,message_id));
create index push_pending on app_private.push_outbox(state,available_at);
create table app_private.operations (id uuid primary key default gen_random_uuid(), user_id uuid not null references app_private.users, subject text not null, request_id uuid not null, kind text not null check(kind in('publish_video','delete_account')), payload jsonb not null, post_id uuid references app_private.posts, state text not null default 'created' check(state in('created','charging','pending','charged','completed','refund_required','refunded','failed')), platform_reference text, last_error text, created_at timestamptz not null default now(), updated_at timestamptz not null default now(), unique(user_id,kind,request_id));
create table app_private.admin_audit (id bigint generated always as identity primary key, actor_id uuid not null references app_private.users, action text not null, target text, created_at timestamptz not null default now());
create table app_private.config (key text primary key, value jsonb not null);
create table app_private.revoked_subjects (subject_hash text primary key, deleted_at timestamptz not null default now());
insert into app_private.config values ('public','{}'::jsonb);

create function app_private.fail(code text) returns void language plpgsql set search_path='' as $$ begin raise exception '%',code using errcode='P0001'; end $$;
create function app_private.blocked(a uuid,b uuid) returns boolean language sql stable set search_path='' as $$ select exists(select 1 from app_private.blocks where (owner_id=a and target_id=b) or (owner_id=b and target_id=a)); $$;
create function app_private.active(a uuid) returns boolean language sql stable set search_path='' as $$ select exists(select 1 from app_private.users where id=a and state='active'); $$;
create function app_private.visible_post(p uuid,a uuid) returns boolean language sql stable set search_path='' as $$
 select exists(select 1 from app_private.posts p0 join app_private.users u on u.id=p0.author_id where p0.id=p and p0.status='published' and u.state='active' and not app_private.blocked(a,u.id) and (not u.private_profile or u.id=a or exists(select 1 from app_private.follows where owner_id=a and target_id=u.id)));
$$;
create function app_private.profile_json(u uuid,a uuid) returns jsonb language sql stable set search_path='' as $$
 select jsonb_build_object('id',id,'display_name',display_name,'bio',bio,'avatar_media_id',avatar_media_id,'following_count',(select count(*) from app_private.follows where owner_id=u),'follower_count',(select count(*) from app_private.follows where target_id=u),'post_count',(select count(*) from app_private.posts where author_id=u and status='published'),'following',exists(select 1 from app_private.follows where owner_id=a and target_id=u),'blocked',exists(select 1 from app_private.blocks where owner_id=a and target_id=u),'private_profile',private_profile) from app_private.users where id=u;
$$;
create function app_private.post_json(p uuid,a uuid) returns jsonb language sql stable set search_path='' as $$
 select jsonb_build_object('id',id,'kind',kind,'body',body,'media_id',media_id,'thumbnail_media_id',thumbnail_media_id,'status',status,'created_at',created_at,'author',app_private.profile_json(author_id,a),'liked',exists(select 1 from app_private.post_likes where post_id=p and user_id=a),'saved',exists(select 1 from app_private.post_saves where post_id=p and user_id=a),'like_count',(select count(*) from app_private.post_likes where post_id=p),'comment_count',(select count(*) from app_private.comments where post_id=p and status='published'),'share_count',(select count(*) from app_private.shares where post_id=p)) from app_private.posts where id=p;
$$;
create function app_private.message_json(m bigint,a uuid) returns jsonb language sql stable set search_path='' as $$
 select jsonb_build_object('id',m0.id,'client_id',client_id,'sender_id',sender_id,'kind',kind,'body',body,'media_id',media_id,'post_id',post_id,'created_at',created_at,'read',exists(select 1 from app_private.conversation_members where conversation_id=m0.conversation_id and user_id<>sender_id and read_id>=m0.id)) from app_private.messages m0 where m0.id=m;
$$;
create function app_private.conversation_json(c uuid,a uuid) returns jsonb language sql stable set search_path='' as $$
 select jsonb_build_object('id',c0.id,'state',state,'initiator_id',initiator_id,'peer',app_private.profile_json(case when member_low=a then member_high else member_low end,a),'peer_last_read_id',(select read_id from app_private.conversation_members where conversation_id=c and user_id<>a),'last_message',(select app_private.message_json(id,a) from app_private.messages where conversation_id=c and id>cm.deleted_through order by id desc limit 1),'unread_count',case when state='accepted' then (select count(*) from app_private.messages where conversation_id=c and sender_id<>a and id>greatest(cm.read_id,cm.deleted_through)) else 0 end,'updated_at',updated_at) from app_private.conversations c0 join app_private.conversation_members cm on cm.conversation_id=c0.id and cm.user_id=a where c0.id=c;
$$;

create function public.app_identity(p_subject text,p_name text,p_verified boolean) returns jsonb language plpgsql security invoker set search_path='' as $$
declare u app_private.users;
begin
 if p_subject is null or length(p_subject) not between 1 and 500 or not p_verified then perform app_private.fail('unauthorized'); end if;
 perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended('subject:'||p_subject,0));
 if exists(select 1 from app_private.revoked_subjects where subject_hash=encode(sha256(convert_to(p_subject,'UTF8')),'hex')) then perform app_private.fail('account_unavailable'); end if;
 insert into app_private.users(platform_subject,display_name) values(p_subject,coalesce(nullif(left(trim(p_name),80),''),'Yoga member')) on conflict(platform_subject) do nothing;
 select * into u from app_private.users where platform_subject=p_subject;
 if u.state in('banned','deleted') then perform app_private.fail('account_unavailable'); end if;
 return app_private.profile_json(u.id,u.id)||jsonb_build_object('state',u.state);
end $$;

create function app_private.require_conversation(c uuid,a uuid) returns app_private.conversations language plpgsql set search_path='' as $$
declare v app_private.conversations;
begin
 if a is null then perform app_private.fail('unauthorized'); end if;
 select * into v from app_private.conversations where id=c for update;
 if not found or a not in(v.member_low,v.member_high) or not app_private.active(v.member_low) or not app_private.active(v.member_high) or app_private.blocked(v.member_low,v.member_high) then perform app_private.fail('conversation_unavailable'); end if;
 return v;
end $$;

create function public.app_rpc(p_actor uuid,p_action text,p_payload jsonb default '{}') returns jsonb language plpgsql security invoker set search_path='' as $$
#variable_conflict use_variable
declare a uuid:=p_actor; p jsonb:=coalesce(p_payload,'{}'); target uuid; c app_private.conversations; m app_private.messages; med app_private.media; thumb app_private.media; u app_private.users; post app_private.posts; op app_private.operations; result jsonb; items jsonb; rid uuid; maxid bigint; lim integer; lastseq bigint; score bigint; kind text; enabled boolean; query text; ids uuid[];
begin
 if a is not null then perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended('actor:'||a::text,0)); end if;
 if a is not null and p_action<>'account.delete.prepare' then perform 1 from app_private.users where id=a for share; end if;
 if p_action not in('feed.list','posts.get','posts.shareLink','comments.list','courses.list','courses.get','profile.get','app.config','share.public','media.access') and not app_private.active(a) and p_action<>'account.delete.prepare' then perform app_private.fail('unauthorized'); end if;
 if a is not null and not app_private.active(a) and p_action<>'account.delete.prepare' then perform app_private.fail('account_unavailable'); end if;
 case p_action
 when 'app.config' then return coalesce((select value from app_private.config where key='public'),'{}');
 when 'profile.self','profile.get' then
  target:=case when p_action='profile.self' then a else (p->>'id')::uuid end;
  if not app_private.active(target) or app_private.blocked(a,target) then perform app_private.fail('not_found'); end if;
  return app_private.profile_json(target,a);
 when 'profile.update' then
  if p ? 'avatar_media_id' then
   select * into med from app_private.media where id=(p->>'avatar_media_id')::uuid and owner_id=a and purpose='avatar' and status='ready';
   if not found then perform app_private.fail('invalid_media'); end if;
   update app_private.media set attached=true where id=med.id;
   update app_private.media set attached=false where id=(select avatar_media_id from app_private.users where id=a) and id<>med.id;
  end if;
  update app_private.users set display_name=coalesce(nullif(trim(p->>'display_name'),''),display_name),bio=coalesce(p->>'bio',bio),avatar_media_id=coalesce(med.id,avatar_media_id),updated_at=now() where id=a;
  return app_private.profile_json(a,a);
 when 'relations.list' then
  target:=coalesce((p->>'user_id')::uuid,a); kind:=p->>'kind';
  if kind='blocked' and target<>a then perform app_private.fail('forbidden'); end if;
  if not app_private.active(target) or app_private.blocked(a,target) then perform app_private.fail('not_found'); end if;
  if target<>a and exists(select 1 from app_private.users where id=target and private_profile) and not exists(select 1 from app_private.follows where owner_id=a and target_id=target) then perform app_private.fail('forbidden'); end if;
  select coalesce(jsonb_agg(app_private.profile_json(id,a)),'[]') into items from app_private.users where state='active' and ((kind='followers' and id in(select owner_id from app_private.follows where target_id=target)) or (kind='following' and id in(select target_id from app_private.follows where owner_id=target)) or (kind='blocked' and id in(select target_id from app_private.blocks where owner_id=a))) and (kind='blocked' or not app_private.blocked(a,id));
  return jsonb_build_object('items',items);
 when 'relations.follow','relations.block' then
  target:=(p->>'user_id')::uuid; enabled:=(p->>'enabled')::boolean;
  if enabled is null or target=a or not app_private.active(target) then perform app_private.fail('invalid_request'); end if;
  -- Serialize both directions with open/send to avoid a block/send race.
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(least(a,target)::text||greatest(a,target)::text,0));
  if p_action='relations.follow' then
   if app_private.blocked(a,target) then perform app_private.fail('forbidden'); end if;
   if enabled then insert into app_private.follows values(a,target,now()) on conflict do nothing; else delete from app_private.follows where owner_id=a and target_id=target; end if;
  else
   if enabled then
    insert into app_private.blocks values(a,target,now()) on conflict do nothing;
    delete from app_private.follows where (owner_id=a and target_id=target) or (owner_id=target and target_id=a);
    update app_private.push_outbox set state='cancelled' where state in('pending','retry') and conversation_id in(select id from app_private.conversations where member_low=least(a,target) and member_high=greatest(a,target));
   else delete from app_private.blocks where owner_id=a and target_id=target; end if;
  end if;
  return jsonb_build_object('following',exists(select 1 from app_private.follows where owner_id=a and target_id=target),'blocked',exists(select 1 from app_private.blocks where owner_id=a and target_id=target));
 when 'feed.list' then
  kind:=coalesce(p->>'kind','all'); query:=left(coalesce(p->>'query',''),200);
  if kind not in('post','video','all') or coalesce(p->>'filter','popular') not in('popular','following','saved','mine') then perform app_private.fail('invalid_request'); end if;
  if p->>'filter' in('following','saved','mine') and a is null then perform app_private.fail('unauthorized'); end if;
  lastseq:=coalesce((p->'cursor'->>'seq')::bigint,9223372036854775807); score:=coalesce((p->'cursor'->>'score')::bigint,9223372036854775807);
  with candidates as (select po.id,po.seq,(select count(*) from app_private.post_likes where post_id=po.id) as score from app_private.posts po where (app_private.visible_post(po.id,a) or (p->>'filter'='mine' and po.author_id=a and po.status in('pending_review','hidden'))) and (kind='all' or po.kind=kind) and (query='' or po.body ilike '%'||query||'%') and (not(p ? 'author_id') or po.author_id=(p->>'author_id')::uuid) and (coalesce(p->>'filter','popular')<>'following' or exists(select 1 from app_private.follows where owner_id=a and target_id=po.author_id)) and (coalesce(p->>'filter','popular')<>'saved' or exists(select 1 from app_private.post_saves where user_id=a and post_id=po.id)) and (coalesce(p->>'filter','popular')<>'mine' or po.author_id=a)), page as (select * from candidates where case when coalesce(p->>'filter','popular')='popular' then (candidates.score,candidates.seq)<(score,lastseq) else candidates.seq<lastseq end order by case when coalesce(p->>'filter','popular')='popular' then candidates.score else 0 end desc,seq desc limit 25)
  select jsonb_build_object('items',coalesce(jsonb_agg(app_private.post_json(id,a) order by case when coalesce(p->>'filter','popular')='popular' then page.score else 0 end desc,seq desc),'[]'),'next_cursor',case when count(*)=25 then (select jsonb_build_object('seq',seq,'score',page.score) from page order by case when coalesce(p->>'filter','popular')='popular' then page.score else 0 end,seq limit 1) else null end) into result from page;
  return result;
 when 'posts.get','posts.shareLink','share.public' then
  target:=(p->>'id')::uuid;
  if not app_private.visible_post(target,case when p_action in('share.public','posts.shareLink') then null else a end) and not(p_action='posts.get' and exists(select 1 from app_private.posts where id=target and author_id=a and status in('pending_review','hidden'))) then perform app_private.fail('not_found'); end if;
  return app_private.post_json(target,case when p_action='share.public' then null else a end);
 when 'posts.like','posts.save','posts.share','posts.delete' then
  target:=(p->>'id')::uuid;
  if p_action='posts.delete' then
   update app_private.posts set status='deleted' where id=target and author_id=a;
   if not found then perform app_private.fail('not_found'); end if;
   return jsonb_build_object('deleted',true);
  end if;
  if not app_private.visible_post(target,a) then perform app_private.fail('not_found'); end if;
  if p_action='posts.share' then
   if not app_private.visible_post(target,null) then perform app_private.fail('private_content'); end if;
   insert into app_private.shares values(target,a,(p->>'request_id')::uuid,p->>'channel',now()) on conflict(user_id,request_id) do nothing;
   if exists(select 1 from app_private.shares where user_id=a and request_id=(p->>'request_id')::uuid and (post_id<>target or channel<>p->>'channel')) then perform app_private.fail('idempotency_conflict'); end if;
  else
   enabled:=(p->>'enabled')::boolean; if enabled is null then perform app_private.fail('invalid_request'); end if;
   if p_action='posts.like' then if enabled then insert into app_private.post_likes values(target,a) on conflict do nothing; else delete from app_private.post_likes where post_id=target and user_id=a; end if;
   else if enabled then insert into app_private.post_saves values(target,a) on conflict do nothing; else delete from app_private.post_saves where post_id=target and user_id=a; end if; end if;
  end if;
  return app_private.post_json(target,a);
 when 'comments.list','comments.create' then
  target:=(p->>'post_id')::uuid; if not app_private.visible_post(target,a) then perform app_private.fail('not_found'); end if;
  if p_action='comments.create' then
   insert into app_private.comments(post_id,author_id,body,request_id) values(target,a,trim(p->>'body'),(p->>'request_id')::uuid) on conflict(author_id,request_id) do nothing;
   if exists(select 1 from app_private.comments where author_id=a and request_id=(p->>'request_id')::uuid and (post_id<>target or body<>trim(p->>'body'))) then perform app_private.fail('idempotency_conflict'); end if;
  end if;
  select jsonb_build_object('items',coalesce(jsonb_agg(jsonb_build_object('id',id,'body',body,'created_at',created_at,'author',app_private.profile_json(author_id,a)) order by seq desc),'[]'),'next_cursor',case when count(*)=25 then min(seq)::text else null end) into result from (select * from app_private.comments where post_id=target and status='published' and seq<coalesce((p->>'cursor')::bigint,9223372036854775807) and not app_private.blocked(a,author_id) order by seq desc limit 25) q;
  return result;
 when 'posts.publish','posts.publish.prepare' then
  rid:=(p->>'request_id')::uuid; kind:=p->>'kind';
  if rid is null or kind not in('post','video') or length(trim(coalesce(p->>'body','')))>5000 then perform app_private.fail('invalid_request'); end if;
  if (select count(*) from app_private.posts where author_id=a and created_at>now()-interval '1 minute')>=10 and not exists(select 1 from app_private.posts where author_id=a and request_id=rid) then perform app_private.fail('rate_limited'); end if;
  select array_agg(value::uuid) into ids from jsonb_array_elements_text(coalesce(p->'media_ids','[]'));
  if coalesce(array_length(ids,1),0)>1 then perform app_private.fail('one_media_required'); end if;
  if ids is not null then
   select * into med from app_private.media where id=ids[1] and owner_id=a and status='ready' and purpose=case when kind='video' then 'video' else 'post' end for update;
   if not found then perform app_private.fail('invalid_media'); end if;
  end if;
  if (kind='video' and med.id is null) or (med.id is null and length(trim(coalesce(p->>'body','')))=0) then perform app_private.fail('invalid_request'); end if;
  if p ? 'thumbnail_media_id' then select * into thumb from app_private.media where id=(p->>'thumbnail_media_id')::uuid and owner_id=a and status='ready' and purpose='post' for update; if not found then perform app_private.fail('invalid_media'); end if; end if;
  select * into post from app_private.posts where author_id=a and request_id=rid;
  if found then
   if post.body<>coalesce(p->>'body','') or post.kind<>kind or post.media_id is distinct from med.id or post.thumbnail_media_id is distinct from thumb.id then perform app_private.fail('idempotency_conflict'); end if;
  else
   if med.attached or thumb.attached then perform app_private.fail('media_already_used'); end if;
   insert into app_private.posts(author_id,kind,body,media_id,thumbnail_media_id,status,request_id) values(a,kind,coalesce(p->>'body',''),med.id,thumb.id,case when kind='video' then 'draft' else 'published' end,rid) returning * into post;
   update app_private.media set attached=true where id in(med.id,thumb.id);
  end if;
  if kind='video' then
   insert into app_private.operations(user_id,subject,request_id,kind,payload,post_id) select a,platform_subject,rid,'publish_video',p,post.id from app_private.users where id=a on conflict on constraint operations_user_id_kind_request_id_key do nothing;
   select o.* into op from app_private.operations o where o.user_id=a and o.kind='publish_video' and o.request_id=rid;
   return jsonb_build_object('operation_id',op.id,'state',op.state,'post_id',post.id);
  end if;
  return app_private.post_json(post.id,a);
 when 'courses.list','courses.get','courses.progress' then
  if p_action='courses.progress' then
   target:=(p->>'id')::uuid;
   if not exists(select 1 from app_private.courses where id=target and status='published') then perform app_private.fail('not_found'); end if;
   insert into app_private.course_progress(course_id,user_id,seconds,completed) select target,a,least(greatest(0,(p->>'seconds')::integer),duration_seconds),coalesce((p->>'completed')::boolean,false) from app_private.courses where id=target on conflict(course_id,user_id) do update set seconds=greatest(app_private.course_progress.seconds,excluded.seconds),completed=app_private.course_progress.completed or excluded.completed,updated_at=now();
  end if;
  select jsonb_build_object('items',coalesce(jsonb_agg(to_jsonb(q)),'[]')) into result from (select co.id,co.title,co.description,co.media_id,co.thumbnail_media_id,co.duration_seconds,coalesce(cp.seconds,0) progress_seconds,coalesce(cp.completed,false) completed from app_private.courses co left join app_private.course_progress cp on cp.course_id=co.id and cp.user_id=a where co.status='published' and (not(p ? 'id') or co.id=(p->>'id')::uuid) and (not(p ? 'query') or co.title ilike '%'||left(p->>'query',200)||'%') and (not(p ? 'cursor') or co.id>(p->>'cursor')::uuid) order by co.id limit 25) q;
  if p_action='courses.list' then return result||jsonb_build_object('next_cursor',case when jsonb_array_length(result->'items')=25 then result->'items'->-1->>'id' else null end); end if;
  if jsonb_array_length(result->'items')=0 then perform app_private.fail('not_found'); end if;
  return result->'items'->0;
 when 'conversations.open' then
  target:=(p->>'peer_id')::uuid;
  if target=a or not app_private.active(target) then perform app_private.fail('invalid_request'); end if;
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(least(a,target)::text||greatest(a,target)::text,0));
  if app_private.blocked(a,target) then perform app_private.fail('conversation_unavailable'); end if;
  insert into app_private.conversations(member_low,member_high,initiator_id) values(least(a,target),greatest(a,target),a) on conflict(member_low,member_high) do nothing;
  select * into c from app_private.conversations where member_low=least(a,target) and member_high=greatest(a,target);
  insert into app_private.conversation_members(conversation_id,user_id) values(c.id,a),(c.id,target) on conflict do nothing;
  return app_private.conversation_json(c.id,a);
 when 'conversations.list' then
  select jsonb_build_object('items',coalesce(jsonb_agg(app_private.conversation_json(id,a) order by updated_at desc,id desc),'[]'),'next_cursor',(select jsonb_build_object('updated_at',updated_at,'id',id) from (select c0.updated_at,c0.id from app_private.conversations c0 join app_private.conversation_members cm on cm.conversation_id=c0.id and cm.user_id=a where not cm.hidden and (c0.state='pending' and c0.initiator_id<>a)=coalesce((p->>'requests')::boolean,false) and not app_private.blocked(c0.member_low,c0.member_high) and app_private.active(c0.member_low) and app_private.active(c0.member_high) and (not(p ? 'cursor') or (c0.updated_at,c0.id)<((p->'cursor'->>'updated_at')::timestamptz,(p->'cursor'->>'id')::uuid)) order by c0.updated_at desc,c0.id desc limit 25) z order by updated_at,id limit 1)) into result from (select c0.* from app_private.conversations c0 join app_private.conversation_members cm on cm.conversation_id=c0.id and cm.user_id=a where not cm.hidden and (c0.state='pending' and c0.initiator_id<>a)=coalesce((p->>'requests')::boolean,false) and not app_private.blocked(c0.member_low,c0.member_high) and app_private.active(c0.member_low) and app_private.active(c0.member_high) and (not(p ? 'cursor') or (c0.updated_at,c0.id)<((p->'cursor'->>'updated_at')::timestamptz,(p->'cursor'->>'id')::uuid)) order by c0.updated_at desc,c0.id desc limit 25) q;
  return result||jsonb_build_object('unread_count',case when coalesce((p->>'requests')::boolean,false) then 0 else (select count(*) from app_private.messages msg join app_private.conversations cv on cv.id=msg.conversation_id join app_private.conversation_members cm on cm.conversation_id=cv.id and cm.user_id=a where cv.state='accepted' and not cm.hidden and msg.sender_id<>a and msg.id>greatest(cm.read_id,cm.deleted_through) and not app_private.blocked(cv.member_low,cv.member_high) and app_private.active(cv.member_low) and app_private.active(cv.member_high)) end);
 when 'conversations.get','conversations.respond','conversations.delete','messages.get','messages.list','messages.send','messages.read' then
  target:=coalesce((p->>'conversation_id')::uuid,(p->>'id')::uuid);
  select * into c from app_private.conversations where id=target;
  if not found or a not in(c.member_low,c.member_high) then perform app_private.fail('conversation_unavailable'); end if;
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(c.member_low::text||c.member_high::text,0));
  if p_action='conversations.delete' then
   update app_private.conversation_members set deleted_through=coalesce((select max(id) from app_private.messages where conversation_id=c.id),0),hidden=true where conversation_id=c.id and user_id=a;
   return jsonb_build_object('deleted',true);
  end if;
  c:=app_private.require_conversation(target,a);
  if p_action='conversations.get' then return app_private.conversation_json(c.id,a);
  elsif p_action='conversations.respond' then
   if c.initiator_id=a or c.state<>'pending' or not(p ? 'accept') then perform app_private.fail('forbidden'); end if;
   update app_private.conversations set state=case when (p->>'accept')::boolean then 'accepted' else 'rejected' end,updated_at=now() where id=c.id;
   if not (p->>'accept')::boolean then update app_private.push_outbox set state='cancelled' where conversation_id=c.id and state in('pending','retry'); end if;
   return app_private.conversation_json(c.id,a);
  elsif p_action='messages.get' then
   select * into m from app_private.messages where id=(p->>'id')::bigint and conversation_id=c.id and id>(select deleted_through from app_private.conversation_members where conversation_id=c.id and user_id=a);
   if not found then perform app_private.fail('not_found'); end if;
   return app_private.message_json(m.id,a);
  elsif p_action='messages.list' then
   lim:=least(greatest(coalesce((p->>'limit')::integer,40),1),100);
   select jsonb_build_object('items',coalesce(jsonb_agg(app_private.message_json(id,a) order by id),'[]'),'next_cursor',case when p ? 'after_id' then max(id)::text else min(id)::text end,'has_more',count(*)=lim) into result from (select id from app_private.messages where conversation_id=c.id and id>(select deleted_through from app_private.conversation_members where conversation_id=c.id and user_id=a) and id<coalesce((p->>'before_id')::bigint,9223372036854775807) and id>coalesce((p->>'after_id')::bigint,0) order by case when p ? 'after_id' then id end asc,id desc limit lim) q;
   return result;
  elsif p_action='messages.read' then
   maxid:=(p->>'message_id')::bigint;
   if not exists(select 1 from app_private.messages where id=maxid and conversation_id=c.id) then perform app_private.fail('invalid_message'); end if;
   update app_private.conversation_members set read_id=greatest(read_id,maxid) where conversation_id=c.id and user_id=a;
   update app_private.push_outbox set state='cancelled' where recipient_id=a and conversation_id=c.id and message_id<=maxid and state in('pending','retry');
   return jsonb_build_object('read_id',(select read_id from app_private.conversation_members where conversation_id=c.id and user_id=a));
  else
   rid:=(p->>'client_id')::uuid; kind:=p->>'kind';
   select * into m from app_private.messages where sender_id=a and client_id=rid;
   if found then
    if m.conversation_id<>c.id or m.kind<>kind or m.body<>coalesce(p->>'body','') or m.media_id is distinct from (p->>'media_id')::uuid or m.post_id is distinct from (p->>'post_id')::uuid then perform app_private.fail('idempotency_conflict'); end if;
    return app_private.message_json(m.id,a);
   end if;
   if c.state='rejected' or (c.state='pending' and (c.initiator_id<>a or c.intro_sent or kind<>'text')) then perform app_private.fail('request_not_accepted'); end if;
   if (select count(*) from app_private.messages where sender_id=a and created_at>now()-interval '1 minute')>=60 then perform app_private.fail('rate_limited'); end if;
   if kind in('image','video','audio') then
    select * into med from app_private.media where id=(p->>'media_id')::uuid and owner_id=a and conversation_id=c.id and status='ready' and purpose='chat_'||kind for update;
    if not found or med.attached then perform app_private.fail('invalid_media'); end if;
   elsif kind='video_share' then
    if not exists(select 1 from app_private.posts po where po.id=(p->>'post_id')::uuid and po.kind='video') or not app_private.visible_post((p->>'post_id')::uuid,a) or not app_private.visible_post((p->>'post_id')::uuid,case when c.member_low=a then c.member_high else c.member_low end) then perform app_private.fail('invalid_post'); end if;
   end if;
   insert into app_private.messages(conversation_id,sender_id,client_id,kind,body,media_id,post_id) values(c.id,a,rid,kind,coalesce(p->>'body',''),(p->>'media_id')::uuid,(p->>'post_id')::uuid) returning * into m;
   if kind='video_share' then insert into app_private.shares(post_id,user_id,request_id,channel) values(m.post_id,a,rid,'chat') on conflict do nothing; end if;
   update app_private.media set attached=true where id=med.id;
   update app_private.conversations set intro_sent=true,updated_at=now() where id=c.id;
   update app_private.conversation_members set hidden=false where conversation_id=c.id;
   insert into app_private.push_outbox(recipient_id,conversation_id,message_id) values(case when c.member_low=a then c.member_high else c.member_low end,c.id,m.id);
   return app_private.message_json(m.id,a);
  end if;
 when 'media.prepare' then
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended('upload:'||a::text,0));
  kind:=p->>'purpose';
  if kind not in('avatar','post','video','chat_image','chat_video','chat_audio','course_video','course_thumbnail') then perform app_private.fail('invalid_media'); end if;
  if kind like 'course_%' and not exists(select 1 from app_private.users where id=a and is_admin) then perform app_private.fail('forbidden'); end if;
  if (select count(*) from app_private.media where owner_id=a and created_at>now()-interval '1 hour')>=30 then perform app_private.fail('rate_limited'); end if;
  if (select coalesce(sum(byte_count),0) from app_private.media where owner_id=a and status in('pending','ready'))+(p->>'byte_count')::bigint>1073741824 then perform app_private.fail('storage_limit_reached'); end if;
  if kind like 'chat_%' then
   c:=app_private.require_conversation((p->>'conversation_id')::uuid,a);
   if c.state<>'accepted' then perform app_private.fail('request_not_accepted'); end if;
  end if;
  rid:=gen_random_uuid();
  insert into app_private.media(id,owner_id,purpose,conversation_id,path,content_type,byte_count) values(rid,a,kind,c.id,a::text||'/'||rid::text,p->>'content_type',(p->>'byte_count')::bigint) returning * into med;
  return jsonb_build_object('id',med.id,'path',med.path);
 when 'media.complete','media.reject','media.inspect' then
  select * into med from app_private.media where id=(p->>'id')::uuid and owner_id=a for update;
  if not found or med.status in('deleted','rejected') then perform app_private.fail('invalid_media'); end if;
  if p_action='media.inspect' then return to_jsonb(med); end if;
  if p_action='media.reject' then update app_private.media set status='rejected' where id=med.id; return '{}'::jsonb; end if;
  if (p->>'verified_bytes')::bigint<>med.byte_count or p->>'verified_type'<>med.content_type then perform app_private.fail('invalid_media'); end if;
  if med.conversation_id is not null then c:=app_private.require_conversation(med.conversation_id,a); if c.state<>'accepted' then perform app_private.fail('request_not_accepted'); end if; end if;
  if med.purpose in('video','chat_video','course_video') and (p->>'duration_seconds')::numeric is null then perform app_private.fail('invalid_media'); end if;
  if med.purpose='video' and ((p->>'duration_seconds')::numeric>60.05 or greatest((p->>'width')::integer,(p->>'height')::integer)>1920 or least((p->>'width')::integer,(p->>'height')::integer)>1080) then perform app_private.fail('invalid_media'); end if;
  update app_private.media set status='ready',completed_at=now(),duration_seconds=(p->>'duration_seconds')::numeric,width=(p->>'width')::integer,height=(p->>'height')::integer where id=med.id;
  return jsonb_build_object('id',med.id,'media_id',med.id);
 when 'media.access' then
  select * into med from app_private.media where id=(p->>'id')::uuid and status='ready';
  if not found or not app_private.active(med.owner_id) then perform app_private.fail('not_found'); end if;
  if med.conversation_id is not null then
   c:=app_private.require_conversation(med.conversation_id,a);
   if c.state<>'accepted' or not exists(select 1 from app_private.messages m0 join app_private.conversation_members cm on cm.conversation_id=m0.conversation_id and cm.user_id=a where m0.media_id=med.id and m0.id>cm.deleted_through) then
    if not(med.owner_id=a and not med.attached) then perform app_private.fail('forbidden'); end if;
   end if;
  elsif med.owner_id<>a or a is null then
   if not exists(select 1 from app_private.posts where med.id in(media_id,thumbnail_media_id) and app_private.visible_post(id,a)) and not exists(select 1 from app_private.users where avatar_media_id=med.id and state='active' and not app_private.blocked(a,id)) and not exists(select 1 from app_private.courses where status='published' and med.id in(media_id,thumbnail_media_id)) and not exists(select 1 from app_private.users where id=a and (is_admin or staff_role='moderator')) then perform app_private.fail('forbidden'); end if;
  end if;
  return jsonb_build_object('path',med.path,'content_type',med.content_type,'expires_in',coalesce((select least(duration_seconds,7200)+300 from app_private.courses where media_id=med.id and status='published' limit 1),60));
 when 'reports.create' then
  kind:=p->>'target_type';
  if kind='user' then if not app_private.active((p->>'target_id')::uuid) then perform app_private.fail('not_found'); end if;
  elsif kind='post' then if not app_private.visible_post((p->>'target_id')::uuid,a) then perform app_private.fail('not_found'); end if;
  elsif kind='message' then select conversation_id into target from app_private.messages where id=(p->>'target_id')::bigint; c:=app_private.require_conversation(target,a);
  else perform app_private.fail('invalid_request'); end if;
  if (select count(*) from app_private.reports where reporter_id=a and created_at>now()-interval '1 hour')>=20 then perform app_private.fail('rate_limited'); end if;
  insert into app_private.reports(reporter_id,target_type,target_id,reason,details) values(a,kind,p->>'target_id',p->>'reason',coalesce(p->>'details','')) returning id into target;
  return jsonb_build_object('id',target,'status','open');
 when 'settings.get','settings.update' then
  if p_action='settings.update' then update app_private.users set notifications_enabled=coalesce((p->>'notifications_enabled')::boolean,notifications_enabled),private_profile=coalesce((p->>'private_profile')::boolean,private_profile) where id=a; end if;
  return (select jsonb_build_object('notifications_enabled',notifications_enabled,'private_profile',private_profile) from app_private.users where id=a);
 when 'devices.register' then
  insert into app_private.devices(user_id,token,environment) values(a,p->>'token',p->>'environment') on conflict(token,environment) do update set user_id=a,updated_at=now(); return jsonb_build_object('registered',true);
 when 'devices.unregister' then
  delete from app_private.devices where user_id=a and token=p->>'token' and environment=p->>'environment'; return jsonb_build_object('unregistered',true);
 when 'account.delete.prepare' then
  if a is null or not exists(select 1 from app_private.users where id=a and state in('active','deletion_pending')) then perform app_private.fail('unauthorized'); end if;
  rid:=(p->>'request_id')::uuid;
  select o.* into op from app_private.operations o where o.user_id=a and o.kind='delete_account' order by o.created_at limit 1 for update;
  if not found then insert into app_private.operations(user_id,subject,request_id,kind,payload) select a,platform_subject,rid,'delete_account','{}' from app_private.users where id=a returning * into op; end if;
  update app_private.users set state='deletion_pending',notifications_enabled=false where id=a;
  update app_private.courses set status='hidden' where media_id in(select id from app_private.media where owner_id=a);
  delete from app_private.devices where user_id=a;
  update app_private.push_outbox set state='cancelled' where recipient_id=a and state in('pending','retry');
  return jsonb_build_object('operation_id',op.id,'state',op.state);
 else perform app_private.fail('unknown_action');
 end case;
end $$;

-- Functions in public are deny by default, including the identity mapper.
revoke all on function public.app_identity(text,text,boolean) from public,anon,authenticated;
revoke all on function public.app_rpc(uuid,text,jsonb) from public,anon,authenticated;
grant execute on function public.app_identity(text,text,boolean), public.app_rpc(uuid,text,jsonb) to service_role;
do $$ declare t record; begin for t in select tablename from pg_tables where schemaname='app_private' loop execute format('alter table app_private.%I enable row level security',t.tablename); execute format('revoke all on app_private.%I from public,anon,authenticated',t.tablename); end loop; end $$;
grant all on all tables in schema app_private to service_role;
grant usage,select on all sequences in schema app_private to service_role;
grant execute on all functions in schema app_private to service_role;

insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types) values('community-private','community-private',false,104857600,array['image/jpeg','image/png','image/webp','video/mp4','video/quicktime','audio/mp4','audio/mpeg','audio/wav']) on conflict(id) do update set public=false,file_size_limit=excluded.file_size_limit,allowed_mime_types=excluded.allowed_mime_types;
-- No storage.objects policies: public clients cannot list/read/write this bucket.
-- Restrictive defense also defeats any older broad permissive storage policy.
create policy community_private_bucket_deny on storage.objects as restrictive for all to anon,authenticated using(bucket_id<>'community-private') with check(bucket_id<>'community-private');
commit;
