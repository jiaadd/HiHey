-- Private per-account liked collection; retain the existing feed API contract.
begin;
create index likes_user on app_private.post_likes(user_id,post_id);
alter function public.app_rpc(uuid,text,jsonb) set schema app_private;
alter function app_private.app_rpc(uuid,text,jsonb) rename to rpc_before_collections;
create function public.app_rpc(p_actor uuid,p_action text,p_payload jsonb default '{}')
returns jsonb language plpgsql security invoker set search_path='' as $$
declare p jsonb:=coalesce(p_payload,'{}'); selected_kind text; search_query text; lastseq bigint; result jsonb;
begin
 if p_action='feed.list' and p->>'filter'='liked' then
  if not app_private.active(p_actor) then perform app_private.fail('unauthorized'); end if;
  selected_kind:=coalesce(p->>'kind','all'); search_query:=left(coalesce(p->>'query',''),200);
  if selected_kind not in('post','video','all') then perform app_private.fail('invalid_request'); end if;
  lastseq:=coalesce((p->'cursor'->>'seq')::bigint,9223372036854775807);
  with page as (
   select po.id,po.seq from app_private.post_likes li
   join app_private.posts po on po.id=li.post_id
   where li.user_id=p_actor and app_private.visible_post(po.id,p_actor)
    and (selected_kind='all' or po.kind=selected_kind)
    and (search_query='' or po.body ilike '%'||search_query||'%')
    and (not(p ? 'author_id') or po.author_id=(p->>'author_id')::uuid)
    and po.seq<lastseq
   order by po.seq desc limit 25
  )
  select jsonb_build_object('items',coalesce(jsonb_agg(app_private.post_json(id,p_actor) order by seq desc),'[]'),
   'next_cursor',case when count(*)=25 then jsonb_build_object('seq',min(seq),'score',0) else null end)
  into result from page;
  return result;
 end if;
 return app_private.rpc_before_collections(p_actor,p_action,p);
end $$;
revoke all on function public.app_rpc(uuid,text,jsonb),app_private.rpc_before_collections(uuid,text,jsonb) from public,anon,authenticated;
grant execute on function public.app_rpc(uuid,text,jsonb),app_private.rpc_before_collections(uuid,text,jsonb) to service_role;
commit;
