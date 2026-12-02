begin;
create function public.app_gift_pending() returns jsonb language sql security invoker set search_path='' as $$
 select jsonb_build_object('items',coalesce(jsonb_agg(to_jsonb(q)),'[]')) from (select id,sender_id,sender_subject,recipient_subject,post_id,gift_id,state from app_private.gift_receipts where state='pending' or (state='succeeded' and updated_at<now()-interval '5 minutes') order by case when state='pending' then 0 else 1 end,updated_at limit 25) q;
$$;
revoke all on function public.app_gift_pending() from public,anon,authenticated;
grant execute on function public.app_gift_pending() to service_role;
commit;
