-- Run against an isolated local Supabase database after migrations, never production.
-- Every fixture is rolled back. Any failed assertion aborts this transaction.
begin;
do $$
declare a uuid; b uuid; c uuid; conversation uuid; first_message jsonb; duplicate_message jsonb; blocked boolean := false; media jsonb; publication jsonb; charged jsonb; receipt jsonb; deletion jsonb;
begin
  if has_function_privilege('anon','public.app_rpc(uuid,text,jsonb)','execute') then raise exception 'anon may execute app_rpc'; end if;
  if has_function_privilege('authenticated','public.app_rpc(uuid,text,jsonb)','execute') then raise exception 'authenticated may execute app_rpc'; end if;
  insert into auth.users(id,email_confirmed_at) values('00000000-0000-4000-8000-000000000001',now()),('00000000-0000-4000-8000-000000000002',now()),('00000000-0000-4000-8000-000000000003',now());
  a := (public.app_identity('00000000-0000-4000-8000-000000000001','A',true)->>'id')::uuid;
  b := (public.app_identity('00000000-0000-4000-8000-000000000002','B',true)->>'id')::uuid;
  c := (public.app_identity('00000000-0000-4000-8000-000000000003','C',true)->>'id')::uuid;
  conversation := (public.app_rpc(a,'conversations.open',jsonb_build_object('peer_id',b))->>'id')::uuid;
  if (public.app_rpc(b,'conversations.open',jsonb_build_object('peer_id',a))->>'id')::uuid <> conversation then raise exception 'pair is not unique'; end if;
  first_message := public.app_rpc(a,'messages.send',jsonb_build_object('conversation_id',conversation,'client_id','00000000-0000-4000-8000-000000000001','kind','text','body','Hello'));
  duplicate_message := public.app_rpc(a,'messages.send',jsonb_build_object('conversation_id',conversation,'client_id','00000000-0000-4000-8000-000000000001','kind','text','body','Hello'));
  if first_message->>'id' <> duplicate_message->>'id' then raise exception 'send is not idempotent'; end if;
  begin perform public.app_rpc(a,'messages.send',jsonb_build_object('conversation_id',conversation,'client_id',gen_random_uuid(),'kind','text','body','Second intro')); exception when sqlstate 'P0001' then blocked := true; end;
  if not blocked then raise exception 'second intro allowed'; end if;
  blocked := false;
  begin perform public.app_rpc(c,'messages.list',jsonb_build_object('conversation_id',conversation)); exception when sqlstate 'P0001' then blocked := true; end;
  if not blocked then raise exception 'nonmember history allowed'; end if;
  perform public.app_rpc(b,'conversations.respond',jsonb_build_object('id',conversation,'accept',true));
  media:=public.app_rpc(a,'media.prepare',jsonb_build_object('purpose','chat_image','content_type','image/jpeg','byte_count',100,'conversation_id',conversation));
  perform public.app_rpc(a,'media.complete',jsonb_build_object('id',media->>'id','verified_bytes',100,'verified_type','image/jpeg'));
  perform public.app_rpc(a,'messages.send',jsonb_build_object('conversation_id',conversation,'client_id',gen_random_uuid(),'kind','image','media_id',media->>'id'));
  blocked:=false;
  begin perform public.app_rpc(null,'media.access',jsonb_build_object('id',media->>'id')); exception when sqlstate 'P0001' then blocked:=true; end;
  if not blocked then raise exception 'guest private attachment authorized'; end if;
  blocked:=false;
  begin perform public.app_rpc(c,'media.access',jsonb_build_object('id',media->>'id')); exception when sqlstate 'P0001' then blocked:=true; end;
  if not blocked then raise exception 'nonmember private attachment authorized'; end if;
  perform public.app_rpc(b,'media.access',jsonb_build_object('id',media->>'id'));
  perform public.app_rpc(b,'conversations.delete',jsonb_build_object('id',conversation));
  blocked:=false;
  begin perform public.app_rpc(b,'media.access',jsonb_build_object('id',media->>'id')); exception when sqlstate 'P0001' then blocked:=true; end;
  if not blocked then raise exception 'attachment accessible after own history deletion'; end if;
  perform public.app_rpc(a,'media.access',jsonb_build_object('id',media->>'id'));
  perform public.app_rpc(b,'messages.read',jsonb_build_object('conversation_id',conversation,'message_id',(first_message->>'id')::bigint));
  perform public.app_rpc(a,'relations.block',jsonb_build_object('user_id',b,'enabled',true));
  blocked := false;
  begin perform public.app_rpc(b,'messages.send',jsonb_build_object('conversation_id',conversation,'client_id',gen_random_uuid(),'kind','text','body','Blocked')); exception when sqlstate 'P0001' then blocked := true; end;
  if not blocked then raise exception 'blocked send allowed'; end if;
  perform public.app_rpc(a,'relations.block',jsonb_build_object('user_id',b,'enabled',false));

  -- A service-validated video upload still must be charged, then moderated.
  media:=public.app_rpc(a,'media.prepare',jsonb_build_object('purpose','video','content_type','video/mp4','byte_count',100));
  perform public.app_rpc(a,'media.complete',jsonb_build_object('id',media->>'id','verified_bytes',100,'verified_type','video/mp4','duration_seconds',12,'width',1080,'height',1920));
  publication:=public.app_rpc(a,'posts.publish.prepare',jsonb_build_object('kind','video','body','Test only','media_ids',jsonb_build_array(media->>'id'),'request_id',gen_random_uuid()));
  if publication->>'operation_id' is null then raise exception 'missing publication coordination operation'; end if;
  charged:=publication;
  if charged->>'status'<>'pending_review' then raise exception 'charged video bypassed moderation'; end if;
  blocked:=false;
  begin perform public.app_rpc(null,'posts.get',jsonb_build_object('id',charged->>'id')); exception when sqlstate 'P0001' then blocked:=true; end;
  if not blocked then raise exception 'guest saw unapproved video'; end if;
  update app_private.users set is_admin=true where id=b;
  perform public.app_admin(b,'admin.post.approve',jsonb_build_object('id',charged->>'id'));
  perform public.app_rpc(null,'posts.get',jsonb_build_object('id',charged->>'id'));

  receipt:=public.app_economy(b,'gifts.send',jsonb_build_object('post_id',charged->>'id','gift_id','rose','payment_source','diamonds','max_diamonds',50,'request_id',gen_random_uuid()));
  if jsonb_array_length(public.app_gifts(a,'received','{}')->'items')<>1 then raise exception 'local gift was not exhibited'; end if;
  perform public.app_admin(b,'admin.post.reject',jsonb_build_object('id',charged->>'id'));
  if public.app_worker('operation.get',jsonb_build_object('id',publication->>'operation_id'))->>'state'<>'refunded' then raise exception 'rejection did not refund locally'; end if;
  perform public.app_worker('operation.state',jsonb_build_object('id',publication->>'operation_id','state','failed'));
  if public.app_worker('operation.get',jsonb_build_object('id',publication->>'operation_id'))->>'state'<>'refunded' then raise exception 'stale response discarded terminal refund'; end if;
  perform public.app_rpc(a,'devices.register',jsonb_build_object('token',repeat('0',64),'environment','sandbox'));
  perform public.app_rpc(b,'devices.unregister',jsonb_build_object('token',repeat('0',64),'environment','sandbox'));
  if not exists(select 1 from app_private.devices where user_id=a and token=repeat('0',64)) then raise exception 'another user unregistered a device'; end if;

  deletion:=public.app_rpc(c,'account.delete.prepare',jsonb_build_object('request_id',gen_random_uuid()));
  if public.app_rpc(c,'account.delete.prepare',jsonb_build_object('request_id',gen_random_uuid()))->>'operation_id'<>deletion->>'operation_id' then raise exception 'account deletion did not reuse durable operation'; end if;
end $$;
rollback;
