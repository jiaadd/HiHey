begin;
create table app_private.push_deliveries (outbox_id bigint not null references app_private.push_outbox on delete cascade, token text not null, environment text not null, state text not null default 'retry' check(state in('retry','sent','invalid')), updated_at timestamptz not null default now(), primary key(outbox_id,token,environment));
alter table app_private.push_deliveries enable row level security;
revoke all on app_private.push_deliveries from public,anon,authenticated;
grant all on app_private.push_deliveries to service_role;
create function public.app_worker(p_action text,p_payload jsonb default '{}') returns jsonb language plpgsql security invoker set search_path='' as $$
#variable_conflict use_variable
declare p jsonb:=coalesce(p_payload,'{}'); op app_private.operations; u app_private.users; post app_private.posts; result jsonb; a uuid; target uuid;
begin
 case p_action
 when 'gift.recipient' then
  a:=(p->>'actor_id')::uuid; target:=(p->>'post_id')::uuid;
  if not app_private.active(a) or not app_private.visible_post(target,a) then perform app_private.fail('not_found'); end if;
  select u0.* into u from app_private.users u0 join app_private.posts po on po.author_id=u0.id where po.id=target;
  if u.id=a then perform app_private.fail('cannot_gift_self'); end if;
  return jsonb_build_object('subject',u.platform_subject);
 when 'operation.get' then
  select * into op from app_private.operations where id=(p->>'id')::uuid;
  if not found then perform app_private.fail('not_found'); end if;
  select * into u from app_private.users where id=op.user_id;
  return to_jsonb(op);
 when 'operation.pending' then
  return jsonb_build_object('items',coalesce((select jsonb_agg(to_jsonb(q)) from (select o.id,o.kind,o.state,o.subject from app_private.operations o where (o.kind='publish_video' and o.state in('charging','pending','charged','refund_required')) or (o.kind='delete_account' and o.state not in('completed','failed')) order by o.updated_at limit 25) q),'[]'));
 when 'operation.state' then
  select * into op from app_private.operations where id=(p->>'id')::uuid for update;
  if not found then perform app_private.fail('not_found'); end if;
  if p->>'state' not in('charging','pending','charged','refund_required','refunded','failed') then perform app_private.fail('invalid_state'); end if;
  if op.state='refunded' then return to_jsonb(op); end if;
  if op.state='refund_required' and p->>'state' not in('refund_required','refunded') then return to_jsonb(op); end if;
  if op.state='completed' and p->>'state'<>'refund_required' then return to_jsonb(op); end if;
  if op.state='charged' and p->>'state' not in('charged','refund_required') then return to_jsonb(op); end if;
  if p->>'state'='refunded' and op.state<>'refund_required' then perform app_private.fail('invalid_state'); end if;
  update app_private.operations set state=p->>'state',platform_reference=coalesce(p->>'reference',platform_reference),last_error=left(p->>'error',100),updated_at=now() where id=op.id returning * into op;
  return to_jsonb(op);
 when 'publication.finish' then
  select * into op from app_private.operations where id=(p->>'id')::uuid and kind='publish_video' for update;
  if not found then perform app_private.fail('not_found'); end if;
  if op.state='completed' then return app_private.post_json(op.post_id,op.user_id); end if;
  if op.state<>'charged' then perform app_private.fail('payment_not_confirmed'); end if;
  select * into post from app_private.posts where id=op.post_id for update;
  if post.status<>'draft' or not app_private.active(op.user_id) then
   update app_private.operations set state='refund_required',updated_at=now() where id=op.id;
   return jsonb_build_object('refund_required',true,'operation_id',op.id);
  end if;
  update app_private.posts set status='pending_review' where id=post.id;
  update app_private.operations set state='completed',updated_at=now() where id=op.id;
  return app_private.post_json(post.id,op.user_id);
 when 'account.media' then
  select * into op from app_private.operations where id=(p->>'id')::uuid and kind='delete_account';
  if not found then perform app_private.fail('not_found'); end if;
  return jsonb_build_object('paths',coalesce((select jsonb_agg(path) from app_private.media where owner_id=op.user_id and status<>'deleted'),'[]'));
 when 'account.blockers' then
  select * into op from app_private.operations where id=(p->>'id')::uuid and kind='delete_account';
  if not found then perform app_private.fail('not_found'); end if;
  update app_private.operations set state='refund_required',updated_at=now() where user_id=op.user_id and kind='publish_video' and state='charged';
  return jsonb_build_object('count',(select count(*) from app_private.operations where user_id=op.user_id and kind='publish_video' and state in('charging','pending','charged','refund_required')));
 when 'account.finish' then
  select * into op from app_private.operations where id=(p->>'id')::uuid and kind='delete_account' for update;
  if found and op.state='completed' then return jsonb_build_object('deleted',true); end if;
  if not found or op.state<>'charged' then perform app_private.fail('deletion_not_confirmed'); end if;
  select * into u from app_private.users where id=op.user_id;
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended('subject:'||u.platform_subject,0));
  select * into u from app_private.users where id=op.user_id for update;
  insert into app_private.revoked_subjects(subject_hash) values(encode(sha256(convert_to(u.platform_subject,'UTF8')),'hex')) on conflict do nothing;
  update app_private.posts set status='deleted',body='',media_id=null,thumbnail_media_id=null where author_id=u.id;
  update app_private.comments set status='deleted',body='[Deleted]' where author_id=u.id;
  update app_private.messages set kind='text',body='[Deleted]',media_id=null,post_id=null where sender_id=u.id;
  update app_private.media set status='deleted' where owner_id=u.id;
  delete from app_private.follows where owner_id=u.id or target_id=u.id;
  delete from app_private.blocks where owner_id=u.id or target_id=u.id;
  delete from app_private.post_likes where user_id=u.id;
  delete from app_private.post_saves where user_id=u.id;
  delete from app_private.course_progress where user_id=u.id;
  delete from app_private.devices where user_id=u.id;
  delete from app_private.push_deliveries where outbox_id in(select id from app_private.push_outbox where recipient_id=u.id);
  update app_private.reports set details='' where reporter_id=u.id;
  update app_private.push_outbox set state='cancelled' where conversation_id in(select id from app_private.conversations where u.id in(member_low,member_high));
  update app_private.users set state='deleted',platform_subject='deleted:'||u.id::text,display_name='Deleted member',bio='',avatar_media_id=null,is_admin=false,notifications_enabled=false,private_profile=true,updated_at=now() where id=u.id;
  update app_private.operations set payload='{}',updated_at=now() where user_id=u.id;
  update app_private.operations set state='completed',updated_at=now() where id=op.id;
  return jsonb_build_object('deleted',true);
 when 'push.claim' then
  update app_private.push_outbox set state='failed',last_error='attempts_exhausted' where state in('pending','retry','processing') and attempts>=8 and available_at<=now();
  update app_private.push_outbox set state='cancelled' where state in('pending','retry','processing') and (not app_private.active(recipient_id) or exists(select 1 from app_private.conversations c where c.id=conversation_id and (c.state='rejected' or not app_private.active(c.member_low) or not app_private.active(c.member_high) or app_private.blocked(c.member_low,c.member_high))) or not exists(select 1 from app_private.users where id=recipient_id and notifications_enabled) or exists(select 1 from app_private.conversation_members where conversation_id=app_private.push_outbox.conversation_id and user_id=recipient_id and read_id>=message_id));
  with claimed as (select id from app_private.push_outbox where state in('pending','retry','processing') and available_at<=now() and attempts<8 order by id for update skip locked limit 25), leased as (update app_private.push_outbox set state='processing',attempts=attempts+1,available_at=now()+interval '2 minutes' where id in(select id from claimed) returning *)
  select jsonb_build_object('items',coalesce(jsonb_agg(to_jsonb(l)||jsonb_build_object('devices',coalesce((select jsonb_agg(jsonb_build_object('token',d.token,'environment',d.environment)) from app_private.devices d where d.user_id=l.recipient_id and not exists(select 1 from app_private.push_deliveries pd where pd.outbox_id=l.id and pd.token=d.token and pd.environment=d.environment and pd.state in('sent','invalid'))),'[]'))),'[]')) into result from leased l;
  return result;
 when 'push.device.authorize' then
  return jsonb_build_object('allowed',exists(select 1 from app_private.push_outbox o join app_private.users u0 on u0.id=o.recipient_id join app_private.conversations c on c.id=o.conversation_id join app_private.devices d on d.user_id=o.recipient_id where o.id=(p->>'id')::bigint and o.state='processing' and d.token=p->>'token' and d.environment=p->>'environment' and u0.state='active' and u0.notifications_enabled and c.state<>'rejected' and app_private.active(c.member_low) and app_private.active(c.member_high) and not app_private.blocked(c.member_low,c.member_high) and not exists(select 1 from app_private.conversation_members where conversation_id=o.conversation_id and user_id=o.recipient_id and read_id>=o.message_id)));
 when 'push.device.finish' then
  insert into app_private.push_deliveries(outbox_id,token,environment,state) values((p->>'id')::bigint,p->>'token',p->>'environment',p->>'state') on conflict(outbox_id,token,environment) do update set state=excluded.state,updated_at=now();
  return '{}';
 when 'push.finish' then
  if p->>'state' not in('sent','retry','cancelled') then perform app_private.fail('invalid_state'); end if;
  update app_private.push_outbox set state=p->>'state',last_error=left(p->>'error',100),available_at=now()+interval '5 minutes' where id=(p->>'id')::bigint and state='processing';
  return jsonb_build_object('updated',found);
 when 'device.remove' then delete from app_private.devices where token=p->>'token' and environment=p->>'environment'; return '{}';
 when 'cleanup.claim' then
  with candidates as (select m.id from app_private.media m where m.status in('pending','ready','rejected') and m.created_at<now()-interval '24 hours' and not exists(select 1 from app_private.posts where m.id in(media_id,thumbnail_media_id) and status<>'deleted') and not exists(select 1 from app_private.users where avatar_media_id=m.id and state<>'deleted') and not exists(select 1 from app_private.messages where media_id=m.id) and not exists(select 1 from app_private.courses where m.id in(media_id,thumbnail_media_id)) order by m.created_at for update skip locked limit 100), claimed as (update app_private.media set status='rejected' where id in(select id from candidates) returning id,path)
  select jsonb_build_object('items',coalesce(jsonb_agg(to_jsonb(claimed)),'[]')) into result from claimed;
  return result;
 when 'cleanup.finish' then
  update app_private.media set status='deleted' where id=(p->>'id')::uuid and status='rejected'; return jsonb_build_object('updated',found);
 else perform app_private.fail('unknown_action');
 end case;
end $$;

create function public.app_admin(p_actor uuid,p_action text,p_payload jsonb default '{}') returns jsonb language plpgsql security invoker set search_path='' as $$
#variable_conflict use_variable
declare p jsonb:=coalesce(p_payload,'{}'); target uuid; result jsonb; med app_private.media; thumb app_private.media; role text;
begin
 select case when is_admin then 'admin' else staff_role end into role from app_private.users where id=p_actor and state='active';
 if role is null or role='member' then perform app_private.fail('forbidden'); end if;
 if role='moderator' and p_action not in('admin.overview','admin.reports','admin.posts','admin.report.update','admin.post.hide','admin.post.reject','admin.post.approve') then perform app_private.fail('forbidden'); end if;
 if role='support' and p_action not in('admin.overview','admin.reports','admin.users','admin.report.update') then perform app_private.fail('forbidden'); end if;
 case p_action
 when 'admin.overview' then return jsonb_build_object('role',role,'users',(select count(*) from app_private.users where state='active'),'posts',(select count(*) from app_private.posts where status='published'),'open_reports',(select count(*) from app_private.reports where status='open'),'pending_operations',(select count(*) from app_private.operations where state not in('completed','failed','refunded')),'failed_pushes',(select count(*) from app_private.push_outbox where state='failed'));
 when 'admin.reports' then select jsonb_build_object('items',coalesce(jsonb_agg(to_jsonb(q)),'[]')) into result from (select * from app_private.reports order by created_at desc limit 100) q; return result;
 when 'admin.posts' then select jsonb_build_object('items',coalesce(jsonb_agg(app_private.post_json(id,p_actor) order by seq desc),'[]')) into result from (select * from app_private.posts where seq<coalesce((p->>'cursor')::bigint,9223372036854775807) order by seq desc limit 50) q; return result;
 when 'admin.users' then select jsonb_build_object('items',coalesce(jsonb_agg(to_jsonb(q)),'[]')) into result from (select id,display_name,bio,state,created_at from app_private.users where not(p ? 'id') or id=(p->>'id')::uuid order by created_at desc limit 100) q; return result;
 when 'admin.report.update' then
  update app_private.reports set status=p->>'status' where id=(p->>'id')::uuid;
 when 'admin.post.approve' then
  target:=(p->>'id')::uuid;
  if not exists(select 1 from app_private.operations where post_id=target and kind='publish_video' and state='completed') then perform app_private.fail('payment_not_confirmed'); end if;
  update app_private.posts set status='published' where id=target and status='pending_review' and app_private.active(author_id);
  if not found then perform app_private.fail('not_found'); end if;
 when 'admin.post.hide','admin.post.reject' then
  target:=(p->>'id')::uuid;
  update app_private.posts set status='hidden' where id=target and status<>'deleted';
  update app_private.operations set state='refund_required',last_error='moderation_rejected',updated_at=now() where post_id=target and kind='publish_video' and state in('completed','charged');
 when 'admin.user.ban' then
  target:=(p->>'id')::uuid;
  if target=p_actor then perform app_private.fail('cannot_ban_self'); end if;
  update app_private.users set state=case when coalesce((p->>'enabled')::boolean,true) then 'banned' else 'active' end where id=target and state in('active','banned');
  delete from app_private.devices where user_id=target;
 when 'admin.courses' then select jsonb_build_object('items',coalesce(jsonb_agg(to_jsonb(q)),'[]')) into result from (select * from app_private.courses order by created_at desc limit 100) q; return result;
 when 'admin.course.save' then
  select * into med from app_private.media where id=(p->>'media_id')::uuid and owner_id=p_actor and purpose='course_video' and status='ready';
  if not found then perform app_private.fail('invalid_media'); end if;
  if p ? 'thumbnail_media_id' then select * into thumb from app_private.media where id=(p->>'thumbnail_media_id')::uuid and owner_id=p_actor and purpose='course_thumbnail' and status='ready'; if not found then perform app_private.fail('invalid_media'); end if; end if;
  target:=coalesce((p->>'id')::uuid,gen_random_uuid());
  insert into app_private.courses(id,title,description,media_id,thumbnail_media_id,duration_seconds,status) values(target,p->>'title',coalesce(p->>'description',''),med.id,thumb.id,(p->>'duration_seconds')::integer,coalesce(p->>'status','draft')) on conflict(id) do update set title=excluded.title,description=excluded.description,media_id=excluded.media_id,thumbnail_media_id=excluded.thumbnail_media_id,duration_seconds=excluded.duration_seconds,status=excluded.status;
  update app_private.media set attached=true where id in(med.id,thumb.id);
 when 'admin.config.update' then
  insert into app_private.config values('public',jsonb_strip_nulls(jsonb_build_object('privacy_url',p->>'privacy_url','terms_url',p->>'terms_url','support_url',p->>'support_url','share_base_url',p->>'share_base_url'))) on conflict(key) do update set value=excluded.value;
 else perform app_private.fail('unknown_action');
 end case;
 insert into app_private.admin_audit(actor_id,action,target) values(p_actor,p_action,coalesce(p->>'id',target::text));
 return jsonb_build_object('updated',true,'id',target);
end $$;

revoke all on function public.app_worker(text,jsonb),public.app_admin(uuid,text,jsonb) from public,anon,authenticated;
grant execute on function public.app_worker(text,jsonb),public.app_admin(uuid,text,jsonb) to service_role;
revoke all on app_private.revoked_subjects from public,anon,authenticated;
grant all on app_private.revoked_subjects to service_role;
alter table app_private.revoked_subjects enable row level security;

-- Broadcast is an invalidation hint only. No message body, sender, media URL, or ID.
create function app_private.notify_message() returns trigger language plpgsql security definer set search_path='' as $$
begin
 perform realtime.send(jsonb_build_object('refresh',true),'messages_changed','conversation:'||new.conversation_id::text,true);
 return new;
end $$;
revoke all on function app_private.notify_message() from public,anon,authenticated;
create trigger message_broadcast after insert on app_private.messages for each row execute function app_private.notify_message();
-- community_user_id is minted only by the configured Edge imported-key signer.
-- Never place the external platform token directly into Realtime.
create function public.app_realtime_member(p_topic text) returns boolean language plpgsql stable security definer set search_path='' as $$
declare a uuid; c uuid;
begin
 a:=nullif(auth.jwt()->>'community_user_id','')::uuid;
 if p_topic !~ '^conversation:[0-9a-f-]{36}$' or not app_private.active(a) then return false; end if;
 c:=substring(p_topic from 14)::uuid;
 if auth.jwt()->>'conversation_id' is distinct from c::text then return false; end if;
 return exists(select 1 from app_private.conversations where id=c and a in(member_low,member_high) and state<>'rejected' and not app_private.blocked(member_low,member_high) and app_private.active(member_low) and app_private.active(member_high));
exception when invalid_text_representation then return false;
end $$;
revoke all on function public.app_realtime_member(text) from public,anon;
grant execute on function public.app_realtime_member(text) to authenticated;
create policy community_broadcast_receive on realtime.messages for select to authenticated using(extension='broadcast' and public.app_realtime_member(realtime.topic()));
-- No INSERT policy: clients cannot forge refresh broadcasts.
commit;
