-- Private Practice contract only. Real migration/RPC behavior, all fixtures roll back.
-- Catches missing isolation, validation, retry identity, aggregate/cursor or erasure logic.
begin;
set local time zone 'Pacific/Kiritimati';

do $$ begin
 if to_regprocedure('public.app_practice(uuid,text,jsonb)') is null then
  raise exception 'practice RPC missing: private plans and journal are not implemented';
 end if;
end $$;

create function pg_temp.expect_practice_error(actor uuid,action text,payload jsonb,wanted text default 'invalid_request')
returns void language plpgsql as $$
begin
 begin
  perform public.app_practice(actor,action,payload);
 exception when sqlstate 'P0001' then
  if sqlerrm=wanted then return; end if;
  raise;
 end;
 raise exception 'Practice accepted invalid request: % / % (wanted %)',action,payload,wanted;
end $$;
grant execute on function pg_temp.expect_practice_error(uuid,text,jsonb,text) to service_role;

-- The public PostgREST roles must not call the service RPC or query private data.
do $$ begin
 if has_function_privilege('anon','public.app_practice(uuid,text,jsonb)','EXECUTE')
  or has_function_privilege('authenticated','public.app_practice(uuid,text,jsonb)','EXECUTE')
  or not has_function_privilege('service_role','public.app_practice(uuid,text,jsonb)','EXECUTE') then
  raise exception 'Practice RPC privilege boundary is open or service execution is missing';
 end if;
 if has_table_privilege('anon','app_private.practice_plans','SELECT,INSERT,UPDATE,DELETE')
  or has_table_privilege('authenticated','app_private.practice_plans','SELECT,INSERT,UPDATE,DELETE')
  or has_table_privilege('anon','app_private.practice_journal','SELECT,INSERT,UPDATE,DELETE')
  or has_table_privilege('authenticated','app_private.practice_journal','SELECT,INSERT,UPDATE,DELETE') then
  raise exception 'Private Practice tables are accessible to public clients';
 end if;
 if exists(select 1 from pg_class where oid in('app_private.practice_plans'::regclass,'app_private.practice_journal'::regclass) and not relrowsecurity) then
  raise exception 'Practice table RLS missing';
 end if;
end $$;
set local role anon;
do $$ begin
 begin perform public.app_practice(null,'practice.plans.list','{}'); raise exception 'anon RPC execution allowed'; exception when insufficient_privilege then null; end;
 begin perform 1 from app_private.practice_plans; raise exception 'anon plan read allowed'; exception when insufficient_privilege then null; end;
end $$;
set local role authenticated;
do $$ begin
 begin perform public.app_practice(null,'practice.journal.list','{}'); raise exception 'authenticated RPC execution allowed'; exception when insufficient_privilege then null; end;
 begin perform 1 from app_private.practice_journal; raise exception 'authenticated notes read allowed'; exception when insufficient_privilege then null; end;
end $$;
reset role;

do $$
declare
 a uuid:=gen_random_uuid(); b uuid:=gen_random_uuid(); capped uuid:=gen_random_uuid(); disabled uuid:=gen_random_uuid();
 plan_a uuid:=gen_random_uuid(); plan_b uuid:=gen_random_uuid(); cap_first uuid; journal_a uuid:=gen_random_uuid(); journal_b uuid:=gen_random_uuid(); journal_old uuid:=gen_random_uuid();
 monday date:='2020-02-03'; today_utc date:=(now() at time zone 'UTC')::date;
 good_plan jsonb; good_journal jsonb; candidate jsonb; r jsonb; page_two jsonb; saved jsonb; cursor jsonb; operation_id uuid; item uuid;
 key text; action text; state_name text; enum_value text; i integer; before_created text;
begin
 insert into auth.users(id,email_confirmed_at) values(a,now()),(b,now()),(capped,now()),(disabled,now());
 perform public.app_identity(a::text,'Practice owner',true);
 perform public.app_identity(b::text,'Another practitioner',true);
 perform public.app_identity(capped::text,'Plan limit member',true);
 perform public.app_identity(disabled::text,'Inactive member',true);
 execute 'set local role service_role';
 if current_user<>'service_role' then raise exception 'Practice suite did not enter service caller role'; end if;

 -- Plan create/read/update retry: duplicate requests retain one row and immutable creation time.
 good_plan:=jsonb_build_object('id',plan_a,'title','Morning mobility','focus','flexibility','minutes',20,'weekdays',jsonb_build_array(1,3,5));
 r:=public.app_practice(a,'practice.plans.save',good_plan);
 before_created:=r->>'created_at';
 if r->>'id' is distinct from plan_a::text or r->>'title'<>'Morning mobility' or r->>'focus'<>'flexibility'
  or (r->>'minutes')::integer<>20 or r->'weekdays'<>'[1,3,5]'::jsonb or r->>'updated_at' is null or before_created is null
  or (r->>'completed_this_week')::integer<>0 or r ? 'user_id' then raise exception 'Saved plan shape/data incorrect: %',r; end if;
 perform public.app_practice(a,'practice.plans.save',good_plan);
 good_plan:=good_plan||'{"title":"Morning stretch","focus":"balance","minutes":30,"weekdays":[2,4]}'::jsonb;
 r:=public.app_practice(a,'practice.plans.save',good_plan);
 if r->>'created_at' is distinct from before_created or r->>'title'<>'Morning stretch' or r->'weekdays'<>'[2,4]'::jsonb then raise exception 'Plan update failed'; end if;
 r:=public.app_practice(a,'practice.plans.list',jsonb_build_object('week_start',monday));
 if jsonb_array_length(r->'items')<>1 or r->'items'->0->>'id'<>plan_a::text then raise exception 'Plan retry duplicated or list failed'; end if;

 -- Required fields, numeric types, bounds and all enum/schedule dimensions reject malformed data.
 foreach key in array array['id','title','focus','minutes','weekdays'] loop
  perform pg_temp.expect_practice_error(a,'practice.plans.save',good_plan-key);
  perform pg_temp.expect_practice_error(a,'practice.plans.save',good_plan||jsonb_build_object(key,null));
 end loop;
 for candidate in select value from jsonb_array_elements('[{"id":"not-a-uuid"},{"title":"   "},{"title":42},{"focus":"medical"},{"focus":true},{"minutes":4},{"minutes":121},{"minutes":5.5},{"minutes":"30"},{"weekdays":[]},{"weekdays":[1,1]},{"weekdays":[0]},{"weekdays":[8]},{"weekdays":[1.5]},{"weekdays":["1"]},{"weekdays":[null]},{"weekdays":true}]'::jsonb) loop
  perform pg_temp.expect_practice_error(a,'practice.plans.save',good_plan||candidate);
 end loop;
 perform pg_temp.expect_practice_error(a,'practice.plans.save',good_plan||jsonb_build_object('title',repeat('a',81)));
 foreach enum_value in array array['general','flexibility','strength','balance','calm'] loop
  perform public.app_practice(a,'practice.plans.save',good_plan||jsonb_build_object('focus',enum_value));
 end loop;
 perform public.app_practice(a,'practice.plans.save',good_plan||'{"minutes":5,"weekdays":[7]}'::jsonb);
 perform public.app_practice(a,'practice.plans.save',good_plan||'{"minutes":120,"weekdays":[1,2,3,4,5,6,7]}'::jsonb);
 perform public.app_practice(a,'practice.plans.save',good_plan);

 -- A foreign client UUID cannot be overwritten, deleted, or used as a journal link.
 perform public.app_practice(b,'practice.plans.save',good_plan||jsonb_build_object('id',plan_b,'title','Other private plan'));
 perform pg_temp.expect_practice_error(b,'practice.plans.save',good_plan,'not_found');
 perform pg_temp.expect_practice_error(b,'practice.plans.delete',jsonb_build_object('id',plan_a),'not_found');
 r:=public.app_practice(b,'practice.plans.list',jsonb_build_object('user_id',a));
 if jsonb_array_length(r->'items')<>1 or r->'items'->0->>'id'<>plan_b::text then raise exception 'Another actor plans leaked'; end if;
 perform pg_temp.expect_practice_error(a,'practice.plans.delete','{}');
 perform pg_temp.expect_practice_error(a,'practice.plans.delete','{"id":"bad"}');

 -- Limit is per actor; retries/updates at the cap remain possible and every plan is listed.
 for i in 1..20 loop
  item:=gen_random_uuid(); if i=1 then cap_first:=item; end if;
  perform public.app_practice(capped,'practice.plans.save',good_plan||jsonb_build_object('id',item,'title','Plan '||i));
 end loop;
 perform public.app_practice(capped,'practice.plans.save',good_plan||jsonb_build_object('id',cap_first));
 perform pg_temp.expect_practice_error(capped,'practice.plans.save',good_plan||jsonb_build_object('id',gen_random_uuid()),'practice_plan_limit');
 r:=public.app_practice(capped,'practice.plans.list','{}');
 if jsonb_array_length(r->'items')<>20 then raise exception 'Plan count limit or complete listing failed'; end if;

 -- Journal create/read/retry and exact field shape; optional link/notes stay private.
 good_journal:=jsonb_build_object('id',journal_a,'practiced_on',monday,'title','A quiet flow','duration_minutes',30,'style','flow','mood','calm','notes',E'Private reflection\nKeep breathing','plan_id',plan_a);
 saved:=public.app_practice(a,'practice.journal.save',good_journal);
 if saved->>'id' is distinct from journal_a::text or saved->>'practiced_on'<>'2020-02-03' or saved->>'plan_title'<>'Morning stretch'
  or saved->>'notes' is distinct from E'Private reflection\nKeep breathing' or saved->>'created_at' is null or saved->>'updated_at' is null or saved ? 'user_id' then raise exception 'Saved journal shape/data incorrect: %',saved; end if;
 perform public.app_practice(a,'practice.journal.save',good_journal);
 r:=public.app_practice(a,'practice.journal.list',jsonb_build_object('week_start',monday));
 if jsonb_array_length(r->'items')<>1 or r->'summary'<>'{"sessions":1,"minutes":30,"this_week_sessions":1,"this_week_minutes":30}'::jsonb then raise exception 'Journal retry double-counted'; end if;
 perform pg_temp.expect_practice_error(b,'practice.journal.save',good_journal- 'plan_id','not_found');
 perform pg_temp.expect_practice_error(b,'practice.journal.delete',jsonb_build_object('id',journal_a),'not_found');
 perform pg_temp.expect_practice_error(b,'practice.journal.save',good_journal||jsonb_build_object('id',gen_random_uuid()),'not_found');
 perform pg_temp.expect_practice_error(a,'practice.journal.save',good_journal||jsonb_build_object('plan_id',plan_b),'not_found');
 perform pg_temp.expect_practice_error(a,'practice.journal.save',good_journal||jsonb_build_object('plan_id',gen_random_uuid()),'not_found');
 r:=public.app_practice(b,'practice.journal.list',jsonb_build_object('user_id',a,'week_start',monday));
 if r->'items'<>'[]'::jsonb or r->'summary'<>'{"sessions":0,"minutes":0,"this_week_sessions":0,"this_week_minutes":0}'::jsonb then raise exception 'Another actor journal or stats leaked'; end if;

 foreach key in array array['id','practiced_on','title','duration_minutes','style','mood'] loop
  perform pg_temp.expect_practice_error(a,'practice.journal.save',good_journal-key);
  perform pg_temp.expect_practice_error(a,'practice.journal.save',good_journal||jsonb_build_object(key,null));
 end loop;
 for candidate in select value from jsonb_array_elements('[{"id":"bad"},{"practiced_on":"2020-02-30"},{"practiced_on":"2020-2-03"},{"practiced_on":"2020-02-03T10:00:00Z"},{"practiced_on":"0000-01-01"},{"practiced_on":123},{"title":"\t\n "},{"title":true},{"duration_minutes":0},{"duration_minutes":241},{"duration_minutes":1.5},{"duration_minutes":"30"},{"style":"power"},{"style":1},{"mood":"bad"},{"mood":[]},{"notes":{}},{"plan_id":"bad"}]'::jsonb) loop
  perform pg_temp.expect_practice_error(a,'practice.journal.save',good_journal||candidate);
 end loop;
 perform pg_temp.expect_practice_error(a,'practice.journal.save',good_journal||jsonb_build_object('title',repeat('a',81)));
 perform pg_temp.expect_practice_error(a,'practice.journal.save',good_journal||jsonb_build_object('notes',repeat('a',2001)));
 perform pg_temp.expect_practice_error(a,'practice.journal.save',good_journal||jsonb_build_object('practiced_on',today_utc+2));
 perform public.app_practice(a,'practice.journal.save',good_journal||jsonb_build_object('practiced_on',today_utc+1,'duration_minutes',240,'notes',repeat('a',2000)));
 foreach enum_value in array array['flow','hatha','yin','restorative','breathwork','other'] loop
  perform public.app_practice(a,'practice.journal.save',good_journal||jsonb_build_object('style',enum_value,'duration_minutes',1));
 end loop;
 foreach enum_value in array array['calm','energized','balanced','tired'] loop
  perform public.app_practice(a,'practice.journal.save',good_journal||jsonb_build_object('mood',enum_value));
 end loop;
 r:=public.app_practice(a,'practice.journal.save',(good_journal-'notes'-'plan_id')||'{"plan_id":null}'::jsonb);
 if r->>'notes' is distinct from '' or r->>'plan_id' is not null or r->>'plan_title' is not null then raise exception 'Optional journal fields did not clear'; end if;
 perform public.app_practice(a,'practice.journal.save',good_journal);
 perform pg_temp.expect_practice_error(a,'practice.journal.delete','{"id":null}');

 -- Validate calendar/cursor inputs instead of letting casts or partial cursors bypass paging.
 foreach action in array array['practice.plans.list','practice.journal.list'] loop
  perform pg_temp.expect_practice_error(a,action,'{"week_start":"2020-02-04"}');
  perform pg_temp.expect_practice_error(a,action,'{"week_start":"2020-02-30"}');
  perform pg_temp.expect_practice_error(a,action,'{"week_start":"2020-2-03"}');
  perform pg_temp.expect_practice_error(a,action,'[]');
 end loop;
 for candidate in select value from jsonb_array_elements('[{"cursor":{}},{"cursor":{"practiced_on":"2020-02-03"}},{"cursor":{"id":"00000000-0000-0000-0000-000000000001"}},{"cursor":{"practiced_on":"2020-02-30","id":"00000000-0000-0000-0000-000000000001"}},{"cursor":{"practiced_on":"2020-02-03","id":"bad"}},{"cursor":true}]'::jsonb) loop
  perform pg_temp.expect_practice_error(a,'practice.journal.list',candidate);
 end loop;

 -- Weekly counts use linked persisted sessions. Page summaries cover all 29 rows.
 perform public.app_practice(a,'practice.journal.save',good_journal||jsonb_build_object('id',journal_b,'practiced_on',monday+2,'duration_minutes',15));
 perform public.app_practice(a,'practice.journal.save',(good_journal-'plan_id')||jsonb_build_object('id',journal_old,'practiced_on',monday-1,'duration_minutes',10));
 for i in 1..26 loop
  item:=('10000000-0000-0000-0000-'||lpad(i::text,12,'0'))::uuid;
  perform public.app_practice(a,'practice.journal.save',(good_journal-'plan_id')||jsonb_build_object('id',item,'practiced_on',monday-7,'duration_minutes',1));
 end loop;
 r:=public.app_practice(a,'practice.plans.list',jsonb_build_object('week_start',monday));
 if (r->'items'->0->>'completed_this_week')::integer<>2 then raise exception 'Plan weekly linked sessions incorrect'; end if;
 r:=public.app_practice(a,'practice.journal.list',jsonb_build_object('week_start',monday));
 if jsonb_array_length(r->'items')<>25 or r->'items'->0->>'id'<>journal_b::text or r->'items'->1->>'id'<>journal_a::text
  or r->'items'->3->>'id'<>'10000000-0000-0000-0000-000000000026'
  or r->'summary'<>'{"sessions":29,"minutes":81,"this_week_sessions":2,"this_week_minutes":45}'::jsonb then raise exception 'Journal order/page/all-record summary incorrect: %',r; end if;
 cursor:=r->'next_cursor';
 if cursor is distinct from jsonb_build_object('practiced_on','2020-01-27','id','10000000-0000-0000-0000-000000000005') then raise exception 'Journal cursor not based on page tail: %',cursor; end if;
 page_two:=public.app_practice(a,'practice.journal.list',jsonb_build_object('week_start',monday,'cursor',cursor));
 if jsonb_array_length(page_two->'items')<>4 or page_two->'items'->0->>'id'<>'10000000-0000-0000-0000-000000000004'
  or page_two->'items'->3->>'id'<>'10000000-0000-0000-0000-000000000001' or page_two->>'next_cursor' is not null
  or page_two->'summary' is distinct from r->'summary' then raise exception 'Journal continuation duplicated/skipped rows or truncated totals'; end if;

 -- Editing and deleting changes derived totals; retries still count a row only once.
 good_journal:=good_journal||jsonb_build_object('duration_minutes',60,'practiced_on',monday-2,'style','yin','mood','balanced','notes','Updated private note');
 perform public.app_practice(a,'practice.journal.save',good_journal);
 saved:=public.app_practice(a,'practice.journal.save',good_journal);
 if saved->>'notes'<>'Updated private note' then raise exception 'Journal edit did not persist'; end if;
 r:=public.app_practice(a,'practice.journal.list',jsonb_build_object('week_start',monday));
 if r->'summary'<>'{"sessions":29,"minutes":111,"this_week_sessions":1,"this_week_minutes":15}'::jsonb then raise exception 'Journal edits not reflected in all-record summary'; end if;
 r:=public.app_practice(a,'practice.plans.list',jsonb_build_object('week_start',monday));
 if (r->'items'->0->>'completed_this_week')::integer<>1 then raise exception 'Plan completed count ignored diary date edit'; end if;

 -- Removing a plan retains both private notes and durations and clears the optional link.
 r:=public.app_practice(a,'practice.plans.delete',jsonb_build_object('id',plan_a));
 if r<>'{"deleted":true}'::jsonb then raise exception 'Plan delete response incorrect'; end if;
 perform public.app_practice(a,'practice.plans.delete',jsonb_build_object('id',plan_a));
 r:=public.app_practice(a,'practice.journal.list',jsonb_build_object('week_start',monday));
 if r->'summary'<>'{"sessions":29,"minutes":111,"this_week_sessions":1,"this_week_minutes":15}'::jsonb
  or exists(select 1 from jsonb_array_elements(r->'items') row where row->>'id' in(journal_a::text,journal_b::text) and (row->>'plan_id' is not null or row->>'plan_title' is not null))
  or not exists(select 1 from jsonb_array_elements(r->'items') row where row->>'id'=journal_a::text and row->>'notes'='Updated private note') then raise exception 'Plan deletion erased journals or kept links'; end if;
 perform public.app_practice(a,'practice.journal.delete',jsonb_build_object('id',journal_b));
 r:=public.app_practice(a,'practice.journal.delete',jsonb_build_object('id',journal_b));
 if r<>'{"deleted":true}'::jsonb then raise exception 'Journal delete response incorrect'; end if;
 r:=public.app_practice(a,'practice.journal.list',jsonb_build_object('week_start',monday));
 if r->'summary'<>'{"sessions":28,"minutes":96,"this_week_sessions":0,"this_week_minutes":0}'::jsonb then raise exception 'Journal deletion totals stale'; end if;

 -- Guests and every unavailable state are rejected before any action can read/write records.
 foreach action in array array['practice.plans.list','practice.plans.save','practice.plans.delete','practice.journal.list','practice.journal.save','practice.journal.delete'] loop
  perform pg_temp.expect_practice_error(null,action,'{}','unauthorized');
  perform pg_temp.expect_practice_error(gen_random_uuid(),action,'{}','unauthorized');
 end loop;
 foreach state_name in array array['deletion_pending','banned','deleted'] loop
  update app_private.users set state=state_name where id=disabled;
  foreach action in array array['practice.plans.list','practice.plans.save','practice.plans.delete','practice.journal.list','practice.journal.save','practice.journal.delete'] loop
   perform pg_temp.expect_practice_error(disabled,action,'{}','unauthorized');
  end loop;
 end loop;
 perform pg_temp.expect_practice_error(a,'practice.unknown','{}','unknown_action');

 -- Exercise the existing prepare/worker finish flow, not a made-up hard deletion.
 perform public.app_practice(capped,'practice.journal.save',good_journal||jsonb_build_object('id',gen_random_uuid(),'plan_id',cap_first));
 r:=public.app_rpc(capped,'account.delete.prepare',jsonb_build_object('request_id',gen_random_uuid())); operation_id:=(r->>'operation_id')::uuid;
 perform pg_temp.expect_practice_error(capped,'practice.journal.list','{}','unauthorized');
 perform public.app_worker('operation.state',jsonb_build_object('id',operation_id,'state','charged'));
 r:=public.app_worker('account.finish',jsonb_build_object('id',operation_id));
 if r->>'deleted'<>'true' or exists(select 1 from app_private.practice_plans where user_id=capped)
  or exists(select 1 from app_private.practice_journal where user_id=capped) then raise exception 'Soft account deletion retained private Practice data'; end if;
 perform public.app_worker('account.finish',jsonb_build_object('id',operation_id));
 if (select count(*) from app_private.practice_journal where user_id=a)<>28
  or (select count(*) from app_private.practice_plans where user_id=b)<>1 then raise exception 'Account erasure touched another actor'; end if;
end $$;
reset role;
rollback;
