-- Private personal plans/notes are reachable only through the authenticated Edge BFF.
begin;

create function app_private.practice_valid_weekdays(days smallint[])
returns boolean language sql immutable security invoker set search_path='' as $$
 select coalesce(array_ndims(days)=1 and array_lower(days,1)=1 and cardinality(days) between 1 and 7
  and array_position(days,null) is null and days <@ array[1,2,3,4,5,6,7]::smallint[]
  and cardinality(days)=(select count(distinct day) from unnest(days) day),false);
$$;

create table app_private.practice_plans (
 id uuid primary key,
 user_id uuid not null references app_private.users(id) on delete cascade,
 title text not null check(char_length(title) between 1 and 80 and title !~ '^[[:space:]]*$'),
 focus text not null check(focus in('general','flexibility','strength','balance','calm')),
 minutes integer not null check(minutes between 5 and 120),
 weekdays smallint[] not null check(app_private.practice_valid_weekdays(weekdays)),
 created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
 unique(user_id,id)
);
create index practice_plans_owner on app_private.practice_plans(user_id,created_at desc,id desc);

create table app_private.practice_journal (
 id uuid primary key,
 user_id uuid not null references app_private.users(id) on delete cascade,
 practiced_on date not null,
 title text not null check(char_length(title) between 1 and 80 and title !~ '^[[:space:]]*$'),
 duration_minutes integer not null check(duration_minutes between 1 and 240),
 style text not null check(style in('flow','hatha','yin','restorative','breathwork','other')),
 mood text not null check(mood in('calm','energized','balanced','tired')),
 notes text not null default '' check(char_length(notes)<=2000),
 plan_id uuid,
 created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
 -- An optional plan can belong only to the same member. Removing it preserves the note.
 foreign key(user_id,plan_id) references app_private.practice_plans(user_id,id) on delete set null(plan_id)
);
create index practice_journal_owner_date on app_private.practice_journal(user_id,practiced_on desc,id desc);
create index practice_journal_owner_plan_date on app_private.practice_journal(user_id,plan_id,practiced_on) where plan_id is not null;

alter table app_private.practice_plans enable row level security;
alter table app_private.practice_journal enable row level security;
revoke all on app_private.practice_plans,app_private.practice_journal from public,anon,authenticated;
grant all on app_private.practice_plans,app_private.practice_journal to service_role;

create function app_private.practice_uuid(value jsonb)
returns uuid language plpgsql immutable security invoker set search_path='' as $$
begin
 if jsonb_typeof(value) is distinct from 'string'
  or value#>>'{}' !~ '^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$' then
  perform app_private.fail('invalid_request');
 end if;
 return (value#>>'{}')::uuid;
end $$;

create function app_private.practice_date(value jsonb)
returns date language plpgsql immutable security invoker set search_path='' as $$
declare parsed date;
begin
 if jsonb_typeof(value) is distinct from 'string' or value#>>'{}' !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' then
  perform app_private.fail('invalid_request');
 end if;
 begin
  parsed:=(value#>>'{}')::date;
 exception when invalid_datetime_format or datetime_field_overflow then
  perform app_private.fail('invalid_request');
 end;
 return parsed;
end $$;

create function app_private.practice_plan_json(target uuid,actor uuid,week_start date)
returns jsonb language sql stable security invoker set search_path='' as $$
 select (to_jsonb(plan)-'user_id')||jsonb_build_object('completed_this_week',
  (select count(*) from app_private.practice_journal journal
   where journal.user_id=actor and journal.plan_id=plan.id and journal.practiced_on>=week_start and journal.practiced_on<week_start+7))
 from app_private.practice_plans plan where plan.id=target and plan.user_id=actor;
$$;

create function app_private.practice_journal_json(target uuid,actor uuid)
returns jsonb language sql stable security invoker set search_path='' as $$
 select (to_jsonb(journal)-'user_id')||jsonb_build_object('plan_title',plan.title)
 from app_private.practice_journal journal
 left join app_private.practice_plans plan on plan.id=journal.plan_id and plan.user_id=journal.user_id
 where journal.id=target and journal.user_id=actor;
$$;

-- account.finish retains an anonymized user row; an FK cascade alone cannot erase notes.
create function app_private.erase_practice_on_deletion()
returns trigger language plpgsql security invoker set search_path='' as $$
begin
 delete from app_private.practice_journal where user_id=new.id;
 delete from app_private.practice_plans where user_id=new.id;
 return new;
end $$;
create trigger erase_practice_on_deletion
after update of state on app_private.users
for each row when(new.state='deleted' and old.state is distinct from new.state)
execute function app_private.erase_practice_on_deletion();

create function public.app_practice(p_actor uuid,p_action text,p_payload jsonb default '{}')
returns jsonb language plpgsql security invoker set search_path='' as $$
declare
 p jsonb:=coalesce(p_payload,'{}'::jsonb);
 today_utc date:=(now() at time zone 'UTC')::date;
 selected_week date; target uuid; existing_owner uuid; linked_plan uuid;
 wanted_title text; wanted_notes text; wanted_days smallint[]:='{}'; day_value jsonb; day_number smallint;
 wanted_minutes integer; wanted_date date; cursor_date date; cursor_id uuid; result jsonb;
begin
 if p_actor is null then perform app_private.fail('unauthorized'); end if;
 -- Shared with social writes/account.finish: capacity checks and erasure serialize per member.
 perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended('actor:'||p_actor::text,0));
 perform 1 from app_private.users where id=p_actor for share;
 if not app_private.active(p_actor) then perform app_private.fail('unauthorized'); end if;
 if jsonb_typeof(p) is distinct from 'object' then perform app_private.fail('invalid_request'); end if;
 selected_week:=today_utc-(extract(isodow from today_utc)::integer-1);
 if p_action in('practice.plans.list','practice.journal.list') and p ? 'week_start' and p->'week_start'<>'null'::jsonb then
  selected_week:=app_private.practice_date(p->'week_start');
  if extract(isodow from selected_week)<>1 then perform app_private.fail('invalid_request'); end if;
 end if;

 case p_action
 when 'practice.plans.list' then
  select jsonb_build_object('items',coalesce(jsonb_agg(app_private.practice_plan_json(plan.id,p_actor,selected_week)
   order by plan.created_at desc,plan.id desc),'[]'::jsonb)) into result
  from app_private.practice_plans plan where plan.user_id=p_actor;
  return result;

 when 'practice.plans.save' then
  target:=app_private.practice_uuid(p->'id');
  if jsonb_typeof(p->'title') is distinct from 'string' or jsonb_typeof(p->'focus') is distinct from 'string'
   or p->>'focus' not in('general','flexibility','strength','balance','calm')
   or jsonb_typeof(p->'minutes') is distinct from 'number' or p->>'minutes' !~ '^[0-9]{1,3}$'
   or jsonb_typeof(p->'weekdays') is distinct from 'array' then perform app_private.fail('invalid_request'); end if;
  wanted_title:=regexp_replace(p->>'title','^[[:space:]]+|[[:space:]]+$','','g');
  wanted_minutes:=(p->>'minutes')::integer;
  if char_length(wanted_title) not between 1 and 80 or wanted_minutes not between 5 and 120
   or jsonb_array_length(p->'weekdays') not between 1 and 7 then perform app_private.fail('invalid_request'); end if;
  for day_value in select value from jsonb_array_elements(p->'weekdays') loop
   if jsonb_typeof(day_value) is distinct from 'number' or day_value#>>'{}' !~ '^[1-7]$' then perform app_private.fail('invalid_request'); end if;
   day_number:=(day_value#>>'{}')::smallint;
   if day_number=any(wanted_days) then perform app_private.fail('invalid_request'); end if;
   wanted_days:=array_append(wanted_days,day_number);
  end loop;
  select array_agg(day order by day) into wanted_days from unnest(wanted_days) day;
  select user_id into existing_owner from app_private.practice_plans where id=target;
  if found then
   if existing_owner<>p_actor then perform app_private.fail('not_found'); end if;
  elsif (select count(*) from app_private.practice_plans where user_id=p_actor)>=20 then
   perform app_private.fail('practice_plan_limit');
  end if;
  insert into app_private.practice_plans(id,user_id,title,focus,minutes,weekdays)
  values(target,p_actor,wanted_title,p->>'focus',wanted_minutes,wanted_days)
  on conflict(id) do update set title=excluded.title,focus=excluded.focus,minutes=excluded.minutes,weekdays=excluded.weekdays,updated_at=now()
  where app_private.practice_plans.user_id=p_actor;
  if not found then perform app_private.fail('not_found'); end if;
  return app_private.practice_plan_json(target,p_actor,selected_week);

 when 'practice.plans.delete' then
  target:=app_private.practice_uuid(p->'id');
  select user_id into existing_owner from app_private.practice_plans where id=target;
  if found and existing_owner<>p_actor then perform app_private.fail('not_found'); end if;
  delete from app_private.practice_plans where id=target and user_id=p_actor;
  return jsonb_build_object('deleted',true);

 when 'practice.journal.list' then
  if p ? 'cursor' and p->'cursor'<>'null'::jsonb then
   if jsonb_typeof(p->'cursor') is distinct from 'object' then perform app_private.fail('invalid_request'); end if;
   cursor_date:=app_private.practice_date(p->'cursor'->'practiced_on');
   cursor_id:=app_private.practice_uuid(p->'cursor'->'id');
  end if;
  with candidates as (
   select journal.id,journal.practiced_on from app_private.practice_journal journal
   where journal.user_id=p_actor and (cursor_date is null or (journal.practiced_on,journal.id)<(cursor_date,cursor_id))
   order by journal.practiced_on desc,journal.id desc limit 26
  ), page as (
   select * from candidates order by practiced_on desc,id desc limit 25
  )
  select jsonb_build_object(
   'items',coalesce((select jsonb_agg(app_private.practice_journal_json(page.id,p_actor) order by page.practiced_on desc,page.id desc) from page),'[]'::jsonb),
   'next_cursor',case when (select count(*) from candidates)>25 then
    (select jsonb_build_object('practiced_on',page.practiced_on,'id',page.id) from page order by page.practiced_on,page.id limit 1) else null end,
   'summary',(select jsonb_build_object('sessions',count(*),'minutes',coalesce(sum(journal.duration_minutes),0),
    'this_week_sessions',count(*) filter(where journal.practiced_on>=selected_week and journal.practiced_on<selected_week+7),
    'this_week_minutes',coalesce(sum(journal.duration_minutes) filter(where journal.practiced_on>=selected_week and journal.practiced_on<selected_week+7),0))
    from app_private.practice_journal journal where journal.user_id=p_actor)) into result;
  return result;

 when 'practice.journal.save' then
  target:=app_private.practice_uuid(p->'id');
  wanted_date:=app_private.practice_date(p->'practiced_on');
  if wanted_date>today_utc+1 or jsonb_typeof(p->'title') is distinct from 'string'
   or jsonb_typeof(p->'duration_minutes') is distinct from 'number' or p->>'duration_minutes' !~ '^[0-9]{1,3}$'
   or jsonb_typeof(p->'style') is distinct from 'string' or p->>'style' not in('flow','hatha','yin','restorative','breathwork','other')
   or jsonb_typeof(p->'mood') is distinct from 'string' or p->>'mood' not in('calm','energized','balanced','tired') then
   perform app_private.fail('invalid_request');
  end if;
  wanted_title:=regexp_replace(p->>'title','^[[:space:]]+|[[:space:]]+$','','g');
  wanted_minutes:=(p->>'duration_minutes')::integer;
  if char_length(wanted_title) not between 1 and 80 or wanted_minutes not between 1 and 240 then perform app_private.fail('invalid_request'); end if;
  if p ? 'notes' and p->'notes'<>'null'::jsonb and jsonb_typeof(p->'notes') is distinct from 'string' then perform app_private.fail('invalid_request'); end if;
  wanted_notes:=coalesce(p->>'notes','');
  if char_length(wanted_notes)>2000 then perform app_private.fail('invalid_request'); end if;
  select user_id into existing_owner from app_private.practice_journal where id=target;
  if found and existing_owner<>p_actor then perform app_private.fail('not_found'); end if;
  if p ? 'plan_id' and p->'plan_id'<>'null'::jsonb then
   linked_plan:=app_private.practice_uuid(p->'plan_id');
   perform 1 from app_private.practice_plans where id=linked_plan and user_id=p_actor for key share;
   if not found then perform app_private.fail('not_found'); end if;
  end if;
  insert into app_private.practice_journal(id,user_id,practiced_on,title,duration_minutes,style,mood,notes,plan_id)
  values(target,p_actor,wanted_date,wanted_title,wanted_minutes,p->>'style',p->>'mood',wanted_notes,linked_plan)
  on conflict(id) do update set practiced_on=excluded.practiced_on,title=excluded.title,duration_minutes=excluded.duration_minutes,
   style=excluded.style,mood=excluded.mood,notes=excluded.notes,plan_id=excluded.plan_id,updated_at=now()
  where app_private.practice_journal.user_id=p_actor;
  if not found then perform app_private.fail('not_found'); end if;
  return app_private.practice_journal_json(target,p_actor);

 when 'practice.journal.delete' then
  target:=app_private.practice_uuid(p->'id');
  select user_id into existing_owner from app_private.practice_journal where id=target;
  if found and existing_owner<>p_actor then perform app_private.fail('not_found'); end if;
  delete from app_private.practice_journal where id=target and user_id=p_actor;
  return jsonb_build_object('deleted',true);
 else perform app_private.fail('unknown_action');
 end case;
end $$;

revoke all on function public.app_practice(uuid,text,jsonb),app_private.practice_valid_weekdays(smallint[]),
 app_private.practice_uuid(jsonb),app_private.practice_date(jsonb),app_private.practice_plan_json(uuid,uuid,date),
 app_private.practice_journal_json(uuid,uuid),app_private.erase_practice_on_deletion() from public,anon,authenticated;
grant execute on function public.app_practice(uuid,text,jsonb),app_private.practice_valid_weekdays(smallint[]),
 app_private.practice_uuid(jsonb),app_private.practice_date(jsonb),app_private.practice_plan_json(uuid,uuid,date),
 app_private.practice_journal_json(uuid,uuid),app_private.erase_practice_on_deletion() to service_role;
commit;
