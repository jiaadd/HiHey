import test from 'node:test';
import assert from 'node:assert/strict';
import { handleRequest } from '../functions/app-api/index.ts';
const actor='12345678-1234-4123-8123-123456789abc';
const sid='87654321-4321-4123-8123-123456789abc';
const origin='https://example.supabase.co';
const token=`e30.${Buffer.from(JSON.stringify({sub:actor,session_id:sid,iss:`${origin}/auth/v1`,aud:'authenticated',exp:Math.floor(Date.now()/1000)+600})).toString('base64url')}.verified-by-auth`;
const settings=new Map([['SUPABASE_URL',origin],['SUPABASE_PUBLISHABLE_KEY','sb_publishable_test'],['SUPABASE_SECRET_KEY','sb_secret_test']]);
globalThis.Deno={env:{get:key=>settings.get(key)}};
const authUser={id:actor,email:'member@example.com',email_confirmed_at:'2026-01-01T00:00:00Z',app_metadata:{provider:'email'}};
const post=(action,payload={},bearer=token)=>new Request(`${origin}/functions/v1/app-api`,{method:'POST',headers:{'Content-Type':'application/json',...(bearer?{Authorization:`Bearer ${bearer}`}:{})},body:JSON.stringify({action,payload})});
async function withService(work,walletConfiguration){
 const previous=globalThis.fetch,calls=[];
 globalThis.fetch=async(url,options)=>{
  const body=options.body?JSON.parse(options.body):{};calls.push({url:String(url),body,headers:options.headers});
  if(String(url).includes('/auth/v1/token?'))return Response.json({access_token:token,refresh_token:'refresh',expires_in:600,user:authUser});
  if(String(url).endsWith('/auth/v1/user'))return Response.json(authUser);
  if(String(url).endsWith('/app_auth_session'))return Response.json({active:true});
  if(String(url).endsWith('/app_identity'))return Response.json({id:actor,display_name:'Member'});
  if(String(url).endsWith('/app_rpc'))return Response.json({id:actor,status:'pending_review'});
  if(String(url).endsWith('/app_economy'))return Response.json({balance:100,app_account_token:actor,...(walletConfiguration?{iap_configuration:walletConfiguration}:{})});
  throw Error('Unexpected service call');
 };
 try{return await work(calls);}finally{globalThis.fetch=previous;}
}
test('BFF signs in using Supabase when IAP verifier is entirely unconfigured',()=>withService(async calls=>{
 const response=await handleRequest(post('auth.login',{email:'member@example.com',password:'secret123'},null));
 assert.equal(response.status,200);const {data}=await response.json();assert.equal(data.access_token,token);assert.equal(data.user.id,actor);
 assert.ok(calls.some(c=>c.url.endsWith('/app_auth_session')));assert.ok(calls.every(c=>c.url.startsWith(origin)));
}));
test('BFF derives actor from verified Auth and ignores a payload identity for wallet reads',()=>withService(async calls=>{
 const response=await handleRequest(post('wallet.get',{actor:'attacker',user_id:'attacker'}));assert.equal(response.status,200);
 const economy=calls.find(c=>c.url.endsWith('/app_economy'));assert.equal(economy.body.p_actor,actor);assert.equal(economy.headers.apikey,'sb_secret_test');
 assert.equal((await response.json()).data.iap_ready,false);
}));
test('BFF public shares use the revocable share action and guest cannot change its setting',()=>withService(async calls=>{
 const response=await handleRequest(post('posts.publicShare',{id:sid},null));
 assert.equal(response.status,200);
 assert.equal(calls.at(-1).body.p_action,'posts.publicShare');assert.equal(calls.at(-1).body.p_actor,null);
 const denied=await handleRequest(post('posts.sharing.update',{id:sid,enabled:false},null));assert.equal(denied.status,401);
 const invalid=await handleRequest(post('posts.sharing.update',{id:sid,enabled:'false'}));assert.equal(invalid.status,400);
}));
test('BFF ignores legacy platform verifier settings and hides internal ledger configuration',async()=>{
 const verifier={IAP_VERIFIER_URL:'https://payments.example.test/verify',IAP_VERIFIER_SERVICE_TOKEN:'synthetic-only',IAP_VERIFIER_CONTRACT:'hihey.iap.receipt.v1',IAP_VERIFIER_CONFIRMED:'true',IAP_BUNDLE_ID:'com.hihey.yogacommunity',IAP_ENVIRONMENT:'sandbox'};
 for(const [key,value]of Object.entries(verifier))settings.set(key,value);
 try{
  for(const ledger of [undefined,{}, {bundle_id:verifier.IAP_BUNDLE_ID,environment:'production'}, {bundle_id:'other.app',environment:'sandbox'}, {bundle_id:verifier.IAP_BUNDLE_ID,environment:'sandbox'}]){
   await withService(async()=>{
    const response=await handleRequest(post('wallet.get'));assert.equal(response.status,200);
    const {data}=await response.json();assert.equal(data.iap_ready,false);
    assert.equal('iap_configuration'in data,false);
   },ledger);
  }
 }finally{for(const key of Object.keys(verifier))settings.delete(key);}
});
test('BFF video publication uses one local database call, with no external charge API',()=>withService(async calls=>{
 const response=await handleRequest(post('posts.publish',{kind:'video',request_id:sid,body:'Yoga'}));assert.equal(response.status,200);
 const mutations=calls.filter(c=>c.url.endsWith('/app_rpc'));assert.equal(mutations.length,1);assert.equal(mutations[0].body.p_action,'posts.publish');assert.equal(mutations[0].body.p_actor,actor);
 assert.ok(calls.every(c=>c.url.startsWith(origin)));
}));
test('BFF never credits an SK1 purchase when Apple credentials are missing',()=>withService(async calls=>{
 const response=await handleRequest(post('wallet.confirm',{transaction_id:'12345',product_id:'olmadivjathvlxvk',receipt:Buffer.from('synthetic-receipt').toString('base64'),request_id:'apple-12345'}));
 assert.equal(response.status,503);assert.equal((await response.json()).error.code,'configuration_required');assert.equal(calls.some(c=>c.url.endsWith('/app_economy')),false);
}));
test('BFF guest cannot mutate economy, publish or delete an account',()=>withService(async calls=>{
 for(const action of ['wallet.confirm','rewards.checkin','posts.publish','account.delete','conversations.remark']){
  const response=await handleRequest(post(action,{},null));assert.equal(response.status,401);
 }
 assert.equal(calls.length,0);
}));
test('BFF remark mutation binds the verified member and validates Unicode input',()=>withService(async calls=>{
 const response=await handleRequest(post('conversations.remark',{id:sid,remark:'  Yoga friend  ',user_id:'attacker'}));
 assert.equal(response.status,200);
 const mutation=calls.find(c=>c.url.endsWith('/app_rpc'));
 assert.equal(mutation.body.p_actor,actor);
 assert.equal(mutation.body.p_action,'conversations.remark');
 assert.equal(mutation.body.p_payload.remark,'Yoga friend');
 for(const remark of [null,3,{},[], '🧘'.repeat(41)]) {
  const count=calls.filter(c=>c.url.endsWith('/app_rpc')).length;
  const invalid=await handleRequest(post('conversations.remark',{id:sid,remark}));
  assert.equal(invalid.status,400);assert.equal((await invalid.json()).error.code,'invalid_request');
  assert.equal(calls.filter(c=>c.url.endsWith('/app_rpc')).length,count);
 }
 const unicode=await handleRequest(post('conversations.remark',{id:sid,remark:'🧘'.repeat(40)}));
 assert.equal(unicode.status,200);
 const badID=await handleRequest(post('conversations.remark',{id:'not-a-conversation',remark:'Friend'}));
 assert.equal(badID.status,400);
}));

test('BFF unified email entry returns the verified community identity and session',()=>withService(async calls=>{
 const response=await handleRequest(post('auth.continue',{email:'member@example.com',password:'secret123'},null));
 assert.equal(response.status,200);const {data}=await response.json();assert.equal(data.user.id,actor);assert.equal(data.access_token,token);
 assert.ok(calls.some(c=>c.url.endsWith('/app_identity')));assert.equal(calls.some(c=>c.url.includes('/signup')),false);
}));
