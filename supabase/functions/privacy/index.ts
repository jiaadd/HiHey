import { privacyPolicy } from './policy.ts';
import { termsOfUse } from './terms.ts';

// Public read-only text avoids the hosted gateway's HTML rendering restrictions.
export function handlePrivacy(request: Request): Response {
  const headers = {
    'Content-Type': 'text/plain; charset=utf-8',
    'Cache-Control': 'no-store',
    'X-Content-Type-Options': 'nosniff',
    'Content-Security-Policy': "default-src 'none'; frame-ancestors 'none'",
    'Referrer-Policy': 'no-referrer',
  };
  if (!['GET', 'HEAD'].includes(request.method)) {
    return new Response('Method not allowed.', {status:405,headers:{...headers,Allow:'GET, HEAD'}});
  }
  const path = new URL(request.url).pathname.replace(/\/+$/, '');
  const document = path.endsWith('/privacy/terms') ? termsOfUse : privacyPolicy;
  return new Response(request.method === 'HEAD' ? null : document, {headers});
}
if (import.meta.main) Deno.serve(handlePrivacy);
