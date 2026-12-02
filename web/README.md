# Web deployment

`admin/` is the English operator console; `share/?id=<UUID>` is the public post page. It reads through `posts.publicShare`, which checks current public visibility and the author's sharing switch. No browser storage, service worker or offline cache is used. There is no token in share links. The page rechecks authorization every 15 seconds and on returning to the foreground, clearing playback when access is revoked. Previously downloaded or buffered bytes cannot be recalled.

Set the three public values in `config.js`, then serve this directory on an HTTPS static host. Add that exact origin to the Edge `ALLOWED_WEB_ORIGINS`. Set the database public configuration `share_base_url` to the deployed `/share/` URL. The App Store URL stays empty until a real listing exists. Operator credentials are entered at sign-in and tokens stay in memory only.

## Current public deployment — 2026-12-01

The independent `public-video-site/` directory contains the exact public deployment source, its own Git repository and `.openai/hosting.json`. It does not include the operator console, application repository or credentials. Run its `sync-assets.mjs` from this parent source tree before a later Sites source synchronization. The Sites project ID must be reused, never recreated.

- URL: [HiHey shared videos](https://hihey-yoga-video-share.sassyring6.chatgpt.site/share/)
- Project: `appgprj_6b0e246ea23c8191bb0bdc0901664dc3`; public audience.
- Source: `f4cf263749be81d6696468e3964265b8c3099241`; saved version 1; deployment `appgdep_6b0e250239508191b9c7de0571bbd69a` reported succeeded.
- The database `share_base_url` and exact Edge CORS origin are configured. Actual API CORS and share revocation have passed using the two acceptance accounts.
- **Browser playback remains unverified:** direct HTTP and the in-app browser received Cloudflare 403 on the current network. Deployment success does not mean browser accessibility passed. No security barrier was bypassed.
- Legal/support hosting remains deferred by the user. The App Store link stays empty until an actual listing exists.

The default Supabase `supabase.co/functions/v1` domain rewrites HTML GET responses to plain text. The supplied Edge HTML handler requires an enabled custom domain; the independent static site uses the Edge JSON API. See [Supabase Edge limits](https://supabase.com/docs/guides/functions/limits).

Universal Links additionally need the final registered Bundle ID, Apple team and an associated domain/AASA file. Until those are configured, the page's explicit button uses the app's registered `yoga-community` URL scheme.
