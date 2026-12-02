import { readFile, readdir } from 'node:fs/promises';
import { resolve } from 'node:path';
import { pathToFileURL } from 'node:url';
import assert from 'node:assert/strict';

// In-memory PostgreSQL only. No project URL, credentials or network requests.
// Pin @electric-sql/pglite to 0.3.14; supply its dist/index.js absolute path.
const modulePath = process.env.PGLITE_MODULE;
if (!modulePath) throw new Error('Set PGLITE_MODULE to the pinned PGlite 0.3.14 dist/index.js.');
const { PGlite } = await import(pathToFileURL(resolve(modulePath)).href);
const db = new PGlite();
try {
  // Supabase host facilities only. Application schema/functions are not stubbed.
  await db.exec(`
    create role anon nologin;
    create role authenticated nologin;
    create role service_role nologin bypassrls;
    create schema auth;
    create table auth.users(id uuid primary key,email text,email_confirmed_at timestamptz,banned_until timestamptz);
    create table auth.sessions(id uuid primary key,user_id uuid not null references auth.users on delete cascade);
    create function auth.jwt() returns jsonb language sql stable as
      $$ select coalesce(nullif(current_setting('request.jwt.claims',true),''),'{}')::jsonb $$;
    grant usage on schema auth to authenticated,service_role;
    grant execute on all functions in schema auth to authenticated,service_role;
    create schema storage;
    create table storage.buckets(id text primary key,name text,public boolean,file_size_limit bigint,allowed_mime_types text[]);
    create table storage.objects(id uuid primary key default gen_random_uuid(),bucket_id text,name text);
    create schema realtime;
    create table realtime.messages(id bigint generated always as identity,extension text,topic text);
    alter table realtime.messages enable row level security;
    grant usage on schema realtime to authenticated,service_role;
    grant select on realtime.messages to authenticated;
    create function realtime.topic() returns text language sql stable as $$ select current_setting('realtime.topic',true) $$;
    create function realtime.send(jsonb,text,text,boolean) returns void language plpgsql as $$ begin return; end $$;
  `);
  const files = (await readdir('supabase/migrations')).filter(x => x.endsWith('.sql')).sort();
  // PGlite has no scheduler or network extension. These infrastructure-only
  // statements are verified separately on hosted Supabase, never simulated.
  const hostedOnlyMigrations = new Set(['20261130094434_enable_worker_extensions.sql']);
  for (const file of files) {
    if (hostedOnlyMigrations.has(file)) {
      console.log(`Hosted-only migration not exercised locally: ${file} (pg_cron/pg_net).`);
      continue;
    }
    try { await db.exec(await readFile(`supabase/migrations/${file}`, 'utf8')); }
    catch (e) { console.error(`Migration failed: ${file}`); throw e; }
    console.log(`Migration applied locally: ${file}`);
  }
  const available = (await readdir('supabase/tests')).filter(file => file.endsWith('_invariants.sql')).sort();
  const selected = process.env.SQL_TEST_FILES === undefined ? available : process.env.SQL_TEST_FILES.split(',').map(file => file.trim());
  if (!selected.length || selected.some(file => !available.includes(file))) throw new Error('SQL_TEST_FILES must name existing invariant suites.');
  for (const file of [...new Set(selected)]) {
    await db.exec(await readFile(`supabase/tests/${file}`, 'utf8'));
    console.log(`Passed targeted SQL suite: ${file}`);
  }
  const { rows } = await db.query(`select count(*)::integer n from app_private.users`);
  assert.equal(rows[0].n, 0, 'test identities must not survive rollback');
  console.log('Verified no test identities remained. Host Storage/Realtime/APNs integrations were not exercised.');
} catch (error) {
  console.error(JSON.stringify({message:error.message,code:error.code,where:error.where,detail:error.detail},null,2));
  process.exitCode = 1;
} finally { await db.close(); }
