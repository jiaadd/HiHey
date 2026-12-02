import { AppError, failResponse, isUUID, social } from '../_shared/backend.ts';
import { hydrate } from '../_shared/media.ts';
import type { Row } from '../_shared/backend.ts';

export function escapeHTML(value: unknown): string {
  return String(value ?? '').replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]!));
}
export function appPostURL(id: string): string {
  if (!isUUID(id)) throw new AppError('invalid_request', 'A post is required.');
  return `yoga-community://share/${id}`;
}
export async function handleShare(req: Request): Promise<Response> {
  try {
    const id = new URL(req.url).searchParams.get('id');
    if (req.method !== 'GET' || !isUUID(id)) throw new AppError('not_found', 'This shared post is unavailable.', 404);
    // Always authorize as a guest: members-only material is never rendered.
    const post = await hydrate(await social(null, 'share.public', { id }), null) as Row;
    const author = post.author as Row;
    const media = typeof post.media_url === 'string' ? post.kind === 'video'
      ? `<video controls playsinline preload="metadata" src="${escapeHTML(post.media_url)}"></video>`
      : `<img alt="Shared yoga post" src="${escapeHTML(post.media_url)}">` : '';
    const html = `<!doctype html><html lang="en"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>Yoga community</title><style>body{font:18px system-ui;margin:0;background:#f5efff;color:#222}main{max-width:720px;margin:48px auto;padding:28px;background:white;border-radius:28px}p{white-space:pre-wrap;overflow-wrap:anywhere}img,video{width:100%;max-height:75vh;object-fit:contain;border-radius:18px}a{color:#7042b6}</style><main><h1>Yoga community</h1><h2>${escapeHTML(author.display_name)}</h2><p>${escapeHTML(post.body)}</p>${media}<p><a href="${escapeHTML(appPostURL(id))}">Open in Yoga</a></p></main></html>`;
    return new Response(html, { headers: { 'Content-Type': 'text/html; charset=utf-8', 'Cache-Control': 'no-store, private, max-age=0', 'Content-Security-Policy': "default-src 'none'; img-src https:; media-src https:; style-src 'unsafe-inline'; base-uri 'none'; frame-ancestors 'none'", 'X-Content-Type-Options': 'nosniff', 'Referrer-Policy': 'no-referrer' } });
  } catch (error) { return failResponse(error); }
}
if (import.meta.main) Deno.serve(handleShare);
