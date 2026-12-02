import test from 'node:test';
import assert from 'node:assert/strict';
import { createAuthAdapter } from '../functions/_shared/auth.ts';

const subject='12345678-1234-4123-8123-123456789abc';
const sessionID='87654321-4321-4123-8123-123456789abc';
const environment={SUPABASE_URL:'https://example.supabase.co',SUPABASE_PUBLISHABLE_KEY:'sb_publishable_test'};
const jwt=(extra={})=>`e30.${Buffer.from(JSON.stringify({sub:subject,session_id:sessionID,iss:`${environment.SUPABASE_URL}/auth/v1`,aud:'authenticated',exp:Math.floor(Date.now()/1000)+600,amr:[{method:'password',timestamp:Math.floor(Date.now()/1000)}],...extra})).toString('base64url')}.test-signature`;
const user={id:subject,email:'member@example.com',email_confirmed_at:'2026-01-01T00:00:00Z',app_metadata:{provider:'email'},user_metadata:{is_admin:true}};
const session=(token=jwt())=>({access_token:token,refresh_token:'refresh-secret',expires_in:600,user});
function fixture(responder,assertSession=async()=>({valid:true}),emailExists=async()=>false){
 const calls=[];const checked=[];const lookedUp=[];
 const adapter=createAuthAdapter({environment,fetch:async(url,options)=>{const call={url:String(url),...options,body:options.body?JSON.parse(options.body):undefined};calls.push(call);return responder(call);},assertSession:async(s,id)=>{checked.push([s,id]);return assertSession(s,id);},emailExists:async email=>{lookedUp.push(email);return emailExists(email);}});
 return {adapter,calls,checked,lookedUp};
}
test('auth requires its Supabase configuration independently of IAP',async()=>{
 const a=createAuthAdapter({environment:{}});await assert.rejects(()=>a.handle('auth.login',{email:'member@example.com',password:'secret123'}),{code:'configuration_required'});
});
test('password login uses Supabase public Auth endpoint, not a platform bridge',async()=>{
 const f=fixture(()=>Response.json(session()));const r=await f.adapter.handle('auth.login',{email:'member@example.com',password:'secret123'});
 assert.equal(f.calls[0].url,`${environment.SUPABASE_URL}/auth/v1/token?grant_type=password`);
 assert.equal(f.calls[0].headers.apikey,'sb_publishable_test');assert.equal(f.calls[0].headers.Authorization,undefined);
 assert.equal(f.calls[0].cache,'no-store');assert.equal(r.refresh_token,'refresh-secret');assert.ok(Date.parse(r.expires_at)>Date.now());
});
test('session verifies remote user then requires matching live auth.sessions',async()=>{
 const f=fixture(()=>Response.json(user));const r=await f.adapter.verify(jwt());
 assert.equal(r.subject,subject);assert.equal(r.email_verified,true);assert.deepEqual(f.checked,[[subject,sessionID]]);
 assert.equal(f.calls[0].method,'GET');assert.equal(f.calls[0].url,`${environment.SUPABASE_URL}/auth/v1/user`);assert.equal(r.is_admin,undefined);
});
test('forged subject, expired token, wrong issuer and missing session are rejected after Auth check',async()=>{
 for(const claims of [{sub:sessionID},{exp:1},{iss:'https://evil.invalid'},{session_id:undefined}]){
  const f=fixture(()=>Response.json(user));await assert.rejects(()=>f.adapter.verify(jwt(claims)),{code:'unauthorized'});assert.equal(f.checked.length,0);
 }
});
test('revoked session and remote auth failure cannot authenticate',async()=>{
 const f=fixture(()=>Response.json(user),async()=>{throw Object.assign(new Error('revoked'),{code:'unauthorized'});});await assert.rejects(()=>f.adapter.verify(jwt()),{code:'unauthorized'});
 const denied=fixture(()=>Response.json({code:'bad_jwt',message:'sensitive database error'},{status:401}));await assert.rejects(()=>denied.adapter.verify(jwt()),{code:'unauthorized',message:'Please sign in again.'});
});
test('email verification cannot be forged in user_metadata',async()=>{
 const f=fixture(()=>Response.json({...user,email_confirmed_at:null,user_metadata:{email_verified:true,provider:'apple'}}));const r=await f.adapter.verify(jwt());assert.equal(r.email_verified,false);assert.equal(r.auth_method,'email');
});
test('explicit registration fails safely if hosted signup unexpectedly requires verification',async()=>{
 const f=fixture(()=>Response.json(user));await assert.rejects(()=>f.adapter.handle('auth.register',{email:'new@example.com',password:'secret123'}),{code:'registration_unavailable',status:503});
 assert.equal(f.calls[0].url,`${environment.SUPABASE_URL}/auth/v1/signup`);
 assert.equal(f.calls.length,1);
});
test('numeric GoTrue status does not mask the machine-readable email verification error',async()=>{
 const f=fixture(()=>Response.json({code:400,error_code:'email_not_confirmed',msg:'Email not confirmed'},{status:400}));
 await assert.rejects(()=>f.adapter.handle('auth.login',{email:'member@example.com',password:'secret123'}),{code:'email_verification_required',status:403});
});
test('email verification consumes only signup hash and revokes its temporary session',async()=>{
 const f=fixture(c=>c.url.includes('/verify')?Response.json(session()):new Response(null,{status:204}));assert.deepEqual(await f.adapter.handle('auth.verify',{token:'a'.repeat(64)}),{verified:true});
 assert.deepEqual(f.calls[0].body,{token_hash:'a'.repeat(64),type:'signup'});assert.match(f.calls[1].url,/logout\?scope=local$/);
});
test('password reset requires recovery hash, updates using recovery bearer and revokes all sessions',async()=>{
 const f=fixture(c=>c.url.includes('/verify')?Response.json(session()):c.method==='PUT'?Response.json(user):new Response(null,{status:204}));
 assert.deepEqual(await f.adapter.handle('auth.reset',{token:'b'.repeat(64),password:'different123'}),{reset:true});
 assert.equal(f.calls[0].body.type,'recovery');assert.equal(f.calls[1].method,'PUT');assert.deepEqual(f.calls[1].body,{password:'different123'});assert.match(f.calls[2].url,/logout\?scope=global$/);
});
test('failed password update still revokes temporary recovery session and preserves update failure',async()=>{
 const f=fixture(c=>c.url.includes('/verify')?Response.json(session()):c.method==='PUT'?Response.json({code:'weak_password'},{status:400}):new Response(null,{status:204}));
 await assert.rejects(()=>f.adapter.handle('auth.reset',{token:'b'.repeat(64),password:'different123'}),{code:'weak_password'});
 assert.match(f.calls.at(-1).url,/logout\?scope=local$/);
});
test('Apple linking uses id_token link_identity against current bearer and forbids account replacement',async()=>{
 const f=fixture(c=>c.method==='GET'?Response.json(user):Response.json(session()));await f.adapter.handle('auth.apple.link',{identity_token:'apple-token',authorization_code:'apple-code',nonce:'raw-nonce'},jwt());
 const call=f.calls.find(c=>c.method==='POST');assert.equal(call.url,`${environment.SUPABASE_URL}/auth/v1/token?grant_type=id_token`);assert.deepEqual(call.body,{provider:'apple',id_token:'apple-token',nonce:'raw-nonce',link_identity:true});assert.match(call.headers.Authorization,/^Bearer /);
 const wrong=fixture(c=>c.method==='GET'?Response.json(user):Response.json({...session(),user:{...user,id:sessionID}}));await assert.rejects(()=>wrong.adapter.handle('auth.apple.link',{identity_token:'apple-token',nonce:'raw-nonce'},jwt()),{code:'account_mismatch'});
});
test('Apple linking rejects old or non-password sessions even if client skips reauthentication',async()=>{
 for(const amr of [[{method:'password',timestamp:1}],[{method:'oauth',timestamp:Math.floor(Date.now()/1000)}]]){
 const f=fixture(()=>Response.json(user));await assert.rejects(()=>f.adapter.handle('auth.apple.link',{identity_token:'apple-token',nonce:'raw-nonce'},jwt({amr})),{code:'reauthentication_required'});
 }
});
test('refresh uses only refresh_token; wrong inputs never reach Auth',async()=>{
 const f=fixture(()=>Response.json(session()));await f.adapter.handle('auth.refresh',{refresh_token:'refresh-secret'});assert.match(f.calls[0].url,/grant_type=refresh_token$/);
 for(const [action,payload] of [['auth.register',{email:'bad',password:'short'}],['auth.verify',{token:'invalid'}],['auth.reset',{token:'c'.repeat(64),password:'short'}]])await assert.rejects(()=>f.adapter.handle(action,payload),{code:'invalid_request'});
 assert.equal(f.calls.length,1);
});
test('upstream errors are sanitized; uncertain reset is never reported as success',async()=>{
 const f=fixture(()=>Response.json({msg:'secret upstream details',code:'unexpected_failure'},{status:500}));await assert.rejects(()=>f.adapter.handle('auth.login',{email:'member@example.com',password:'secret123'}),{code:'auth_unavailable',message:'Authentication is temporarily unavailable.'});
});

test('continue signs existing members in without any lookup or enrollment',async()=>{
 const f=fixture(()=>Response.json(session()));
 const result=await f.adapter.handle('auth.continue',{email:'member@example.com',password:'secret123'});
 assert.equal(result.user.id,subject);assert.equal(f.calls.length,1);assert.match(f.calls[0].url,/grant_type=password$/);assert.deepEqual(f.lookedUp,[]);
});
test('unknown email routes to registration only after password rejection and never enrolls',async()=>{
 const f=fixture(c=>c.url.includes('/token?')?Response.json({error_code:'invalid_credentials'},{status:400}):Response.json(session()));
 const result=await f.adapter.handle('auth.continue',{email:' new@example.com ',password:'secret123'});
 assert.deepEqual(result,{registration_required:true});assert.deepEqual(f.lookedUp,['new@example.com']);assert.equal(f.calls.length,1);assert.match(f.calls[0].url,/grant_type=password$/);
});
test('default existence lookup calls only the service RPC and never forwards the password or server key to public Auth',async()=>{
 const previousDeno=globalThis.Deno,previousFetch=globalThis.fetch,publicCalls=[],serviceCalls=[];
 try{
  globalThis.Deno={env:{get:name=>({SUPABASE_URL:environment.SUPABASE_URL,SUPABASE_SECRET_KEY:'sb_secret_test'})[name]}};
  globalThis.fetch=async(url,options)=>{serviceCalls.push({url:String(url),...options,body:JSON.parse(options.body)});return Response.json({exists:false});};
  const adapter=createAuthAdapter({environment,fetch:async(url,options)=>{publicCalls.push({url:String(url),...options});return Response.json({error_code:'invalid_credentials'},{status:400});}});
  assert.deepEqual(await adapter.handle('auth.continue',{email:'new@example.com',password:'secret123'}),{registration_required:true});
  assert.equal(publicCalls.length,1);assert.match(publicCalls[0].url,/grant_type=password$/);assert.equal(publicCalls[0].headers.apikey,'sb_publishable_test');
  assert.equal(serviceCalls.length,1);assert.equal(serviceCalls[0].url,`${environment.SUPABASE_URL}/rest/v1/rpc/app_auth_email_exists`);assert.deepEqual(serviceCalls[0].body,{p_email:'new@example.com'});assert.equal(serviceCalls[0].headers.apikey,'sb_secret_test');assert.equal(serviceCalls[0].cache,'no-store');
 }finally{globalThis.Deno=previousDeno;globalThis.fetch=previousFetch;}
});
test('existing email with wrong password keeps the safe credentials error without signup or mutation',async()=>{
 const f=fixture(c=>c.url.includes('/token?')?Response.json({error_code:'invalid_credentials'},{status:400}):Response.json(session()),undefined,async()=>true);
 await assert.rejects(()=>f.adapter.handle('auth.continue',{email:'member@example.com',password:'wrong-password'}),{code:'invalid_credentials',message:'The email or password is incorrect. Check your details or use Forgot password.'});
 assert.deepEqual(f.lookedUp,['member@example.com']);assert.equal(f.calls.length,1);assert.match(f.calls[0].url,/grant_type=password$/);
});
test('continue never looks up or enrolls after network, throttling, disabled or invalid-request errors',async()=>{
 for(const [status,error_code] of [[429,'over_email_send_rate_limit'],[500,'unexpected_failure'],[400,'user_banned'],[422,'validation_failed']]){
  const f=fixture(()=>Response.json({error_code},{status}));
  await assert.rejects(()=>f.adapter.handle('auth.continue',{email:'member@example.com',password:'secret123'}));assert.equal(f.calls.length,1);assert.deepEqual(f.lookedUp,[]);
 }
 const failed=fixture(()=>{throw new TypeError('network unavailable');});
 await assert.rejects(()=>failed.adapter.handle('auth.continue',{email:'new@example.com',password:'secret123'}),{code:'auth_unavailable'});assert.deepEqual(failed.lookedUp,[]);assert.equal(failed.calls.length,1);
});
test('continue preserves short legacy passwords and defers new password validation to explicit signup',async()=>{
 const accepted=fixture(()=>Response.json(session()));assert.equal((await accepted.adapter.handle('auth.continue',{email:'member@example.com',password:'legacy'})).user.id,subject);
 const denied=fixture(()=>Response.json({error_code:'invalid_credentials'},{status:400}));assert.deepEqual(await denied.adapter.handle('auth.continue',{email:'new@example.com',password:'short'}),{registration_required:true});assert.equal(denied.calls.length,1);
});
test('failed or malformed email lookup cannot offer registration or leak upstream details',async()=>{
 for(const emailExists of [async()=>{throw new Error('sensitive database failure');},async()=>undefined,async()=>({exists:false}),async()=>'false']){
  const f=fixture(()=>Response.json({error_code:'invalid_credentials'},{status:400}),undefined,emailExists);
  await assert.rejects(()=>f.adapter.handle('auth.continue',{email:'new@example.com',password:'secret123'}),{code:'auth_unavailable',status:503,message:'Authentication is temporarily unavailable.'});assert.equal(f.calls.length,1);
 }
});
test('explicit registration alone enrolls through public signup and returns a real session',async()=>{
 const f=fixture(()=>Response.json(session()));const result=await f.adapter.handle('auth.register',{email:'new@example.com',password:'secret123'});
 assert.equal(result.user.id,subject);assert.equal(result.refresh_token,'refresh-secret');assert.equal(result.verification_required,undefined);
 assert.equal(f.calls.length,1);assert.match(f.calls[0].url,/signup$/);assert.deepEqual(f.calls[0].body,{email:'new@example.com',password:'secret123'});assert.equal(f.calls[0].headers.apikey,'sb_publishable_test');assert.equal(f.calls[0].headers.Authorization,undefined);assert.deepEqual(f.lookedUp,[]);
});
test('duplicate explicit signup stays incorrect credentials without changing an existing password',async()=>{
 for(const code of ['user_already_exists','email_exists','identity_already_exists']){
  const f=fixture(()=>Response.json({error_code:code},{status:422}));
  await assert.rejects(()=>f.adapter.handle('auth.register',{email:'member@example.com',password:'wrong-password'}),{code:'invalid_credentials'});
  assert.equal(f.calls.length,1);assert.equal(f.calls[0].method,'POST');assert.match(f.calls[0].url,/signup$/);
 }
});
test('continue never creates another account for a legacy unconfirmed login',async()=>{
 const f=fixture(()=>Response.json({code:400,error_code:'email_not_confirmed'},{status:400}));
 await assert.rejects(()=>f.adapter.handle('auth.continue',{email:'new@example.com',password:'secret123'}),{code:'registration_unavailable',status:503});
 assert.equal(f.calls.length,1);assert.deepEqual(f.lookedUp,[]);
});
test('explicit registration explains weak passwords instead of reporting wrong login credentials',async()=>{
 const f=fixture(()=>Response.json({error_code:'weak_password'},{status:422}));
 await assert.rejects(()=>f.adapter.handle('auth.register',{email:'new@example.com',password:'secret123'}),{code:'weak_password'});
 assert.equal(f.calls.length,1);
});
test('explicit registration distinguishes email delivery throttling from password failure',async()=>{
 const f=fixture(()=>Response.json({error_code:'over_email_send_rate_limit'},{status:429}));
 await assert.rejects(()=>f.adapter.handle('auth.register',{email:'new@example.com',password:'secret123'}),{code:'email_rate_limited',status:429});
});
test('existing login rejection is explicit and never changes the account password',async()=>{
 const f=fixture(()=>Response.json({error_code:'invalid_credentials'},{status:400}));
 await assert.rejects(()=>f.adapter.handle('auth.login',{email:'member@example.com',password:'wrong-password'}),{code:'invalid_credentials'});
 assert.equal(f.calls.length,1);assert.match(f.calls[0].url,/grant_type=password$/);
});
test('short new-account password never reaches explicit signup',async()=>{
 const f=fixture(()=>Response.json(session()));
 await assert.rejects(()=>f.adapter.handle('auth.register',{email:'new@example.com',password:'short'}),{code:'invalid_request'});
 assert.equal(f.calls.length,0);assert.deepEqual(f.lookedUp,[]);
});
