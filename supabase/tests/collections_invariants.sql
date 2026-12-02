-- This suite alone exercises the new collection query. All fixtures roll back.
begin;
do $$
declare a uuid:=gen_random_uuid(); b uuid:=gen_random_uuid(); c uuid:=gen_random_uuid();
 photo uuid:=gen_random_uuid(); clip uuid:=gen_random_uuid(); hidden uuid:=gen_random_uuid(); r jsonb; denied boolean;
begin
 insert into auth.users(id,email_confirmed_at) values(a,now()),(b,now()),(c,now());
 perform public.app_identity(a::text,'Collector',true);
 perform public.app_identity(b::text,'Author',true);
 perform public.app_identity(c::text,'Other member',true);
 insert into app_private.posts(id,author_id,kind,body,request_id,status) values
 (photo,b,'post','Collection photo',gen_random_uuid(),'published'),
 (clip,b,'video','Collection video',gen_random_uuid(),'published'),
 (hidden,b,'post','Hidden',gen_random_uuid(),'hidden');
 insert into app_private.post_likes(post_id,user_id) values(photo,a),(clip,a),(hidden,a);
 insert into app_private.post_saves(post_id,user_id) values(photo,a),(clip,a),(hidden,a);
 r:=public.app_rpc(a,'feed.list','{"kind":"all","filter":"liked"}');
 if jsonb_array_length(r->'items')<>2 then raise exception 'liked must include both media kinds and exclude hidden'; end if;
 r:=public.app_rpc(a,'feed.list','{"kind":"post","filter":"liked"}');
 if jsonb_array_length(r->'items')<>1 or r->'items'->0->>'id'<>photo::text then raise exception 'photo kind filter failed'; end if;
 r:=public.app_rpc(a,'feed.list','{"kind":"all","filter":"liked","query":"video"}');
 if jsonb_array_length(r->'items')<>1 then raise exception 'liked search failed'; end if;
 r:=public.app_rpc(c,'feed.list',jsonb_build_object('kind','all','filter','liked','user_id',a));
 if jsonb_array_length(r->'items')<>0 then raise exception 'another account collection leaked'; end if;
 denied:=false;
 begin perform public.app_rpc(null,'feed.list','{"filter":"liked"}'); exception when sqlstate 'P0001' then if sqlerrm='unauthorized' then denied:=true; else raise; end if; end;
 if not denied then raise exception 'guest collection access allowed'; end if;
 r:=public.app_rpc(a,'feed.list','{"kind":"all","filter":"liked","cursor":{"seq":0}}');
 if jsonb_array_length(r->'items')<>0 then raise exception 'liked cursor ignored'; end if;
 r:=public.app_rpc(a,'feed.list','{"kind":"all","filter":"saved"}');
 if jsonb_array_length(r->'items')<>2 then raise exception 'saved must include photo and video'; end if;
 insert into app_private.blocks(owner_id,target_id) values(b,a);
 r:=public.app_rpc(a,'feed.list','{"kind":"all","filter":"liked"}');
 if jsonb_array_length(r->'items')<>0 then raise exception 'blocked author visible in liked'; end if;
 delete from app_private.blocks where owner_id=b and target_id=a;
 delete from app_private.post_likes where user_id=a and post_id=photo;
 r:=public.app_rpc(a,'feed.list','{"kind":"all","filter":"liked"}');
 if jsonb_array_length(r->'items')<>1 then raise exception 'removed like persisted in collection'; end if;
end $$;
rollback;
