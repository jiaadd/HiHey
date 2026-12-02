
// Supabase credentials stay in this page's memory only.
let accessToken='',refreshToken='',apiKey='',sessionVersion=0,refreshTask=null,loadVersion=0;
const $=id=>document.getElementById(id);
const endpoint=window.YOGA_CONFIG.apiURL;
const commentsNavigation=document.createElement('button');commentsNavigation.textContent='Comments';commentsNavigation.dataset.page='comments';
document.querySelector('[data-page="posts"]').after(commentsNavigation);
function clearSession(){sessionVersion++;loadVersion++;accessToken='';refreshToken='';refreshTask=null;$('content').replaceChildren();$('navigation').hidden=true;$('login').hidden=false;}
function acceptSession(result){if(!result?.access_token||!result?.refresh_token)throw Error('The sign-in session was not returned.');accessToken=result.access_token;refreshToken=result.refresh_token;}
async function refreshSession(){
 if(refreshTask)return refreshTask;
 const version=sessionVersion,token=refreshToken;
 const task=(async()=>{try{const result=await api('auth.refresh',{refresh_token:token},false);if(version!==sessionVersion)throw Error('Your session changed. Please try again.');acceptSession(result);}catch(error){if(version===sessionVersion)clearSession();throw error;}})();
 refreshTask=task;
 try{await task;}finally{if(refreshTask===task)refreshTask=null;}
}
async function api(action,payload={},allowRefresh=true){
 if(!endpoint||!apiKey)throw Error('The administration service has not been configured.');
 const version=sessionVersion;
 const response=await fetch(endpoint,{method:'POST',cache:'no-store',headers:{'Content-Type':'application/json','apikey':apiKey,...(accessToken?{'Authorization':'Bearer '+accessToken}:{})},body:JSON.stringify({action,payload})});
 const body=await response.json();
 if(version!==sessionVersion)throw Error('Your session changed. Please try again.');
 if(!response.ok||body.error){
  const expired=['unauthorized','session_expired','token_expired'].includes(body.error?.code);
  if(allowRefresh&&!action.startsWith('auth.')&&expired&&refreshToken){await refreshSession();if(version!==sessionVersion)throw Error('Your session changed. Please try again.');return api(action,payload,false);}
  if(expired&&!action.startsWith('auth.'))clearSession();
  throw Error(body.error?.message||'The request failed.');
 }
 return body.data;
}
function status(text){$('status').textContent=text;}
function element(name,text){const node=document.createElement(name);if(text!==undefined)node.textContent=text;return node;}
function button(text,handler){const node=element('button',text);node.onclick=()=>run(async()=>{node.disabled=true;try{await handler();}finally{node.disabled=false;}});return node;}
async function run(work){try{status('Loading…');await work();status('Updated from the server.');}catch(error){status(error.message);}}
function field(parent,label,type='text'){const holder=element('label',label),input=element('input');input.type=type;holder.append(input);parent.append(holder);return input;}
function inspect(parent,row){parent.append(element('pre',JSON.stringify(row,null,2)));}
$('signin').onclick=()=>run(async()=>{$('signin').disabled=true;try{clearSession();apiKey=window.YOGA_CONFIG.publishableKey;let result;try{result=await api('auth.login',{email:$('email').value.trim(),password:$('password').value});}finally{$('password').value='';}acceptSession(result);try{await api('admin.overview');}catch(error){try{await api('auth.logout');}catch{}clearSession();throw error;}$('login').hidden=true;$('navigation').hidden=false;await load('overview');}finally{$('signin').disabled=false;}});
$('logout').onclick=()=>run(async()=>{$('logout').disabled=true;try{await api('auth.logout');}finally{clearSession();$('logout').disabled=false;}});
for(const node of document.querySelectorAll('[data-page]'))node.onclick=()=>run(()=>load(node.dataset.page));
function ensureSession(version){if(version!==sessionVersion)throw Error('Your session changed. Please try again.');}
async function uploadAsset(file,purpose,version){
 const media=await api('media.prepare',{purpose,content_type:file.type,byte_count:file.size});ensureSession(version);
 const response=await fetch(media.upload_url,{method:'PUT',headers:{'Content-Type':file.type,'Cache-Control':'no-store'},body:file,cache:'no-store'});
 ensureSession(version);if(!response.ok)throw Error('Upload failed. Select the file and retry.');
 const ready=await api('media.complete',{id:media.id});ensureSession(version);return ready.id;
}
function courseEditor(row={},onSave){
 const section=element('section');section.append(element('h2',row.id?'Edit class':'Upload a licensed class'));
 const title=field(section,'Title'),description=field(section,'Description'),duration=field(section,'Duration in seconds','number'),price=field(section,'Diamond price (0 = free)','number');
 title.value=row.title||'';description.value=row.description||'';duration.value=row.duration_seconds||'';duration.min='1';duration.step='1';
 price.value=row.price_diamonds??0;price.min='0';price.max='9007199254740991';price.step='1';
 const video=field(section,row.id?'Replace video (optional)':'MP4 or MOV file','file');video.accept='video/mp4,video/quicktime';
 const thumbnail=field(section,'Class image (optional)','file');thumbnail.accept='image/jpeg,image/png,image/webp';
 const statusLabel=element('label','Visibility'),visibility=element('select');for(const state of ['draft','published','hidden']){const option=element('option',state);option.value=state;visibility.append(option);}visibility.value=row.status||'draft';statusLabel.append(visibility);section.append(statusLabel);
 const courseID=row.id||crypto.randomUUID();let mediaID=row.media_id||null,thumbnailID=row.thumbnail_media_id||null,uploadedVideo=null,uploadedThumbnail=null;
 async function save(state){
  const version=sessionVersion,seconds=Number(duration.value),diamonds=Number(price.value);
  if(!title.value.trim()||!Number.isInteger(seconds)||seconds<1)throw Error('Enter a title and duration in whole seconds.');
  if(!price.value.trim()||!Number.isSafeInteger(diamonds)||diamonds<0)throw Error('Enter a diamond price in whole numbers, or 0 for a free class.');
  const file=video.files[0],image=thumbnail.files[0];
  if(!mediaID&&!file)throw Error('Select a licensed class video.');
  if(file&&uploadedVideo!==file){mediaID=await uploadAsset(file,'course_video',version);uploadedVideo=file;}
  if(image&&uploadedThumbnail!==image){thumbnailID=await uploadAsset(image,'course_thumbnail',version);uploadedThumbnail=image;}
  ensureSession(version);
  await api('admin.course.save',{id:courseID,title:title.value.trim(),description:description.value,duration_seconds:seconds,price_diamonds:diamonds,media_id:mediaID,thumbnail_media_id:thumbnailID,status:state});
  ensureSession(version);await onSave();
 }
 section.append(button('Save changes',()=>save(visibility.value)),button('Publish',()=>save('published')));
 if(row.id)section.append(button('Take class offline',()=>save('hidden')));
 section.append(element('small','A price of 0 keeps this class free. Paid classes unlock once per account with diamonds; existing owners keep their access after price changes. Only the owner of the selected video and image can save this class. Published classes appear in the app.'));
 return section;
}
async function reportDetail(article,id){
 const result=await api('admin.report.get',{id});
 const previous=article.querySelector('[data-report-detail]');if(previous)previous.remove();
 const detail=element('section');detail.dataset.reportDetail='true';detail.append(element('h3','Reported content'));inspect(detail,result.target||{unavailable:true});
 for(const attachment of result.attachments||[]){
  const url=new URL(attachment.url);if(url.protocol!=='https:')continue;
  const type=attachment.content_type||'',media=element(type.startsWith('image/')?'img':type.startsWith('audio/')?'audio':'video');
  media.src=url.href;media.style.maxWidth='100%';if(media.tagName!=='IMG'){media.controls=true;media.preload='metadata';}else media.alt='Reported attachment';detail.append(media);
 }
 if(result.target&&result.report?.target_type==='comment'&&result.target.status!=='deleted'){
  detail.append(button('Hide this comment',async()=>{await api('admin.comment.hide',{id:result.target.id});await reportDetail(article,id);}));
 }
 if(result.target&&result.report?.target_type==='course'&&result.target.status!=='hidden'){
  detail.append(button('Take this class offline',async()=>{await api('admin.course.hide',{id:result.target.id});await reportDetail(article,id);}));
 }
 article.append(detail);
}
async function load(page,query={},append=false){
 const ticket=++loadVersion,content=$('content');
 if(!append)content.replaceChildren();
 if(page==='config'){
  const current=await api('app.config');if(ticket!==loadVersion)return;
  const section=element('section'),inputs={};for(const name of ['share_base_url']){inputs[name]=field(section,name,'url');inputs[name].value=current[name]||'';}
  section.append(button('Save links',async()=>{const payload={};for(const [key,input]of Object.entries(inputs))payload[key]=input.value.trim()||null;await api('admin.config.update',payload);}));content.append(section);return;
 }
 if(['reports','posts','comments'].includes(page))query={status:page==='reports'?'open':'pending_review',...query};
 const result=await api('admin.'+page,query);if(ticket!==loadVersion)return;
 if(page==='overview'){inspect(content,result);return;}
 if(!append&&['reports','posts','comments'].includes(page)){
  const states=page==='reports'?['open','reviewed','dismissed','all']:page==='comments'?['pending_review','published','hidden','deleted','all']:['pending_review','published','hidden','draft','deleted','all'];
  const section=element('section'),label=element('label','Status'),filter=element('select');for(const state of states){const option=element('option',state.replaceAll('_',' '));option.value=state;filter.append(option);}filter.value=query.status;
  filter.onchange=()=>run(()=>load(page,{status:filter.value}));label.append(filter);section.append(label);content.append(section);
 }
 if(!append&&page==='courses')content.append(courseEditor({},()=>load('courses')));
 let list=append?document.getElementById('records'):null;if(!list){list=element('div');list.id='records';content.append(list);}
 const previousMore=document.getElementById('more-records');if(previousMore)previousMore.remove();
 if(!append&&!(result.items||[]).length)list.append(element('p','No matching records.'));
 for(const row of result.items||[]){
  const article=element('article');inspect(article,row);
  if(page==='reports')article.append(button('Review reported content',()=>reportDetail(article,row.id)),button('Mark reviewed',async()=>{await api('admin.report.update',{id:row.id,status:'reviewed'});await load(page,{status:query.status});}),button('Dismiss',async()=>{await api('admin.report.update',{id:row.id,status:'dismissed'});await load(page,{status:query.status});}));
  if(page==='posts'){
   if(row.status==='pending_review')article.append(button('Approve',async()=>{await api('admin.post.approve',{id:row.id});await load(page,{status:query.status});}));
   if(row.status!=='deleted')article.append(button(row.kind==='video'?'Reject / hide and refund the charge':'Reject / hide',async()=>{await api('admin.post.reject',{id:row.id});await load(page,{status:query.status});}));
  }
  if(page==='comments'){
   if(row.status==='pending_review')article.append(button('Approve comment',async()=>{await api('admin.comment.approve',{id:row.id});await load(page,{status:query.status});}));
   if(!['deleted','hidden'].includes(row.status))article.append(button('Hide comment',async()=>{await api('admin.comment.hide',{id:row.id});await load(page,{status:query.status});}));
  }
  if(page==='courses')article.append(button('Edit / publish class',async()=>{const old=article.querySelector('[data-course-editor]');if(old)old.remove();const editor=courseEditor(row,()=>load('courses'));editor.dataset.courseEditor='true';article.append(editor);}));
  if(page==='users')article.append(button(row.state==='banned'?'Remove ban':'Ban account',async()=>{await api('admin.user.ban',{id:row.id,enabled:row.state!=='banned'});await load(page);}));
  list.append(article);
 }
 if(result.next_cursor){const more=button('Load more',()=>load(page,{...query,cursor:result.next_cursor},true));more.id='more-records';content.append(more);}
}
