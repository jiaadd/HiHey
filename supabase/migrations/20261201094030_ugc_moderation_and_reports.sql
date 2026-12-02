-- Review every new community submission and report exact comment/course targets.
-- Existing published content, paid-course access and video wallet operations remain intact.
begin;
alter table app_private.comments drop constraint comments_status_check;
alter table app_private.comments add constraint comments_status_check check(status in('pending_review','published','hidden','deleted'));
alter table app_private.comments alter column status set default 'pending_review';
alter table app_private.reports drop constraint reports_target_type_check;
alter table app_private.reports add constraint reports_target_type_check check(target_type in('user','post','message','comment','course'));
create index comments_review_queue on app_private.comments(status,seq desc);

create function app_private.can_moderate(a uuid) returns boolean language sql stable security invoker set search_path='' as $$
 select exists(select 1 from app_private.users where id=a and state='active' and (is_admin or staff_role='moderator'));
$$;
create function app_private.visible_comment(c uuid,a uuid) returns boolean language sql stable security invoker set search_path='' as $$
 select exists(select 1 from app_private.comments co join app_private.users u on u.id=co.author_id
  where co.id=c and u.state='active' and not app_private.blocked(a,u.id) and app_private.visible_post(co.post_id,a)
   and (co.status='published' or (co.status='pending_review' and (co.author_id=a or app_private.can_moderate(a)))));
$$;
create function app_private.comment_json(c uuid,a uuid) returns jsonb language sql stable security invoker set search_path='' as $$
 select jsonb_build_object('id',id,'post_id',post_id,'body',body,'status',status,'created_at',created_at,'author',app_private.profile_json(author_id,a))
 from app_private.comments where id=c;
$$;
create or replace function app_private.post_json(p uuid,a uuid) returns jsonb language sql stable set search_path='' as $$
 select jsonb_build_object('id',id,'kind',kind,'body',body,'media_id',media_id,'thumbnail_media_id',thumbnail_media_id,'status',status,'created_at',created_at,'allow_sharing',allow_sharing,
  'author',app_private.profile_json(author_id,a),'liked',exists(select 1 from app_private.post_likes where post_id=p and user_id=a),
  'saved',exists(select 1 from app_private.post_saves where post_id=p and user_id=a),'like_count',(select count(*) from app_private.post_likes where post_id=p),
  'comment_count',(select count(*) from app_private.comments where post_id=p and app_private.visible_comment(id,a)),
  'share_count',(select count(*) from app_private.shares where post_id=p)) from app_private.posts where id=p;
$$;

alter function public.app_rpc(uuid,text,jsonb) set schema app_private;
alter function app_private.app_rpc(uuid,text,jsonb) rename to rpc_before_ugc_review;
create function public.app_rpc(p_actor uuid,p_action text,p_payload jsonb default '{}') returns jsonb language plpgsql security invoker set search_path='' as $$
declare
 a uuid:=p_actor; p jsonb:=coalesce(p_payload,'{}'); target uuid; rid uuid; result jsonb; kind text; body text;
 comment app_private.comments; parent app_private.posts; was_existing boolean;
begin
 if p_action not in('posts.publish','posts.publish.prepare','comments.list','comments.create','comments.delete','reports.create') then
  return app_private.rpc_before_ugc_review(a,p_action,p);
 end if;
 if jsonb_typeof(p) is distinct from 'object' then perform app_private.fail('invalid_request'); end if;
 if a is not null then
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended('actor:'||a::text,0));
  perform 1 from app_private.users where id=a and state='active' for share;
  if not found then perform app_private.fail('account_unavailable'); end if;
 elsif p_action<>'comments.list' then perform app_private.fail('unauthorized'); end if;
 if p_action in('posts.publish','posts.publish.prepare') then
  -- The previous chain still owns media verification, idempotency, the video
  -- debit and operation completion. No old published request is re-moderated.
  was_existing:=exists(select 1 from app_private.posts where author_id=a and request_id=(p->>'request_id')::uuid);
  result:=app_private.rpc_before_ugc_review(a,p_action,p);
  if p->>'kind'='post' and not was_existing then
   update app_private.posts set status='pending_review' where id=(result->>'id')::uuid and author_id=a and status='published';
   return app_private.post_json((result->>'id')::uuid,a);
  end if;
  return result;
 end if;
 if p_action='comments.delete' then
  select * into comment from app_private.comments where id=(p->>'id')::uuid for update;
  if not found then perform app_private.fail('not_found'); end if;
  if comment.author_id<>a then perform app_private.fail('forbidden'); end if;
  update app_private.comments set status='deleted' where id=comment.id and status<>'deleted';
  return jsonb_build_object('id',comment.id,'deleted',true);
 end if;
 if p_action in('comments.list','comments.create') then
  target:=(p->>'post_id')::uuid;
  select * into parent from app_private.posts where id=target for share;
  if not found or not app_private.visible_post(target,a) then perform app_private.fail('not_found'); end if;
  if p_action='comments.create' then
   if jsonb_typeof(p->'body') is distinct from 'string' or jsonb_typeof(p->'request_id') is distinct from 'string' then perform app_private.fail('invalid_request'); end if;
   body:=trim(p->>'body'); rid:=(p->>'request_id')::uuid;
   if rid is null or length(body) not between 1 and 2000 then perform app_private.fail('invalid_request'); end if;
   if (select count(*) from app_private.comments where author_id=a and created_at>now()-interval '1 minute')>=10
    and not exists(select 1 from app_private.comments where author_id=a and request_id=rid) then perform app_private.fail('rate_limited'); end if;
   insert into app_private.comments(post_id,author_id,body,request_id,status) values(target,a,body,rid,'pending_review') on conflict(author_id,request_id) do nothing;
   select * into comment from app_private.comments where author_id=a and request_id=rid;
   if comment.post_id<>target or comment.body<>body then perform app_private.fail('idempotency_conflict'); end if;
   return app_private.comment_json(comment.id,a);
  end if;
  with page as (select id,seq from app_private.comments where post_id=target and app_private.visible_comment(id,a)
   and seq<coalesce((p->>'cursor')::bigint,9223372036854775807) order by seq desc limit 25)
  select jsonb_build_object('items',coalesce(jsonb_agg(app_private.comment_json(id,a) order by seq desc),'[]'),
   'next_cursor',case when count(*)=25 then min(seq)::text else null end) into result from page;
  return result;
 end if;
 kind:=p->>'target_type';
 if kind not in('comment','course') or kind is null then return app_private.rpc_before_ugc_review(a,p_action,p); end if;
 target:=(p->>'target_id')::uuid;
 if kind='comment' then
  -- A client-supplied parent ID or prose cannot widen this authorization.
  select * into comment from app_private.comments where id=target and status='published' for share;
  if not found or not app_private.visible_comment(target,a) then perform app_private.fail('not_found'); end if;
 else
  -- Locked courses expose their published metadata, so reporting never requires
  -- an unlock and never returns the paid media UUID/path to the reporter.
  perform 1 from app_private.courses where id=target and status='published' for share;
  if not found then perform app_private.fail('not_found'); end if;
 end if;
 if jsonb_typeof(p->'reason') is distinct from 'string' or length(trim(p->>'reason')) not between 1 and 100
  or (p ? 'details' and jsonb_typeof(p->'details') is distinct from 'string') or length(coalesce(p->>'details',''))>2000 then
  perform app_private.fail('invalid_request');
 end if;
 if (select count(*) from app_private.reports where reporter_id=a and created_at>now()-interval '1 hour')>=20 then perform app_private.fail('rate_limited'); end if;
 insert into app_private.reports(reporter_id,target_type,target_id,reason,details) values(a,kind,target::text,trim(p->>'reason'),coalesce(p->>'details','')) returning id into rid;
 return jsonb_build_object('id',rid,'status','open');
exception when invalid_text_representation or numeric_value_out_of_range then
 perform app_private.fail('invalid_request'); return null;
end $$;

alter function public.app_admin(uuid,text,jsonb) set schema app_private;
alter function app_private.app_admin(uuid,text,jsonb) rename to admin_before_ugc_review;
create function public.app_admin(p_actor uuid,p_action text,p_payload jsonb default '{}') returns jsonb language plpgsql security invoker set search_path='' as $$
declare
 p jsonb:=coalesce(p_payload,'{}'); target uuid; owner_id uuid; locked_actor uuid; wanted text; result jsonb;
 comment app_private.comments; post app_private.posts; report app_private.reports; attachment_ids uuid[]:='{}'; target_json jsonb;
begin
 if p_action not in('admin.comments','admin.comment.approve','admin.comment.hide','admin.course.hide','admin.report.get','admin.post.approve') then
  return app_private.admin_before_ugc_review(p_actor,p_action,p);
 end if;
 if jsonb_typeof(p) is distinct from 'object' then perform app_private.fail('invalid_request'); end if;
 if p_action='admin.report.get' then
  -- Preserve the existing roles for historical report types. New content review
  -- is restricted to active admins/moderators, never the support role.
  select * into report from app_private.reports where id=(p->>'id')::uuid;
  if not found or report.target_type not in('comment','course') then return app_private.admin_before_ugc_review(p_actor,p_action,p); end if;
 end if;
 if not app_private.can_moderate(p_actor) then perform app_private.fail('forbidden'); end if;
 if p_action in('admin.comment.approve','admin.comment.hide') then
  select author_id into owner_id from app_private.comments where id=(p->>'id')::uuid;
 elsif p_action='admin.post.approve' then
  select author_id into owner_id from app_private.posts where id=(p->>'id')::uuid;
 end if;
 foreach locked_actor in array app_private.actor_lock_order(p_actor,owner_id) loop
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended('actor:'||locked_actor::text,0));
 end loop;
 perform 1 from app_private.users where id=p_actor and state='active' and (is_admin or staff_role='moderator') for share;
 if not found then perform app_private.fail('forbidden'); end if;
 if p_action='admin.post.approve' then
  select * into post from app_private.posts where id=(p->>'id')::uuid for update;
  if not found then perform app_private.fail('not_found'); end if;
  if post.kind='video' then return app_private.admin_before_ugc_review(p_actor,p_action,p); end if;
  perform 1 from app_private.users where id=post.author_id and state='active' for share;
  if not found or post.status<>'pending_review' then perform app_private.fail('not_found'); end if;
  update app_private.posts set status='published' where id=post.id;
  target:=post.id;
 elsif p_action='admin.comments' then
  wanted:=coalesce(p->>'status','pending_review');
  if wanted not in('all','pending_review','published','hidden','deleted') then perform app_private.fail('invalid_request'); end if;
  with page as (select * from app_private.comments where (wanted='all' or status=wanted)
   and seq<coalesce((p->>'cursor')::bigint,9223372036854775807) order by seq desc limit 25)
  select jsonb_build_object('items',coalesce(jsonb_agg(app_private.comment_json(id,p_actor)||jsonb_build_object('post',
   (select jsonb_build_object('id',po.id,'kind',po.kind,'body',po.body,'status',po.status) from app_private.posts po where po.id=page.post_id)) order by seq desc),'[]'),
   'next_cursor',case when count(*)=25 then min(seq)::text else null end) into result from page;
  return result;
 elsif p_action in('admin.comment.approve','admin.comment.hide') then
  select * into comment from app_private.comments where id=(p->>'id')::uuid and status<>'deleted' for update;
  if not found then perform app_private.fail('not_found'); end if;
  if p_action='admin.comment.approve' then
   perform 1 from app_private.users where id=comment.author_id and state='active' for share;
   if not found or comment.status<>'pending_review' then perform app_private.fail('not_found'); end if;
   perform 1 from app_private.posts where id=comment.post_id and status='published' and app_private.active(author_id) for share;
   if not found then perform app_private.fail('not_found'); end if;
  end if;
  update app_private.comments set status=case when p_action='admin.comment.approve' then 'published' else 'hidden' end where id=comment.id;
  target:=comment.id;
 elsif p_action='admin.course.hide' then
  update app_private.courses set status='hidden' where id=(p->>'id')::uuid returning id into target;
  if not found then perform app_private.fail('not_found'); end if;
 elsif p_action='admin.report.get' then
  if report.target_type='comment' then
   select app_private.comment_json(co.id,p_actor)||jsonb_build_object('post',
    (select jsonb_build_object('id',po.id,'kind',po.kind,'body',po.body,'status',po.status,'author_id',po.author_id) from app_private.posts po where po.id=co.post_id))
    into target_json from app_private.comments co where co.id=report.target_id::uuid;
  else
   select jsonb_build_object('id',co.id,'title',co.title,'description',co.description,'status',co.status,'price_diamonds',co.price_diamonds,'duration_seconds',co.duration_seconds),
    array[co.media_id,co.thumbnail_media_id] into target_json,attachment_ids from app_private.courses co where co.id=report.target_id::uuid;
  end if;
  result:=jsonb_build_object('report',to_jsonb(report),'target',target_json,'_report_attachments',coalesce(
   (select jsonb_agg(jsonb_build_object('attachment_id',m.id,'path',m.path,'content_type',m.content_type)) from app_private.media m where m.id=any(attachment_ids) and m.status='ready'),'[]'));
  insert into app_private.admin_audit(actor_id,action,target) values(p_actor,p_action,report.id::text);
  return result;
 end if;
 insert into app_private.admin_audit(actor_id,action,target) values(p_actor,p_action,target::text);
 return jsonb_build_object('id',target,'updated',true);
exception when invalid_text_representation or numeric_value_out_of_range then
 perform app_private.fail('invalid_request'); return null;
end $$;

-- No public or authenticated direct bypass route; the Edge service remains the caller.
alter table app_private.comments enable row level security;
revoke all on app_private.comments,app_private.reports from public,anon,authenticated;
revoke all on function public.app_rpc(uuid,text,jsonb),public.app_admin(uuid,text,jsonb),
 app_private.rpc_before_ugc_review(uuid,text,jsonb),app_private.admin_before_ugc_review(uuid,text,jsonb),
 app_private.can_moderate(uuid),app_private.visible_comment(uuid,uuid),app_private.comment_json(uuid,uuid),app_private.post_json(uuid,uuid)
from public,anon,authenticated;
grant execute on function public.app_rpc(uuid,text,jsonb),public.app_admin(uuid,text,jsonb),
 app_private.rpc_before_ugc_review(uuid,text,jsonb),app_private.admin_before_ugc_review(uuid,text,jsonb),
 app_private.can_moderate(uuid),app_private.visible_comment(uuid,uuid),app_private.comment_json(uuid,uuid),app_private.post_json(uuid,uuid)
to service_role;
commit;
