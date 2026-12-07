# RuneStream Website

The public site. Vite + React + react-router, independent of
[`twitch-extension`](twitch-extension/) (a separate npm project, excluded from this site's
deploy via `.vercelignore`).

## Run it

```sh
cd website
npm install
npm run dev      # https://localhost:5173
npm run build    # outputs to dist/
npm run preview  # serve the production build locally
```

Deploying anywhere other than Vercel needs an SPA rewrite (serve `index.html` for any
unmatched path) since routing is client-side - Vercel's "Vite" framework preset does this
automatically.

## Sign-in

`src/lib/api.js` exports `DEMO` (currently `false`) and `EBS_BASE` (`https://api.runestream.net`,
the relay's own subdomain - every API call needs an absolute URL since the site and the relay
don't share an origin). Sign-in (`/api/me`, `/auth/*`) isn't built on the relay yet, so signed-out
is the only real state right now; the emote-request endpoints below are live.

## Pages (react-router routes)

| Route | Component |
|---|---|
| `/` | `src/pages/Home.jsx` - headline, intro, chat GIF, the three parts |
| `/features` | `src/pages/Features.jsx` - chat and alerts, the Twitch extension (with a live demo embed), the OBS overlay (coming soon) |
| `/setup` | `src/pages/Setup.jsx` |
| `/request` | `src/pages/Request.jsx` - "Already added" list with search, and a form to request any channel's emotes and badges |
| `/terms`, `/privacy` | `src/pages/Terms.jsx`, `src/pages/Privacy.jsx` - both use `src/components/LegalLayout.jsx` for the sticky table-of-contents sidebar |

## Website API

| Method & path | Request | Response | Backend |
|---|---|---|---|
| `GET /auth/twitch`, `GET /auth/youtube` | `?link=1` links the platform to the signed-in account | OAuth redirect, then sets a session cookie and returns to `/` | Not built yet |
| `GET /auth/logout` | | Clears the session, redirects to `/` | Not built yet |
| `GET /api/me` | session cookie | `200 { name, twitch: {id, login} \| null, youtube: {id, handle} \| null }` or `401` | Not built yet |
| `GET /api/emote-channels` | | `200 [{ name, platform: "twitch"\|"youtube", status: "added"\|"requested" }]` | Live on the relay |
| `POST /api/emote-requests` | `{ platform, name }` | `200 { result: "requested"\|"already_added"\|"already_requested"\|"not_found"\|"rate_limited", name }` | Live on the relay |

The emote-request pair is implemented in `runestream-relay/src/routes.rs`
(`emote_channels`/`emote_requests_post`) and `runestream-relay/src/emote_channels.rs`. "Added"
channels come from `verified-channels.json` at the repo root (cached 10 minutes on the relay);
"requested" channels are a small JSON store on the relay. A weekly GitHub Actions workflow
(`.github/workflows/emote-requests-pr.yml`) drains that store and opens a PR adding the new
channels to `verified-channels.json` - see that workflow and `runestream-relay/deploy/README.md`
for the shared secret it needs.

## The live demo embed

`src/pages/Features.jsx` embeds `/demo/` (served from `public/demo/`), a separately-built bundle
of the real Twitch extension code running with sample data, auto-touring its own panels. It's
built from `website/twitch-extension/` via its own `vite.demo.config.js`
(`npm run build:demo` there), not this project's build - after rebuilding it, copy
`twitch-extension/dist-demo/*` into `website/public/demo/` (renaming `demo.html` to
`index.html`) to update it here.

## Before going live

- Fill every gold **[placeholder]** that's still left - check `/terms` and `/privacy` directly.
- Fonts load from Google Fonts. Self-host them if you want no third-party requests.
