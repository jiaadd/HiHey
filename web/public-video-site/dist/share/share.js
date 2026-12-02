const $ = id => document.getElementById(id);
const id = new URL(location.href).searchParams.get('id');
let active = 0;
let currentMedia = '';
let checking = false;
function hidePost(message) {
  $('post').hidden = true;
  for (const video of $('media').querySelectorAll('video')) { video.pause(); video.removeAttribute('src'); video.load(); }
  $('media').replaceChildren(); currentMedia = ''; $('status').textContent = message;
}
function safeHTTPS(text) { try { const url = new URL(text); return url.protocol === 'https:' && !url.username && !url.password ? url.href : null; } catch { return null; } }
async function load(quiet = false) {
  if (checking) return;
  checking = true;
  const version = ++active;
  if (!quiet) hidePost('Loading shared video…');
  try {
    if (!/^[0-9a-f-]{36}$/i.test(id || '')) throw Error('This shared post is unavailable.');
    const api = safeHTTPS(window.YOGA_CONFIG.apiURL);
    if (!api || !window.YOGA_CONFIG.publishableKey) throw Error('Public sharing has not been configured yet.');
    const response = await fetch(api, {method:'POST', cache:'no-store', credentials:'omit', signal:AbortSignal.timeout(15000), headers:{'Content-Type':'application/json',apikey:window.YOGA_CONFIG.publishableKey}, body:JSON.stringify({action:'posts.publicShare',payload:{id}})});
    const result = await response.json();
    if (!response.ok || result.error) throw Error(result.error?.message || 'This shared post is unavailable.');
    if (version !== active) return;
    const post = result.data;
    $('author').textContent = post.author?.display_name || 'Community member';
    $('body').textContent = post.body || '';
    const mediaURL = safeHTTPS(post.media_url);
    // Keep current playback only after the same video has been reauthorized.
    if (mediaURL && !currentMedia) {
      const media = document.createElement(post.kind === 'video' ? 'video' : 'img');
      media.src = mediaURL;
      if (media.tagName === 'VIDEO') { media.controls = true; media.playsInline = true; media.preload = 'metadata'; }
      else media.alt = 'Shared yoga post';
      $('media').append(media);
      currentMedia = id;
    }
    $('open').href = 'yoga-community://share/' + encodeURIComponent(id);
    const store = safeHTTPS(window.YOGA_CONFIG.appStoreURL);
    if (store && new URL(store).hostname === 'apps.apple.com') { $('store').href = store; $('store').hidden = false; }
    $('post').hidden = false; $('status').textContent = '';
  } catch (error) { if (version === active) hidePost(error.name === 'TimeoutError' ? 'Connection timed out. Please refresh.' : error.message); }
  finally { checking = false; }
}
$('retry').onclick = () => load();
// Revoke an already-open page as well as new visits. Never retain posts or
// signed media in localStorage, IndexedDB, service workers or an HTTP cache.
setInterval(() => { if (!document.hidden) load(true); }, 15000);
document.addEventListener('visibilitychange', () => { if (document.hidden) hidePost('Return to check this shared video.'); else load(); });
load();
