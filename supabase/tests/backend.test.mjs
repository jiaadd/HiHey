import test from 'node:test';
import assert from 'node:assert/strict';
import { validateMedia, hasMediaSignature, hydrate } from '../functions/_shared/media.ts';
import { parseMovieMetadata } from '../functions/_shared/media-probe.ts';
import { appPostURL, escapeHTML } from '../functions/public-share/index.ts';
import { handleRequest } from '../functions/app-api/index.ts';
import { readBody, requireJobSecret } from '../functions/_shared/backend.ts';

const settings = new Map();
globalThis.Deno = { env: { get: name => settings.get(name) } };
test('image upload rejects HTML disguised as image', () => {
  assert.equal(hasMediaSignature(new TextEncoder().encode('<script>evil</script>'),'image/jpeg'),false);
  assert.throws(()=>validateMedia({purpose:'avatar',content_type:'image/svg+xml',byte_count:100}));
});
test('receipt requests have a bounded larger body while other actions keep their limit',async()=>{
 const request=action=>new Request('https://test.local',{method:'POST',body:JSON.stringify({action,payload:{receipt:'a'.repeat(140000)}})});
 assert.equal((await readBody(request('wallet.confirm'))).action,'wallet.confirm');
 await assert.rejects(()=>readBody(request('posts.publish')),{code:'invalid_request',status:413});
 await assert.rejects(()=>readBody(new Request('https://test.local',{method:'POST',body:JSON.stringify({action:'wallet.confirm',payload:{receipt:'a'.repeat(786432)}})})),{code:'invalid_request',status:413});
 assert.doesNotThrow(()=>validateMedia({purpose:'profile_cover',content_type:'image/jpeg',byte_count:1024}));
 assert.throws(()=>validateMedia({purpose:'profile_cover',content_type:'video/mp4',byte_count:1024}));
});
test('upload rejects wrong purpose MIME and resource exhaustion sizes',()=>{
  assert.throws(()=>validateMedia({purpose:'chat_audio',content_type:'video/mp4',byte_count:100}));
  assert.throws(()=>validateMedia({purpose:'video',content_type:'video/mp4',byte_count:104857601}));
  assert.throws(()=>validateMedia({purpose:'avatar',content_type:'image/png',byte_count:1.1}));
  assert.doesNotThrow(()=>validateMedia({purpose:'chat_video',content_type:'video/quicktime',byte_count:1000}));
});
test('profile hydration preserves the avatar version while issuing fresh authorized URLs',async()=>{
 const previous=globalThis.fetch;
 const actor='12345678-1234-4123-8123-123456789abc';
 const avatar='10000000-0000-4000-8000-000000000001';
 const changedAvatar='10000000-0000-4000-8000-000000000002';
 let signature=0;
 settings.set('SUPABASE_URL','https://example.supabase.co');settings.set('SUPABASE_SECRET_KEY','sb_secret_test');
 globalThis.fetch=async(url,options)=>{
  if(String(url).endsWith('/app_rpc')){
   const request=JSON.parse(options.body);
   assert.equal(request.p_actor,actor);assert.equal(request.p_action,'media.access');
   return Response.json({path:`${actor}/${request.p_payload.id}`});
  }
  if(String(url).includes('/storage/v1/object/sign/'))return Response.json({signedURL:`/object/sign/community-private/avatar?token=fresh-${++signature}`});
  throw Error('Unexpected hydration service call');
 };
 try{
  const original=await hydrate({peer:{display_name:'Member',avatar_media_id:avatar}},actor);
  const refreshed=await hydrate({peer:{display_name:'Member',avatar_media_id:avatar}},actor);
  const changed=await hydrate({peer:{display_name:'Member',avatar_media_id:changedAvatar}},actor);
  assert.equal(original.peer.avatar_media_id,avatar);
  assert.equal(refreshed.peer.avatar_media_id,avatar);
  assert.notEqual(original.peer.avatar_url,refreshed.peer.avatar_url);
  assert.equal(changed.peer.avatar_media_id,changedAvatar);
  assert.notEqual(changed.peer.avatar_media_id,original.peer.avatar_media_id);
 }finally{globalThis.fetch=previous;settings.clear();}
});
test('public shared body is escaped as text',()=>assert.equal(escapeHTML('<img src=x onerror="evil()">'), '&lt;img src=x onerror=&quot;evil()&quot;&gt;'));
test('shared posts open the revocable native share route',()=>assert.equal(appPostURL('12345678-1234-4123-8123-123456789abc'),'yoga-community://share/12345678-1234-4123-8123-123456789abc'));
test('worker secret fails closed when missing or wrong',async()=>{
  await assert.rejects(()=>requireJobSecret(new Request('https://test.local')),{code:'configuration_required'});
  settings.set('WORKER_SECRET','local-test-only');
  await assert.rejects(()=>requireJobSecret(new Request('https://test.local',{headers:{authorization:'Bearer incorrect'}})),{code:'unauthorized'});
  await requireJobSecret(new Request('https://test.local',{headers:{authorization:'Bearer local-test-only'}}));
  settings.clear();
});
test('guest cannot call internal media authorization or send messages',async()=>{
  for(const action of ['media.access','messages.send','admin.overview']){
    const response=await handleRequest(new Request('https://test.local/app-api',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({action,payload:{}})}));
    assert.equal(response.status,401);assert.equal((await response.json()).error.code,'unauthorized');
  }
});
test('untrusted browser origins cannot invoke the service',async()=>{
  const response=await handleRequest(new Request('https://test.local/app-api',{method:'POST',headers:{origin:'https://attacker.invalid'},body:'{}'}));
  assert.equal(response.status,403);
});
test('malformed JSON returns a client error rather than a false service failure',async()=>{
 const response=await handleRequest(new Request('https://test.local/app-api',{method:'POST',body:'{bad json'}));
 assert.equal(response.status,400);assert.equal((await response.json()).error.code,'invalid_request');
});
function box(type,...pieces){const body=Buffer.concat(pieces);const head=Buffer.alloc(8);head.writeUInt32BE(body.length+8);head.write(type,4);return Buffer.concat([head,body]);}
function fixture(codec='avc1'){
 const mvhd=Buffer.alloc(20);mvhd.writeUInt32BE(1000,12);mvhd.writeUInt32BE(12000,16);
 const tkhd=Buffer.alloc(84);tkhd.writeUInt32BE(1080*65536,76);tkhd.writeUInt32BE(1920*65536,80);
 const hdlr=Buffer.alloc(12);hdlr.write('vide',8);
 const stsd=Buffer.alloc(8);stsd.writeUInt32BE(1,4);
 return box('moov',box('mvhd',mvhd),box('trak',box('tkhd',tkhd),box('mdia',box('hdlr',hdlr),box('minf',box('stbl',box('stsd',stsd,box(codec,Buffer.alloc(8))))))));
}
test('MP4 probe reads actual moov duration and dimensions',()=>assert.deepEqual(parseMovieMetadata(fixture()),{duration_seconds:12,width:1080,height:1920}));
test('MP4 probe rejects unsupported codec and malformed box sizes',()=>{
 assert.throws(()=>parseMovieMetadata(fixture('hvc1')));
 const broken=fixture();broken.writeUInt32BE(0x7fffffff,0);assert.throws(()=>parseMovieMetadata(broken));
});
