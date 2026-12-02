-- HiHey / izhhhoaxcbgzvtrdzbhw. Manual, repeatable catalog-only operation.
-- User authorized generated IDs on 2026-12-02; no platform/Apple registration
-- is performed by this script. Runtime Apple verification remains mandatory.
-- Original seven rows must match the recorded baseline before any write.
begin;
lock table app_private.recharge_products in share row exclusive mode;
do $catalog$
declare baseline jsonb; proposal record;
begin
  select jsonb_agg(to_jsonb(p) order by p.usd) into baseline
  from app_private.recharge_products p
  where p.id in ('tier_099','tier_199','tier_499','tier_999','tier_1999','tier_4999','tier_9999');
  if baseline is distinct from '[{"id":"tier_099","product_id":"olmadivjathvlxvk","diamonds":400,"usd":0.99,"active":true},{"id":"tier_199","product_id":"haafuknpqfhzwgfx","diamonds":800,"usd":1.99,"active":true},{"id":"tier_499","product_id":"htpgpussncayyktu","diamonds":2450,"usd":4.99,"active":true},{"id":"tier_999","product_id":"pmmcyrvdfibcxwvw","diamonds":5150,"usd":9.99,"active":true},{"id":"tier_1999","product_id":"uezmejyciilxoqgu","diamonds":10800,"usd":19.99,"active":true},{"id":"tier_4999","product_id":"ddzhwlkqljhqenqn","diamonds":29400,"usd":49.99,"active":true},{"id":"tier_9999","product_id":"pxjdtdjxwnsggvnw","diamonds":63700,"usd":99.99,"active":true}]'::jsonb then
    raise exception 'Original seven recharge tiers differ from the expected baseline; no changes applied';
  end if;
  for proposal in select * from (values
    ('tier_2999','tileymwyagilxoqz',17000::bigint,29.99::numeric),
    ('tier_7999','tqeikkhrrowuosmb',48800::bigint,79.99::numeric)
  ) as additions(id,product_id,diamonds,usd) loop
    if exists(select 1 from app_private.recharge_products p where p.id=proposal.id
      and (p.diamonds<>proposal.diamonds or p.usd<>proposal.usd
        or (p.product_id is not null and p.product_id<>proposal.product_id))) then
      raise exception 'Recharge tier % has conflicting configuration; no changes applied', proposal.id;
    end if;
  end loop;
  insert into app_private.recharge_products(id,product_id,diamonds,usd,active) values
    ('tier_2999','tileymwyagilxoqz',17000,29.99,true),
    ('tier_7999','tqeikkhrrowuosmb',48800,79.99,true)
  on conflict(id) do update set product_id=excluded.product_id, diamonds=excluded.diamonds,
    usd=excluded.usd, active=excluded.active;
end;
$catalog$;
commit;
select id,product_id,diamonds,usd,active from app_private.recharge_products order by usd;
