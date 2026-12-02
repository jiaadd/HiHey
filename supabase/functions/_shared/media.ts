import { AppError, env, internal, social } from './backend.ts';
import type { Row } from './backend.ts';
import { probeMovie } from './media-probe.ts';

export function validateMedia(p: Row): void {
  const purpose = String(p.purpose ?? ''), mime = String(p.content_type ?? ''), bytes = Number(p.byte_count);
  const images = ['image/jpeg', 'image/png', 'image/webp'];
  const videos = ['video/mp4', 'video/quicktime'];
  const audio = ['audio/mp4', 'audio/mpeg', 'audio/wav'];
  const allowed = ['avatar', 'profile_cover', 'post', 'chat_image', 'course_thumbnail'].includes(purpose) ? images : ['video', 'chat_video', 'course_video'].includes(purpose) ? videos : purpose === 'chat_audio' ? audio : [];
  const max = images.includes(mime) ? 10 * 1024 * 1024 : audio.includes(mime) ? 20 * 1024 * 1024 : 100 * 1024 * 1024;
  if (!allowed.includes(mime) || !Number.isSafeInteger(bytes) || bytes < 1 || bytes > max) throw new AppError('invalid_media', 'Choose a supported image, MP4/MOV video, or audio file within the size limit.');
}
export function hasMediaSignature(bytes: Uint8Array, mime: string): boolean {
  const ascii = (offset: number, length: number) => new TextDecoder().decode(bytes.slice(offset, offset + length));
  if (mime === 'image/jpeg') return bytes[0] === 0xff && bytes[1] === 0xd8 && bytes[2] === 0xff;
  if (mime === 'image/png') return bytes.length >= 8 && bytes.slice(0, 8).every((x, i) => x === [137,80,78,71,13,10,26,10][i]);
  if (mime === 'image/webp') return ascii(0,4) === 'RIFF' && ascii(8,4) === 'WEBP';
  if (mime === 'audio/wav') return ascii(0,4) === 'RIFF' && ascii(8,4) === 'WAVE';
  if (mime === 'audio/mpeg') return ascii(0,3) === 'ID3' || (bytes[0] === 0xff && (bytes[1] & 0xe0) === 0xe0);
  if (['video/mp4', 'video/quicktime', 'audio/mp4'].includes(mime)) {
    if (ascii(4,4) !== 'ftyp') return false;
    const brands = ascii(8, Math.min(bytes.length - 8, 56));
    return mime === 'video/quicktime' ? brands.includes('qt  ') : /isom|iso[2-9]|mp4[12]|M4A |M4V |avc1/.test(brands);
  }
  return false;
}
const pathFor = (path: string) => path.split('/').map(encodeURIComponent).join('/');
export async function signedPath(path: string, expiresIn = 60): Promise<string> {
  const result = await internal(`/storage/v1/object/sign/community-private/${pathFor(path)}`, { expiresIn }) as Row;
  const signed = String(result.signedURL ?? result.signedUrl ?? '');
  if (!signed.startsWith('/object/sign/')) throw new AppError('service_unavailable', 'The attachment is temporarily unavailable.', 503);
  return `${env('SUPABASE_URL')}/storage/v1${signed}`;
}
export async function prepareMedia(actor: string, p: Row): Promise<Row> {
  validateMedia(p);
  const media = await social(actor, 'media.prepare', p);
  const upload = await internal(`/storage/v1/object/upload/sign/community-private/${pathFor(String(media.path))}`, { upsert: false }) as Row;
  const signed = String(upload.url ?? upload.signedURL ?? upload.signedUrl ?? '');
  if (!signed.startsWith('/object/upload/sign/')) throw new AppError('service_unavailable', 'The upload could not be prepared.', 503);
  return { ...media, upload_url: `${env('SUPABASE_URL')}/storage/v1${signed}` };
}
export async function completeMedia(actor: string, p: Row): Promise<Row> {
  const media = await social(actor, 'media.inspect', { id: p.id });
  const url = await signedPath(String(media.path));
  const response = await fetch(url, { headers: { Range: 'bytes=0-1023' }, cache: 'no-store', redirect: 'error', signal: AbortSignal.timeout(20_000) });
  const size = Number(response.headers.get('content-range')?.split('/').at(-1) ?? response.headers.get('content-length'));
  const reader = response.body?.getReader();
  const prefix = new Uint8Array(1024); let offset = 0;
  if (reader) {
    while (offset < prefix.length) { const { done, value } = await reader.read(); if (done) break; const part = value.subarray(0, prefix.length - offset); prefix.set(part, offset); offset += part.length; }
    await reader.cancel();
  }
  if (!response.ok || size !== Number(media.byte_count) || !hasMediaSignature(prefix.subarray(0, offset), String(media.content_type))) {
    await social(actor, 'media.reject', { id: p.id });
    await removePaths([String(media.path)]);
    throw new AppError('invalid_media', 'The file content or size does not match the upload.');
  }
  const metadata = String(media.content_type).startsWith('video/') ? await probeMovie(url, size) : {};
  const ready = await social(actor, 'media.complete', { id: p.id, verified_bytes: size, verified_type: media.content_type, ...metadata });
  return { id: ready.id, url: await signedPath(String(media.path)) };
}
export async function removePaths(paths: string[]): Promise<void> {
  for (let start = 0; start < paths.length; start += 100) await internal('/storage/v1/object/community-private', { prefixes: paths.slice(start, start + 100) }, 'DELETE');
}
export async function hydrate(data: unknown, actor: string | null): Promise<unknown> {
  if (Array.isArray(data)) return await Promise.all(data.map(x => hydrate(x, actor)));
  if (!data || typeof data !== 'object') return data;
  const result: Row = {};
  for (const [key, value] of Object.entries(data as Row)) {
    if (['media_id', 'avatar_media_id', 'cover_media_id', 'thumbnail_media_id'].includes(key)) {
      const destination = key === 'avatar_media_id' ? 'avatar_url' : key === 'cover_media_id' ? 'cover_url' : key === 'thumbnail_media_id' ? 'thumbnail_url' : 'media_url';
      // The stable public avatar ID lets clients detect profile changes without
      // treating each renewed signed URL as a different image.
      if (['avatar_media_id', 'cover_media_id'].includes(key)) result[key] = typeof value === 'string' ? value : null;
      if (typeof value === 'string') {
        // Authorize each attachment at the time a short-lived URL is issued.
        try { const file = await social(actor, 'media.access', { id: value }); result[destination] = await signedPath(String(file.path), Number(file.expires_in ?? 60)); }
        catch (e) { if (key === 'media_id') throw e; result[destination] = null; }
      } else result[destination] = null;
    } else if (key === 'next_cursor' && value && typeof value === 'object') result[key] = JSON.stringify(value);
    else result[key] = await hydrate(value, actor);
  }
  return result;
}
