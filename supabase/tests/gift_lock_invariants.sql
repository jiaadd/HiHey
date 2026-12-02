-- Deterministic lock-order and sequential race-boundary checks, NOT a concurrent stress test.
begin;
do $$
declare a uuid:='00000000-0000-4000-8000-000000000201'; b uuid:='00000000-0000-4000-8000-000000000202'; pa uuid:=gen_random_uuid(); pb uuid:=gen_random_uuid(); blocked boolean:=false; definition text;
begin
 if app_private.actor_lock_order(a,b) is distinct from app_private.actor_lock_order(b,a) or app_private.actor_lock_order(a,b) is distinct from array[a,b] then raise exception 'opposite gift directions acquire actor locks in different order'; end if;
 if app_private.actor_lock_order(a,a) is distinct from array[a] then raise exception 'actor lock list did not remove duplicate'; end if;
 -- Guard the actual production call site: pair lock acquisition precedes every row lock.
 definition:=pg_get_functiondef('public.app_economy(uuid,text,jsonb)'::regprocedure);
 if position('actor_lock_order' in definition)=0 or position('actor_lock_order' in definition)>position('for share' in definition) then raise exception 'gift pair locking moved behind a row lock'; end if;
 insert into auth.users(id,email_confirmed_at) values(a,now()),(b,now());
 perform public.app_identity(a::text,'Lock A',true);
 perform public.app_identity(b::text,'Lock B',true);
 insert into app_private.posts(id,author_id,kind,status,request_id) values(pa,a,'video','published',gen_random_uuid()),(pb,b,'video','published',gen_random_uuid());
 perform public.app_economy(a,'gifts.send',jsonb_build_object('post_id',pb,'gift_id','rose','payment_source','diamonds','max_diamonds',50,'request_id',gen_random_uuid()));
 perform public.app_economy(b,'gifts.send',jsonb_build_object('post_id',pa,'gift_id','rose','payment_source','diamonds','max_diamonds',50,'request_id',gen_random_uuid()));
 if (public.app_economy(a,'wallet.get','{}')->>'balance')::bigint is distinct from 50::bigint or (public.app_economy(b,'wallet.get','{}')->>'balance')::bigint is distinct from 50::bigint then raise exception 'opposite-direction gifts did not debit each sender once'; end if;
 perform public.app_rpc(b,'account.delete.prepare',jsonb_build_object('request_id',gen_random_uuid()));
 begin perform public.app_economy(a,'gifts.send',jsonb_build_object('post_id',pb,'gift_id','rose','payment_source','diamonds','max_diamonds',50,'request_id',gen_random_uuid())); exception when sqlstate 'P0001' then blocked:=true; end;
 if not blocked or (public.app_economy(a,'wallet.get','{}')->>'balance')::bigint is distinct from 50::bigint or (select count(*) from app_private.gift_receipts where sender_id=a)<>1 then raise exception 'gift to deleting recipient mutated money or receipt'; end if;
end $$;
rollback;
