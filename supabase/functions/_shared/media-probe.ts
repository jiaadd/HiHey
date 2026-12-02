import { AppError } from './backend.ts';
type Box = { type: string; start: number; end: number; header: number };
export type MediaProbe = { duration_seconds: number; width: number; height: number };
const invalid = () => new AppError('invalid_media', 'The video format, duration, or dimensions could not be verified.');
const ascii = (bytes: Uint8Array, start: number, length: number) => new TextDecoder().decode(bytes.subarray(start, start + length));
function boxes(bytes: Uint8Array, start: number, end: number): Box[] {
  const view = new DataView(bytes.buffer, bytes.byteOffset, bytes.byteLength), result: Box[] = [];
  while (start < end) {
    if (start + 8 > end || result.length > 10000) throw invalid();
    let size = view.getUint32(start), header = 8;
    if (size === 1) { if (start + 16 > end) throw invalid(); size = Number(view.getBigUint64(start + 8)); header = 16; }
    if (size === 0) size = end - start;
    if (size < header || !Number.isSafeInteger(size) || start + size > end) throw invalid();
    result.push({ type: ascii(bytes, start + 4, 4), start, end: start + size, header }); start += size;
  }
  return result;
}
export function parseMovieMetadata(bytes: Uint8Array): MediaProbe {
  const view = new DataView(bytes.buffer, bytes.byteOffset, bytes.byteLength);
  const moov = boxes(bytes, 0, bytes.length).find(b => b.type === 'moov');
  if (!moov) throw invalid();
  const children = (b: Box) => boxes(bytes, b.start + b.header, b.end);
  const movie = children(moov), mvhd = movie.find(b => b.type === 'mvhd');
  if (!mvhd) throw invalid();
  const base = mvhd.start + mvhd.header, version = bytes[base];
  if (![0,1].includes(version) || mvhd.end - base < (version === 1 ? 32 : 20)) throw invalid();
  const timescale = view.getUint32(base + (version === 1 ? 20 : 12));
  const duration = version === 1 ? Number(view.getBigUint64(base + 24)) : view.getUint32(base + 16);
  const seconds = duration / timescale;
  if (!Number.isFinite(seconds) || seconds <= 0 || seconds > 86400) throw invalid();
  let width = 0, height = 0, video = false;
  for (const track of movie.filter(b => b.type === 'trak')) {
    const trackChildren = children(track), mdia = trackChildren.find(b => b.type === 'mdia');
    if (!mdia) throw invalid();
    const media = children(mdia), handler = media.find(b => b.type === 'hdlr'), minf = media.find(b => b.type === 'minf');
    if (!handler || handler.end < handler.start + handler.header + 12 || !minf) throw invalid();
    const type = ascii(bytes, handler.start + handler.header + 8, 4);
    const stbl = children(minf).find(b => b.type === 'stbl');
    if (!stbl) throw invalid();
    const stsd = children(stbl).find(b => b.type === 'stsd');
    if (!stsd || stsd.end < stsd.start + stsd.header + 16) throw invalid();
    const entries = boxes(bytes, stsd.start + stsd.header + 8, stsd.end);
    if (type === 'vide') {
      if (!entries.length || entries.some(entry => !['avc1','avc3'].includes(entry.type))) throw new AppError('invalid_media', 'Export the video as H.264 MP4 or MOV.');
      const tkhd = trackChildren.find(b => b.type === 'tkhd');
      if (!tkhd || tkhd.end - tkhd.start < 20) throw invalid();
      width = Math.max(width, view.getUint32(tkhd.end - 8) / 65536);
      height = Math.max(height, view.getUint32(tkhd.end - 4) / 65536); video = true;
    } else if (type === 'soun' && entries.some(entry => entry.type !== 'mp4a')) throw new AppError('invalid_media', 'Export the audio track as AAC.');
  }
  if (!video || width < 1 || height < 1 || !Number.isInteger(width) || !Number.isInteger(height)) throw invalid();
  return { duration_seconds: seconds, width, height };
}
async function range(url: string, start: number, end: number): Promise<Uint8Array> {
  const response = await fetch(url, { headers: { Range: `bytes=${start}-${end}` }, cache: 'no-store', redirect: 'error', signal: AbortSignal.timeout(15_000) });
  if (response.status !== 206 || !response.headers.get('content-range')?.startsWith(`bytes ${start}-`)) { await response.body?.cancel(); throw invalid(); }
  const expected = end - start + 1;
  if (Number(response.headers.get('content-length')) > expected) { await response.body?.cancel(); throw invalid(); }
  const bytes = new Uint8Array(await response.arrayBuffer());
  if (bytes.length !== expected) throw invalid();
  return bytes;
}
export async function probeMovie(url: string, fileBytes: number): Promise<MediaProbe> {
  let offset = 0, count = 0;
  while (offset + 8 <= fileBytes && count++ < 128) {
    const header = await range(url, offset, Math.min(offset + 15, fileBytes - 1));
    const view = new DataView(header.buffer, header.byteOffset, header.byteLength);
    let size = view.getUint32(0); const type = ascii(header,4,4);
    if (size === 1) { if (header.length < 16) throw invalid(); size = Number(view.getBigUint64(8)); }
    if (size === 0) size = fileBytes - offset;
    if (size < 8 || !Number.isSafeInteger(size) || offset + size > fileBytes) throw invalid();
    if (type === 'moov') {
      if (size > 8 * 1024 * 1024) throw new AppError('invalid_media', 'The video metadata is too large. Export a shorter MP4.');
      return parseMovieMetadata(await range(url, offset, offset + size - 1));
    }
    offset += size;
  }
  throw invalid();
}
