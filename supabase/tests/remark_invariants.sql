-- Isolated local database only. Roll back all fixtures and mutations.
-- A remark belongs to the viewing member, never to the peer's public profile.
begin;
do $$
declare
 a uuid := '10000000-0000-4000-8000-000000000001';
 b uuid := '10000000-0000-4000-8000-000000000002';
 outsider uuid := '10000000-0000-4000-8000-000000000003';
 conversation uuid; response jsonb; peer_view jsonb; item jsonb;
 previous_updated timestamptz; message_count bigint; outbox_count bigint;
 denied boolean;
begin
 insert into auth.users(id,email_confirmed_at) values(a,now()),(b,now()),(outsider,now());
 perform public.app_identity(a::text,'Alice',true);
 perform public.app_identity(b::text,'Bob',true);
 perform public.app_identity(outsider::text,'Outside',true);
 conversation := (public.app_rpc(a,'conversations.open',jsonb_build_object('peer_id',b))->>'id')::uuid;
 perform public.app_rpc(b,'conversations.respond',jsonb_build_object('id',conversation,'accept',true));
 select updated_at into previous_updated from app_private.conversations where id=conversation;
 select count(*) into message_count from app_private.messages;
 select count(*) into outbox_count from app_private.push_outbox;

 response := public.app_rpc(a,'conversations.remark',jsonb_build_object('id',conversation,'remark','  Yoga friend  '));
 if response->>'remark' is distinct from 'Yoga friend' then raise exception 'own remark was not saved and trimmed'; end if;
 if response->'peer'->>'display_name' is distinct from 'Bob' then raise exception 'remark replaced the peer public name'; end if;
 peer_view := public.app_rpc(b,'conversations.get',jsonb_build_object('id',conversation));
 if peer_view->>'remark' is distinct from '' then raise exception 'remark leaked to the peer'; end if;
 response := public.app_rpc(b,'conversations.remark',jsonb_build_object('id',conversation,'remark','Practice partner'));
 if response->>'remark' is distinct from 'Practice partner' then raise exception 'peer cannot save own independent remark'; end if;
 response := public.app_rpc(a,'conversations.get',jsonb_build_object('id',conversation));
 if response->>'remark' is distinct from 'Yoga friend' then raise exception 'peer overwrote the other member remark'; end if;
 response := public.app_rpc(a,'conversations.list','{}');
 item := response->'items'->0;
 if item->>'remark' is distinct from 'Yoga friend' then raise exception 'own conversation list did not retain remark'; end if;
 response := public.app_rpc(a,'profile.get',jsonb_build_object('id',b));
 if response->>'display_name' is distinct from 'Bob' or response ? 'remark' then raise exception 'private remark altered public profile'; end if;

 -- Unicode is counted as code points, not UTF-8 bytes; whitespace clears.
 response := public.app_rpc(a,'conversations.remark',jsonb_build_object('id',conversation,'remark',repeat('🧘',40)));
 if response->>'remark' is distinct from repeat('🧘',40) then raise exception '40 Unicode characters rejected or truncated'; end if;
 response := public.app_rpc(a,'conversations.remark',jsonb_build_object('id',conversation,'remark',E' \t\n '));
 if response->>'remark' is distinct from '' then raise exception 'blank remark did not clear'; end if;
 if (select updated_at from app_private.conversations where id=conversation) is distinct from previous_updated then raise exception 'remark changed shared conversation sort order'; end if;
 if (select count(*) from app_private.messages) <> message_count or (select count(*) from app_private.push_outbox) <> outbox_count then raise exception 'private remark notified the peer'; end if;

 denied := false;
 begin perform public.app_rpc(a,'conversations.remark',jsonb_build_object('id',conversation,'remark',repeat('🧘',41)));
 exception when sqlstate 'P0001' then if sqlerrm <> 'invalid_request' then raise; end if; denied := true; end;
 if not denied then raise exception 'overlong remark accepted'; end if;
 for item in select jsonb_build_object('id',conversation,'remark',x.value) from jsonb_array_elements('[null,2,{},[]]'::jsonb) x loop
  denied := false;
  begin perform public.app_rpc(a,'conversations.remark',item);
  exception when sqlstate 'P0001' then if sqlerrm <> 'invalid_request' then raise; end if; denied := true; end;
  if not denied then raise exception 'non-string remark accepted'; end if;
 end loop;
 denied := false;
 begin perform public.app_rpc(a,'conversations.remark',jsonb_build_object('id',conversation));
 exception when sqlstate 'P0001' then if sqlerrm <> 'invalid_request' then raise; end if; denied := true; end;
 if not denied then raise exception 'missing remark accepted'; end if;
 denied := false;
 begin perform public.app_rpc(outsider,'conversations.remark',jsonb_build_object('id',conversation,'remark','Stolen'));
 exception when sqlstate 'P0001' then if sqlerrm <> 'conversation_unavailable' then raise; end if; denied := true; end;
 if not denied then raise exception 'outsider changed a remark'; end if;
 denied := false;
 begin perform public.app_rpc(null,'conversations.remark',jsonb_build_object('id',conversation,'remark','Guest'));
 exception when sqlstate 'P0001' then if sqlerrm <> 'unauthorized' then raise; end if; denied := true; end;
 if not denied then raise exception 'guest changed a remark'; end if;

 perform public.app_rpc(a,'relations.block',jsonb_build_object('user_id',b,'enabled',true));
 denied := false;
 begin perform public.app_rpc(b,'conversations.remark',jsonb_build_object('id',conversation,'remark','Blocked'));
 exception when sqlstate 'P0001' then if sqlerrm <> 'conversation_unavailable' then raise; end if; denied := true; end;
 if not denied then raise exception 'blocked member changed a remark'; end if;
 perform public.app_rpc(a,'relations.block',jsonb_build_object('user_id',b,'enabled',false));
 update app_private.users set state='banned' where id=b;
 denied := false;
 begin perform public.app_rpc(a,'conversations.remark',jsonb_build_object('id',conversation,'remark','Unavailable peer'));
 exception when sqlstate 'P0001' then if sqlerrm <> 'conversation_unavailable' then raise; end if; denied := true; end;
 if not denied then raise exception 'remark allowed for an unavailable peer'; end if;
 denied := false;
 begin perform public.app_rpc(b,'conversations.remark',jsonb_build_object('id',conversation,'remark','Unavailable actor'));
 exception when sqlstate 'P0001' then if sqlerrm <> 'unauthorized' then raise; end if; denied := true; end;
 if not denied then raise exception 'unavailable actor changed a remark'; end if;

 -- The existing durable deletion worker must erase this new user-owned data.
 update app_private.users set state='active' where id=b;
 perform public.app_rpc(a,'conversations.remark',jsonb_build_object('id',conversation,'remark','My private label'));
 response:=public.app_rpc(a,'account.delete.prepare',jsonb_build_object('request_id',gen_random_uuid()));
 perform public.app_worker('operation.state',jsonb_build_object('id',response->>'operation_id','state','charged'));
 perform public.app_worker('account.finish',jsonb_build_object('id',response->>'operation_id'));
 if exists(select 1 from app_private.conversation_members where user_id=a and remark<>'') then raise exception 'deleted account retained its private remarks'; end if;
 if (select remark from app_private.conversation_members where conversation_id=conversation and user_id=b) is distinct from 'Practice partner' then raise exception 'account deletion changed the surviving member private remark'; end if;

 if has_function_privilege('anon','public.app_rpc(uuid,text,jsonb)','execute') or has_function_privilege('authenticated','public.app_rpc(uuid,text,jsonb)','execute') then raise exception 'client role can call privileged remark RPC'; end if;
 if has_column_privilege('anon','app_private.conversation_members','remark','select') or has_column_privilege('authenticated','app_private.conversation_members','remark','update') then raise exception 'client role can directly access remarks'; end if;
 if not (select relrowsecurity from pg_class where oid='app_private.conversation_members'::regclass) then raise exception 'member table RLS was disabled'; end if;
end $$;
rollback;
