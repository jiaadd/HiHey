#!/usr/bin/env node
// Local operator preview only; this is not production website hosting.
// Run: node scripts/dev_admin_server.mjs
import { createServer } from 'node:http';
import { readFile } from 'node:fs/promises';

const HOST = '127.0.0.1';
const PORT = 4178;
const ORIGIN = `http://${HOST}:${PORT}`;
const UPSTREAM_ORIGIN = 'https://izhhhoaxcbgzvtrdzbhw.supabase.co';
const UPSTREAM = `${UPSTREAM_ORIGIN}/functions/v1/app-api`;
const MAX_REQUEST_BYTES = 768 * 1024;
const MAX_RESPONSE_BYTES = 2 * 1024 * 1024;

// Exact file allowlist: no request path is ever passed to the filesystem.
const index = await readFile(new URL('../web/admin/index.html', import.meta.url));
const adminJS = await readFile(new URL('../web/admin/admin.js', import.meta.url));
const config = `${await readFile(new URL('../web/config.js', import.meta.url), 'utf8')}\n`
  + `window.YOGA_CONFIG = Object.freeze({ ...window.YOGA_CONFIG, apiURL: '/app-api' });\n`;
const files = new Map([
  ['/admin/', { body: index, type: 'text/html; charset=utf-8' }],
  ['/admin/index.html', { body: index, type: 'text/html; charset=utf-8' }],
  ['/admin/admin.js', { body: adminJS, type: 'text/javascript; charset=utf-8' }],
  ['/config.js', { body: Buffer.from(config), type: 'text/javascript; charset=utf-8' }],
]);

const headers = {
  'Cache-Control': 'no-store',
  'X-Content-Type-Options': 'nosniff',
  'Referrer-Policy': 'no-referrer',
  'Cross-Origin-Resource-Policy': 'same-origin',
  'X-Frame-Options': 'DENY',
  'Content-Security-Policy': [
    "default-src 'none'", "script-src 'self'", "style-src 'self' 'unsafe-inline'",
    `connect-src 'self' ${UPSTREAM_ORIGIN}`, `img-src 'self' ${UPSTREAM_ORIGIN}`,
    `media-src 'self' ${UPSTREAM_ORIGIN}`, "base-uri 'none'", "form-action 'self'",
    "frame-ancestors 'none'", "object-src 'none'",
  ].join('; '),
};

function reply(res, status, body, extra = {}) {
  if (res.destroyed || res.writableEnded) return;
  res.writeHead(status, { ...headers, 'Content-Type': 'application/json; charset=utf-8', ...extra });
  res.end(body);
}
function error(res, status, code) {
  reply(res, status, JSON.stringify({ error: { code, message: code.replaceAll('_', ' ') } }));
}
function hasDuplicateHeader(req, names) {
  const seen = new Set();
  for (let i = 0; i < req.rawHeaders.length; i += 2) {
    const name = req.rawHeaders[i].toLowerCase();
    if (!names.has(name)) continue;
    if (seen.has(name)) return true;
    seen.add(name);
  }
  return false;
}

function requestBody(req) {
  return new Promise((resolve, reject) => {
    let bytes = 0;
    const chunks = [];
    const cleanup = () => {
      req.off('data', data); req.off('end', end); req.off('error', failed); req.off('aborted', aborted);
    };
    const failed = () => { cleanup(); reject(new Error('request_interrupted')); };
    const aborted = () => failed();
    const data = chunk => {
      bytes += chunk.length;
      if (bytes > MAX_REQUEST_BYTES) {
        cleanup(); req.resume(); reject(new Error('request_too_large')); return;
      }
      chunks.push(chunk);
    };
    const end = () => { cleanup(); resolve(Buffer.concat(chunks)); };
    req.on('data', data); req.on('end', end); req.on('error', failed); req.on('aborted', aborted);
  });
}

async function proxy(req, res) {
  if (req.method !== 'POST') {
    reply(res, 405, JSON.stringify({ error: { code: 'method_not_allowed' } }), { Allow: 'POST' }); return;
  }
  // No CORS exceptions, even for requests without an Origin. Browser sessions
  // remain in the existing page's memory; this server never stores credentials.
  if (req.headers.origin !== ORIGIN) { error(res, 403, 'origin_forbidden'); return; }
  if (!/^application\/json(?:\s*;\s*charset=utf-8)?\s*$/i.test(req.headers['content-type'] || '')) {
    error(res, 415, 'json_required'); return;
  }
  const contentLength = req.headers['content-length'];
  if (contentLength !== undefined && (!/^\d+$/.test(contentLength) || Number(contentLength) > MAX_REQUEST_BYTES)) {
    req.resume(); error(res, 413, 'request_too_large'); return;
  }
  let body;
  try {
    body = await requestBody(req);
    const parsed = JSON.parse(body.toString('utf8'));
    if (!parsed || typeof parsed !== 'object' || Array.isArray(parsed)) throw new Error('invalid_json');
  } catch (cause) {
    error(res, cause.message === 'request_too_large' ? 413 : 400,
      cause.message === 'request_too_large' ? 'request_too_large' : 'invalid_json'); return;
  }
  const forwarded = {};
  for (const name of ['apikey', 'authorization', 'content-type']) {
    if (req.headers[name] !== undefined) forwarded[name] = req.headers[name];
  }
  // Do not forward Origin, cookies, forwarding headers, or a user supplied URL.
  // The fixed upstream still enforces its own API key, auth and admin roles.
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), 20_000);
  const disconnected = () => { if (!res.writableEnded) controller.abort(); };
  res.once('close', disconnected);
  try {
    const upstream = await fetch(UPSTREAM, {
      method: 'POST', headers: forwarded, body, redirect: 'error', signal: controller.signal,
    });
    if (!/^application\/json(?:\s*;|$)/i.test(upstream.headers.get('content-type') || '')) {
      await upstream.body?.cancel(); throw new Error('invalid_upstream_response');
    }
    const chunks = [];
    let bytes = 0;
    for await (const chunk of upstream.body ?? []) {
      bytes += chunk.length;
      if (bytes > MAX_RESPONSE_BYTES) { controller.abort(); throw new Error('upstream_too_large'); }
      chunks.push(Buffer.from(chunk));
    }
    const result = Buffer.concat(chunks);
    JSON.parse(result.toString('utf8'));
    // Never relay Set-Cookie, redirects, CORS, or other upstream headers.
    reply(res, upstream.status, result);
  } catch {
    error(res, controller.signal.aborted ? 504 : 502, 'upstream_unavailable');
  } finally {
    clearTimeout(timer); res.off('close', disconnected);
  }
}

const server = createServer({ maxHeaderSize: 16 * 1024 }, (req, res) => {
  // Pin Host as well as the listening interface to prevent DNS rebinding.
  if (req.headers.host !== `${HOST}:${PORT}`
      || hasDuplicateHeader(req, new Set(['host', 'origin', 'authorization', 'apikey', 'content-type']))) {
    error(res, 403, 'host_or_headers_forbidden'); return;
  }
  if ((req.headers.origin && req.headers.origin !== ORIGIN)
      || (req.headers['sec-fetch-site'] && !['same-origin', 'none'].includes(req.headers['sec-fetch-site']))) {
    error(res, 403, 'origin_forbidden'); return;
  }
  // Exact raw targets also reject traversal, query parameters, absolute URLs and
  // attempts to supply another proxy destination.
  if (req.url === '/app-api') {
    proxy(req, res).catch(() => error(res, 500, 'preview_request_failed')); return;
  }
  if (req.url === '/' || req.url === '/admin') {
    if (!['GET', 'HEAD'].includes(req.method)) { error(res, 405, 'method_not_allowed'); return; }
    reply(res, 302, '', { Location: '/admin/' }); return;
  }
  const file = files.get(req.url);
  if (!file) { error(res, 404, 'not_found'); return; }
  if (!['GET', 'HEAD'].includes(req.method)) {
    reply(res, 405, JSON.stringify({ error: { code: 'method_not_allowed' } }), { Allow: 'GET, HEAD' }); return;
  }
  reply(res, 200, req.method === 'HEAD' ? undefined : file.body, { 'Content-Type': file.type });
});
server.headersTimeout = 10_000;
server.requestTimeout = 15_000;
server.keepAliveTimeout = 5_000;
server.maxHeadersCount = 40;
server.maxRequestsPerSocket = 100;
server.on('error', () => {
  console.error('Local admin preview could not listen on 127.0.0.1:4178.');
  process.exitCode = 1;
});
server.listen(PORT, HOST, () => {
  console.log(`Local admin preview: ${ORIGIN}/admin/`);
  console.log('Local preview only. This is not production domain hosting. Sessions are not persisted.');
});
for (const signal of ['SIGINT', 'SIGTERM']) process.on(signal, () => {
  server.close(); server.closeAllConnections();
});
