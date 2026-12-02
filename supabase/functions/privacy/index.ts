import { privacyPolicy } from './policy.ts';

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
  return new Response(request.method === 'HEAD' ? null : privacyPolicy, {headers});
}
if (import.meta.main) Deno.serve(handlePrivacy);
