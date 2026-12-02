-- Real sendable catalog matching the supplied prototype. No wallets or
-- inventory are funded by this migration; existing receipts stay immutable.
alter table app_private.gift_catalog add column display_order integer not null default 100;
insert into app_private.gift_catalog(id,name,diamonds,display_order) values
 ('rose','Rose',50,1),('cola','Cola',50,2),('star','Star',50,3),('cake','Cake',50,4),
 ('airplane','Airplane',100,5),('gift','Gift',100,6),('rocket','Rocket',100,7),('treasure_chest','Treasure Chest',100,8)
on conflict(id) do update set name=excluded.name,diamonds=excluded.diamonds,display_order=excluded.display_order,active=true;
-- Preserve the ability to spend any legacy inventory rather than stranding it.
update app_private.gift_catalog g set active=exists(select 1 from app_private.inventory where gift_id=g.id and quantity>0)
where g.id in('lotus','sun_salutation','yoga_mat');
do $$
declare definition text; before_text text:='order by diamonds,id) from app_private.gift_catalog where active';
begin
 definition:=pg_get_functiondef('public.app_economy(uuid,text,jsonb)'::regprocedure);
 if position(before_text in definition)=0 then raise exception 'gift catalog ordering baseline changed'; end if;
 execute replace(definition,before_text,'order by display_order,diamonds,id) from app_private.gift_catalog where active');
end $$;
