import test from 'node:test';
import assert from 'node:assert/strict';
import { handleRequest } from '../functions/app-api/index.ts';
const actor='12345678-1234-4123-8123-123456789abc',id='87654321-4321-4123-8123-123456789abc';
const origin='https://example.supabase.co';
const token=`e30.${Buffer.from(JSON.stringify({sub:actor,session_id:id,iss:`${origin}/auth/v1`,aud:'authenticated',exp:Math.floor(Date.now()/1000)+600})).toString('base64url')}.auth-verified`;
const settings=new Map([['SUPABASE_URL',origin],['SUPABASE_PUBLISHABLE_KEY','sb_publishable_test'],['SUPABASE_SECRET_KEY','sb_secret_test']]);
globalThis.Deno={env:{get:key=>settings.get(key)}};
const post=(action,payload={},signedIn=true)=>new Request(`${origin}/functions/v1/app-api`,{method:'POST',headers:{'Content-Type':'application/json',...(signedIn?{Authorization:`Bearer ${token}`}:{})},body:JSON.stringify({action,payload})});
async function service(work,report={report:{id},target:{id:'1',body:'Reported only'},_report_attachments:[{attachment_id:id,path:`${actor}/${id}`,content_type:'image/jpeg'}]}) {
 const before=globalThis.fetch,calls=[];
 globalThis.fetch=async(url,init)=>{
  const body=init?.body?JSON.parse(init.body):{};calls.push({url:String(url),body});
  if(String(url).endsWith('/auth/v1/user'))return Response.json({id:actor,email_confirmed_at:'2026-01-01T00:00:00Z',app_metadata:{provider:'email'}});
  if(String(url).endsWith('/app_auth_session'))return Response.json({active:true});
  if(String(url).endsWith('/app_identity'))return Response.json({id:actor});
  if(String(url).endsWith('/app_economy'))return Response.json({gift_id:'rose',quantity:1,balance:50,status:'succeeded'});
  if(String(url).endsWith('/app_admin'))return Response.json(report);
  if(String(url).endsWith('/app_rpc'))return Response.json(body.p_action==='media.access'?{path:`${actor}/${body.p_payload.id}`,expires_in:60}:report);
  if(String(url).includes('/storage/v1/object/sign/community-private/'))return Response.json({signedURL:`/object/sign/community-private/${actor}/${id}?token=synthetic`});
  throw Error('Unexpected operation: '+url);
 };
 try { await work(calls); } finally { globalThis.fetch=before; }
}
test('retired gifts and inventory never reach a balance-changing service call',()=>service(async calls=>{
 for(const signedIn of [false,true])for(const action of ['inventory.buy','inventory.list','gifts.send','gifts.list','gifts.received']) {
  const response=await handleRequest(post(action,{post_id:id,gift_id:'rose',request_id:id,max_diamonds:50,payment_source:'diamonds'},signedIn));
  assert.equal(response.status,410);assert.equal((await response.json()).error.code,'feature_removed');
 }
 assert.equal(calls.length,0);
}));
test('retired device and notification routes do not register tokens or preferences',()=>service(async calls=>{
 for(const action of ['devices.register','devices.unregister']) {
  const response=await handleRequest(post(action,{token:'a'.repeat(64),environment:'sandbox'}));
  assert.equal(response.status,410);assert.equal((await response.json()).error.code,'feature_removed');
 }
 const response=await handleRequest(post('settings.update',{notifications_enabled:true}));
 assert.equal(response.status,410);assert.equal((await response.json()).error.code,'feature_removed');
 assert.equal(calls.length,0);
}));
test('report review signs only server-associated attachments and strips internal storage paths',()=>service(async calls=>{
 const response=await handleRequest(post('admin.report.get',{id}));assert.equal(response.status,200);
 const {data}=await response.json();assert.equal(data.target.body,'Reported only');assert.equal('_report_attachments'in data,false);
 assert.equal(data.attachments.length,1);assert.equal(data.attachments[0].path,undefined);assert.match(data.attachments[0].url,/^https:\/\/example\.supabase\.co\/storage\/v1\/object\/sign\//);
 assert.equal(calls.filter(c=>c.url.endsWith('/app_admin')).length,1);
 assert.equal(calls.filter(c=>c.url.endsWith('/app_rpc')).length,0);
 const signatures=calls.filter(c=>c.url.includes('/storage/v1/object/sign/'));assert.equal(signatures.length,1);assert.equal(signatures[0].body.expiresIn,300);
 const invalid=await handleRequest(post('admin.report.get',{id,media_id:actor}));assert.equal(invalid.status,400);
 assert.equal(calls.filter(c=>c.url.endsWith('/app_admin')).length,1);
}));

test('authorized course management retains existing media IDs through hydration for edit and take-offline',()=>{
 const course={id,title:'Existing class',description:'',duration_seconds:12,status:'draft',media_id:actor,thumbnail_media_id:id};
 return service(async calls=>{
  const response=await handleRequest(post('admin.courses'));assert.equal(response.status,200);
  const {data}=await response.json(),row=data.items[0];
  assert.equal(row.media_id,actor);assert.equal(row.thumbnail_media_id,id);
  assert.ok(row.media_url);assert.ok(row.thumbnail_url);
  const save=await handleRequest(post('admin.course.save',{id:row.id,title:row.title,description:row.description,duration_seconds:row.duration_seconds,media_id:row.media_id,thumbnail_media_id:row.thumbnail_media_id,status:'hidden'}));
  assert.equal(save.status,200);
  const mutation=calls.find(c=>c.body.p_action==='admin.course.save');
  assert.equal(mutation.body.p_payload.media_id,actor);assert.equal(mutation.body.p_payload.thumbnail_media_id,id);assert.equal(mutation.body.p_payload.status,'hidden');
  const publicResponse=await handleRequest(post('courses.list',{},false));assert.equal(publicResponse.status,200);
  const publicRow=(await publicResponse.json()).data.items[0];
  assert.equal('media_id'in publicRow,false);assert.equal('thumbnail_media_id'in publicRow,false);
 },{items:[course],next_cursor:null});
});
