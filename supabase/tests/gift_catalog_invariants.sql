begin;
do $$
declare ids text[]:=array['rose','cola','star','cake','airplane','gift','rocket','treasure_chest']; n integer;
begin
 for n in 1..8 loop
  if not exists(select 1 from app_private.gift_catalog where id=ids[n] and active and display_order=n and diamonds=case when n<=4 then 50 else 100 end) then raise exception 'prototype gift missing: %',ids[n]; end if;
 end loop;
 if exists(select 1 from app_private.gift_catalog g where g.id in('lotus','sun_salutation','yoga_mat') and g.active and not exists(select 1 from app_private.inventory where gift_id=g.id and quantity>0)) then raise exception 'unused legacy gift remains in catalog'; end if;
end $$;
rollback;
