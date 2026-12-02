-- Real application functions, ephemeral local database; fixtures rolled back.
begin;
do $$
declare a uuid:='21000000-0000-4000-8000-000000000001'; b uuid:='21000000-0000-4000-8000-000000000002'; r jsonb; failed boolean;
begin
 insert into auth.users(id,email_confirmed_at) values(a,now()),(b,now());
 r:=public.app_identity(a::text,'Yoga member',true);
 if (r->>'profile_completed')::boolean is distinct from false then raise exception 'new identity must require onboarding'; end if;
 r:=public.app_rpc(a,'profile.self','{}');
 if (r->>'profile_completed')::boolean is distinct from false then raise exception 'onboarding must survive session reload'; end if;
 failed:=false;
 begin perform public.app_rpc(a,'profile.update','{"display_name":"   ","complete_profile":true}'); exception when others then if sqlerrm='invalid_profile' then failed:=true; else raise; end if; end;
 if not failed then raise exception 'blank name cannot complete profile'; end if;
 failed:=false;
 begin perform public.app_rpc(a,'profile.update','{"display_name":"Flow","complete_profile":"true"}'); exception when others then if sqlerrm='invalid_profile' then failed:=true; else raise; end if; end;
 if not failed then raise exception 'completion flag requires boolean'; end if;
 r:=public.app_rpc(a,'profile.update','{"display_name":"  Morning Flow  ","bio":"A daily practice.","complete_profile":true}');
 if r->>'display_name'<>'Morning Flow' or (r->>'profile_completed')::boolean is distinct from true then raise exception 'profile completion not saved atomically'; end if;
 r:=public.app_identity(a::text,'Yoga member',true);
 if (r->>'profile_completed')::boolean is distinct from true then raise exception 'relogin must retain completion'; end if;
 r:=public.app_rpc(a,'profile.update','{"bio":"Updated bio"}');
 if (r->>'profile_completed')::boolean is distinct from true then raise exception 'ordinary edits must preserve completion'; end if;
 perform public.app_identity(b::text,'Yoga member',true);
 r:=public.app_rpc(b,'profile.get',jsonb_build_object('id',a));
 if r ? 'profile_completed' then raise exception 'private onboarding status leaked'; end if;
 r:=public.app_rpc(b,'profile.self','{}');
 if (r->>'profile_completed')::boolean is distinct from false then raise exception 'one account completed another'; end if;
end $$;
rollback;
