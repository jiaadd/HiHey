-- The payer must not reach Apple's sheet until both verification and ledger
-- configuration agree. This service-only summary contains no credential.
do $$
declare definition text; before_text text;
begin
 definition:=pg_get_functiondef('public.app_economy(uuid,text,jsonb)'::regprocedure);
 before_text:='jsonb_build_object(''balance'',coalesce(total,0),''app_account_token'',a)';
 if position(before_text in definition)=0 then raise exception 'wallet readiness baseline changed'; end if;
 execute replace(definition,before_text,'jsonb_build_object(''balance'',coalesce(total,0),''app_account_token'',a,''iap_configuration'',coalesce((select jsonb_build_object(''bundle_id'',value->>''bundle_id'',''environment'',value->>''environment'') from app_private.config where key=''iap''),''{}''::jsonb))');
end $$;
