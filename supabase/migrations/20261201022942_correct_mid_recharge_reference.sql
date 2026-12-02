-- Reference quantity only. A real platform-issued Apple SKU is still required.
-- Keep the unregistered tier absent from the purchasable product catalog.
begin;
update app_private.recharge_products
set diamonds=17000
where id='tier_2999' and product_id is null and active=false;
commit;
