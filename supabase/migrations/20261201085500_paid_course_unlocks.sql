-- Permanent one-time diamond unlocks. Every previously published course stays free.
begin;
alter table app_private.courses add column price_diamonds bigint not null default 0
 check(price_diamonds between 0 and 9007199254740991);
create index courses_media_access on app_private.courses(media_id) where media_id is not null;
create index courses_thumbnail_access on app_private.courses(thumbnail_media_id) where thumbnail_media_id is not null;
alter table app_private.wallet_ledger drop constraint wallet_ledger_kind_check;
alter table app_private.wallet_ledger add constraint wallet_ledger_kind_check
 check(kind in('registration','purchase','checkin','publish_video','publication_refund','gift','gift_purchase','course_unlock'));
create table app_private.course_unlocks (
 id uuid primary key default gen_random_uuid(),
 user_id uuid not null references app_private.users(id) on delete cascade,
 course_id uuid not null references app_private.courses(id),
 request_id uuid not null,
 max_diamonds bigint not null check(max_diamonds between 0 and 9007199254740991),
 diamonds bigint not null check(diamonds>0 and diamonds<=max_diamonds),
 created_at timestamptz not null default now(),
 unique(user_id,course_id),unique(user_id,request_id)
);
alter table app_private.course_unlocks enable row level security;
revoke all on app_private.course_unlocks from public,anon,authenticated;
grant all on app_private.course_unlocks to service_role;

create function app_private.course_json(target uuid,actor uuid)
returns jsonb language sql stable security invoker set search_path='' as $$
 select jsonb_strip_nulls(jsonb_build_object(
  'id',co.id,'title',co.title,'description',co.description,'duration_seconds',co.duration_seconds,
  'thumbnail_media_id',co.thumbnail_media_id,'price_diamonds',co.price_diamonds,
  'is_unlocked',co.price_diamonds=0 or owned.id is not null,'unlocked_at',owned.created_at,
  'media_id',case when co.price_diamonds=0 or owned.id is not null then co.media_id else null end,
  'progress_seconds',case when co.price_diamonds=0 or owned.id is not null then coalesce(cp.seconds,0) else 0 end,
  'completed',case when co.price_diamonds=0 or owned.id is not null then coalesce(cp.completed,false) else false end))
 from app_private.courses co
 left join app_private.course_unlocks owned on owned.course_id=co.id and owned.user_id=actor
 left join app_private.course_progress cp on cp.course_id=co.id and cp.user_id=actor
 where co.id=target;
$$;

-- Soft deletion keeps an anonymized user row, so an FK cascade alone is insufficient.
-- The financial ledger remains available for reconciliation under the existing policy.
create function app_private.erase_course_unlocks_on_deletion()
returns trigger language plpgsql security invoker set search_path='' as $$
begin
 delete from app_private.course_unlocks where user_id=new.id;
 return new;
end $$;
create trigger erase_course_unlocks_on_deletion after update of state on app_private.users
for each row when(new.state='deleted' and old.state is distinct from new.state)
execute function app_private.erase_course_unlocks_on_deletion();

alter function public.app_rpc(uuid,text,jsonb) set schema app_private;
alter function app_private.app_rpc(uuid,text,jsonb) rename to rpc_before_paid_courses;
create function public.app_rpc(p_actor uuid,p_action text,p_payload jsonb default '{}')
returns jsonb language plpgsql security invoker set search_path='' as $$
declare
 p jsonb:=coalesce(p_payload,'{}'); a uuid:=p_actor; target uuid; rid uuid; ceiling bigint;
 course app_private.courses; owned app_private.course_unlocks; asset app_private.media;
 total bigint; charged bigint:=0; result jsonb;
begin
 if p_action not in('courses.list','courses.get','courses.progress','courses.unlock','media.access') then
  return app_private.rpc_before_paid_courses(a,p_action,p);
 end if;
 if jsonb_typeof(p) is distinct from 'object' then perform app_private.fail('invalid_request'); end if;
 if a is not null then
  -- Shared with the wallet, account erasure, check-in and other actor mutations.
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended('actor:'||a::text,0));
  perform 1 from app_private.users where id=a and state='active' for share;
  if not found then perform app_private.fail('account_unavailable'); end if;
 elsif p_action in('courses.progress','courses.unlock') then perform app_private.fail('unauthorized');
 end if;
 if p_action='media.access' then
  -- Intercept course video independently of course.get/list: guessing a known
  -- media UUID must not reach the former blanket published-course permission.
  select * into asset from app_private.media where id=(p->>'id')::uuid and purpose='course_video';
  if not found then return app_private.rpc_before_paid_courses(a,p_action,p); end if;
  if asset.status<>'ready' or not app_private.active(asset.owner_id) then perform app_private.fail('not_found'); end if;
  if a is not null and (asset.owner_id=a or exists(select 1 from app_private.users where id=a and is_admin)) then
   return jsonb_build_object('path',asset.path,'content_type',asset.content_type,'expires_in',300);
  end if;
  if not exists(select 1 from app_private.courses where media_id=asset.id and status='published') then perform app_private.fail('not_found'); end if;
  if not exists(select 1 from app_private.courses co where co.media_id=asset.id and co.status='published'
   and (co.price_diamonds=0 or exists(select 1 from app_private.course_unlocks u where u.course_id=co.id and u.user_id=a))) then
   perform app_private.fail('course_locked');
  end if;
  return jsonb_build_object('path',asset.path,'content_type',asset.content_type,'expires_in',
   (select least(max(duration_seconds),7200)+300 from app_private.courses where media_id=asset.id and status='published'));
 end if;
 if p_action='courses.list' then
  with page as (
   select co.id from app_private.courses co where co.status='published'
    and (not(p ? 'query') or co.title ilike '%'||left(p->>'query',200)||'%')
    and (not(p ? 'cursor') or co.id>(p->>'cursor')::uuid)
   order by co.id limit 25
  ) select jsonb_build_object('items',coalesce(jsonb_agg(app_private.course_json(id,a) order by id),'[]'),
    'next_cursor',case when count(*)=25 then (select id::text from page order by id desc limit 1) else null end)
   into result from page;
  return result;
 end if;
 target:=(p->>'id')::uuid;
 if target is null then perform app_private.fail('invalid_request'); end if;
 -- A price/status edit takes FOR UPDATE in the editor and cannot interleave
 -- between the displayed ceiling check, debit and entitlement insertion.
 select * into course from app_private.courses where id=target and status='published' for share;
 if not found then perform app_private.fail('not_found'); end if;
 if p_action='courses.get' then return app_private.course_json(target,a); end if;
 if p_action='courses.unlock' then
  if jsonb_typeof(p->'request_id') is distinct from 'string' or p->>'request_id'='' then perform app_private.fail('invalid_request'); end if;
  rid:=(p->>'request_id')::uuid;
  if jsonb_typeof(p->'max_diamonds') is distinct from 'number' or p->>'max_diamonds' !~ '^[0-9]{1,16}$' then perform app_private.fail('invalid_request'); end if;
  ceiling:=(p->>'max_diamonds')::bigint;
  if ceiling>9007199254740991 then perform app_private.fail('invalid_request'); end if;
  select balance into total from app_private.wallets where user_id=a;
  total:=coalesce(total,0);
  select * into owned from app_private.course_unlocks where user_id=a and request_id=rid;
  if found then
   if owned.course_id<>target or owned.max_diamonds<>ceiling then perform app_private.fail('idempotency_conflict'); end if;
  else
   select * into owned from app_private.course_unlocks where user_id=a and course_id=target;
  end if;
  if owned.id is null and course.price_diamonds>0 then
   if course.price_diamonds>ceiling then perform app_private.fail('price_changed'); end if;
   if not exists(select 1 from app_private.media where id=course.media_id and purpose='course_video' and status='ready' and app_private.active(owner_id)) then
    perform app_private.fail('not_found');
   end if;
   -- Both changes live in this one database transaction. Any failure rolls back
   -- both. Unique actor/course and actor/request constraints defend the receipt.
   total:=app_private.wallet_change(a,-course.price_diamonds,'course_unlock','course-unlock:'||target::text);
   insert into app_private.course_unlocks(user_id,course_id,request_id,max_diamonds,diamonds)
    values(a,target,rid,ceiling,course.price_diamonds) returning * into owned;
   charged:=course.price_diamonds;
  end if;
  return jsonb_strip_nulls(jsonb_build_object('id',target,'unlocked',true,'charged_diamonds',charged,'balance',total,
   'price_diamonds',course.price_diamonds,'unlock_id',owned.id,'unlocked_at',owned.created_at));
 end if;
 if course.price_diamonds>0 and not exists(select 1 from app_private.course_unlocks where user_id=a and course_id=target) then perform app_private.fail('course_locked'); end if;
 if jsonb_typeof(p->'seconds') is distinct from 'number' or p->>'seconds' !~ '^[0-9]{1,10}$'
  or (p ? 'completed' and jsonb_typeof(p->'completed') is distinct from 'boolean') then perform app_private.fail('invalid_request'); end if;
 insert into app_private.course_progress(course_id,user_id,seconds,completed)
  values(target,a,least((p->>'seconds')::bigint,course.duration_seconds)::integer,coalesce((p->>'completed')::boolean,false))
  on conflict(course_id,user_id) do update set seconds=greatest(app_private.course_progress.seconds,excluded.seconds),
   completed=app_private.course_progress.completed or excluded.completed,updated_at=now();
 return jsonb_build_object('saved',true);
exception when invalid_text_representation or numeric_value_out_of_range then
 perform app_private.fail('invalid_request');
 return null;
end $$;

alter function public.app_admin(uuid,text,jsonb) set schema app_private;
alter function app_private.app_admin(uuid,text,jsonb) rename to admin_before_paid_courses;
create function public.app_admin(p_actor uuid,p_action text,p_payload jsonb default '{}')
returns jsonb language plpgsql security invoker set search_path='' as $$
declare p jsonb:=coalesce(p_payload,'{}'); target uuid; cost bigint; result jsonb;
begin
 if p_action<>'admin.course.save' then return app_private.admin_before_paid_courses(p_actor,p_action,p); end if;
 if p_actor is null then perform app_private.fail('forbidden'); end if;
 perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended('actor:'||p_actor::text,0));
 perform 1 from app_private.users where id=p_actor and state='active' and is_admin for share;
 if not found then perform app_private.fail('forbidden'); end if;
 if jsonb_typeof(p) is distinct from 'object' then perform app_private.fail('invalid_request'); end if;
 target:=coalesce((p->>'id')::uuid,gen_random_uuid());
 select price_diamonds into cost from app_private.courses where id=target for update;
 cost:=coalesce(cost,0);
 if p ? 'price_diamonds' then
  if jsonb_typeof(p->'price_diamonds') is distinct from 'number' or p->>'price_diamonds' !~ '^[0-9]{1,16}$' then perform app_private.fail('invalid_request'); end if;
  cost:=(p->>'price_diamonds')::bigint;
  if cost>9007199254740991 then perform app_private.fail('invalid_request'); end if;
 end if;
 result:=app_private.admin_before_paid_courses(p_actor,p_action,(p-'price_diamonds')||jsonb_build_object('id',target));
 update app_private.courses set price_diamonds=cost where id=target;
 return result||jsonb_build_object('price_diamonds',cost);
exception when invalid_text_representation or numeric_value_out_of_range then
 perform app_private.fail('invalid_request');
 return null;
end $$;

revoke all on function public.app_rpc(uuid,text,jsonb),public.app_admin(uuid,text,jsonb),
 app_private.rpc_before_paid_courses(uuid,text,jsonb),app_private.admin_before_paid_courses(uuid,text,jsonb),
 app_private.course_json(uuid,uuid),app_private.erase_course_unlocks_on_deletion() from public,anon,authenticated;
grant execute on function public.app_rpc(uuid,text,jsonb),public.app_admin(uuid,text,jsonb),
 app_private.rpc_before_paid_courses(uuid,text,jsonb),app_private.admin_before_paid_courses(uuid,text,jsonb),
 app_private.course_json(uuid,uuid),app_private.erase_course_unlocks_on_deletion() to service_role;
commit;
