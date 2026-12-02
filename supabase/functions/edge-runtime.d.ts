// Minimal runtime declarations for offline strict TypeScript checking.
// Supabase Edge uses Deno; these are not a replacement for deployment testing.
declare const Deno: { env: { get(name: string): string | undefined }; serve(handler: (request: Request) => Response | Promise<Response>): unknown };
interface ImportMeta { main: boolean }
