import test from 'node:test';
import assert from 'node:assert/strict';
import { handleRequest } from '../functions/app-api/index.ts';
const origin='https://example.supabase.co',actor='12345678-1234-4123-8123-123456789abc',sessionID='87654321-4321-4123-8123-123456789abc';
const token=`e30.${Buffer.from(JSON.stringify({sub:actor,session_id:sessionID,iss:`${origin}/auth/v1`,aud:'authenticated',exp:Math.floor(Date.now()/1000)+600})).toString('base64url')}.verified`;
const settings=new Map([['SUPABASE_URL',origin],['SUPABASE_PUBLISHABLE_KEY','sb_publishable_test'],['SUPABASE_SECRET_KEY','sb_secret_test']]);
globalThis.Deno={env:{get:key=>settings.get(key)}};
const request=(action,signed=true)=>new Request(`${origin}/functions/v1/app-api`,{method:'POST',headers:{'Content-Type':'application/json',...(signed?{Authorization:`Bearer ${token}`}:{})},body:JSON.stringify({action,payload:{id:sessionID}})});
async function service(work,verified=true) {
 const previous=globalThis.fetch,calls=[];
 globalThis.fetch=async(url,init)=>{
  const body=init.body?JSON.parse(init.body):{};calls.push({url:String(url),body});
  if(String(url).endsWith('/auth/v1/user'))return Response.json({id:actor,email_confirmed_at:verified?'2026-01-01T00:00:00Z':null,app_metadata:{provider:'email'}});
  if(String(url).endsWith('/app_auth_session'))return Response.json({active:true});
  if(String(url).endsWith('/app_identity'))return Response.json({id:actor});
  if(String(url).endsWith('/app_practice'))return Response.json({id:sessionID,title:'Morning flow',notes:'Private reflection'});
  throw Error('Unexpected service operation');
 };
 try { await work(calls); } finally { globalThis.fetch=previous; }
}
test('private practice routes require a verified real account',()=>service(async calls=>{
 for(const action of ['practice.plans.list','practice.journal.list']) {
  const response=await handleRequest(request(action,false));assert.equal(response.status,401);
 }
 assert.equal(calls.length,0);
}));
test('practice routing binds actor to verified identity and preserves the private saved row',()=>service(async calls=>{
 for(const action of ['practice.plans.list','practice.plans.save','practice.plans.delete','practice.journal.list','practice.journal.save','practice.journal.delete']) {
  const response=await handleRequest(request(action));assert.equal(response.status,200);
  const data=(await response.json()).data;assert.equal(data.id,sessionID);assert.equal(data.notes,'Private reflection');
  assert.deepEqual(calls.at(-1).body,{p_actor:actor,p_action:action,p_payload:{id:sessionID}});
  assert.ok(calls.at(-1).url.endsWith('/app_practice'));
 }
}));
test('unverified identities cannot read or change private practice',()=>service(async calls=>{
 const response=await handleRequest(request('practice.journal.save'));assert.equal(response.status,403);
 assert.equal((await response.json()).error.code,'email_verification_required');
 assert.equal(calls.filter(c=>c.url.endsWith('/app_practice')).length,0);
},false));
