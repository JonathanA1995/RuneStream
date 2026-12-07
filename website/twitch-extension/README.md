# RuneStream Extension

A React + Vite app. The Twitch Extension viewers/broadcasters see on the stream:

- `video_overlay.html`, `config.html` - Vite entry points. Each mounts a React app into `<div id="root">`.
- `src/overlay/` - the Video Overlay viewers see: a stone ribbon over the player that opens a flyout per category (Inventory with money pouch, Gear, Skills, Quests, Bit events).
- `src/config/` - the broadcaster-only Configuration view: which panels are visible, Bit reward prices/cooldowns, and overhead text alert templates. The RuneStream plugin connection itself is paired in-game (RS3 plugin settings -> Connect to Twitch, OAuth device flow); this page only shows whether that connection is live.
- `public/settings.js` - the settings schema (panels, Bits, alerts) shared by both apps, saved into Twitch's Configuration Service (broadcaster segment). Kept as a plain global script (not an ES module) so it's trivial to drop into a non-Vite consumer too (e.g. a future website demo).
- `public/shared/` - item/skill name tables, same reasoning - plain globals, framework-agnostic.
- `public/sprites/`, `public/img/` - frame, stone, tab icon, money pouch, Bits gem, logo, and overhead-preview assets.
- `overlay.css`, `config.css` - plain CSS (not Tailwind - this is a pixel-art sprite-based look, not a utility-class fit), imported by the React entries.
- `dev/` - local previews with a fake Twitch helper (`mock-twitch.js`). Not for upload.
- The EBS base URL is `VITE_EBS_BASE_URL` (`.env` for local, `.env.live` for the production relay via `npm run build:live`), not a hand-edited file.

Pulls from [runestream-relay](../../runestream-relay/): the overlay from `/ext/loadout`, the config page from `/ext/broadcaster/connection` and `/ext/broadcaster/settings`, Bits from `/ext/bits/status` and `/ext/bits/redeem`.

## Testing locally

The Twitch Developer Rig is retired with no official replacement, and Video Overlay extensions only render while actually live, not on the offline channel page. Three ways to run this, in increasing order of realism:

### Preview - fake data, no backend

`dev/preview-overlay.html` and `dev/preview-config.html` stub `window.Twitch.ext` via `dev/mock-twitch.js`, with `window.RUNESTREAM_DEV_MOCK_API = true` faking the backend too (sample loadout, Bits products, broadcaster connection). The real render code runs without needing the relay, a pairing, or any secrets at all.

```sh
npm install   # once
npm run dev   # https://localhost:9443/dev/preview-overlay.html
```

### Local - real relay, fake Twitch

`dev/local-overlay.html` and `dev/local-config.html` are the same pages with `window.RUNESTREAM_DEV_MOCK_API = false`, so `/ext/loadout`, `/ext/broadcaster/*` and `/ext/bits/*` all hit your real local relay. Only `window.Twitch.ext` itself stays faked (auth, and the Bits purchase confirm dialog with a fake receipt) since there's no real Twitch page here - this is what lets you exercise the full Bits-redeem round trip against the real relay without spending real Bits.

Setup:
1. Make sure `../../certs/localhost.pem` exists (see [`certs/README.md`](../../certs/README.md) - one-time `mkcert` setup, trusted by the browser so there's no cert warning to click through). `npm run dev`/`npm run preview` pick this up automatically and serve on `https://localhost:9443/`.
2. Run the relay (`cd ../../runestream-relay && cargo run`) - it picks up that same cert.
3. `cp dev/dev-secret.local.example.js dev/dev-secret.local.js` and fill in a `DEV_EXTENSION_SECRET` matching the relay's `TWITCH_EXTENSION_SECRET`, and a real `CHANNEL_ID` (the broadcaster's Twitch user ID - whatever the plugin paired with).
4. `npm run dev`, then visit `https://localhost:9443/dev/local-overlay.html`.

### Live - the real thing

Registering the Extension in the [Developer Console](https://dev.twitch.tv/console/extensions) and testing it for real in Twitch's dashboard needs an actual https server (Twitch's dashboard is https and won't load plain-http assets):

1. `npm run build:live` (or `./build.sh --package` to also zip it for a Hosted Test upload) so the bundle points at the production relay (`.env.live`).
2. `npm run preview` to serve that build at `https://localhost:9443/` (trusted, same cert as above - no warning).
3. In the Extension's **Asset Hosting** settings, set:
   - **Testing Base URI**: `https://localhost:9443/`
   - **Type of Extension**: Video - Fullscreen, and Config (leave Mobile and Video - Component unchecked - not implemented)
   - **Video - Fullscreen Viewer Path**: `video_overlay.html`
   - **Config Path**: `config.html`
   - **Live Config Path**: leave empty (different view, not implemented)
4. Add your own account to the Access tab's allowlists, then install/activate the extension on your own channel while live.

## Manual steps only (not code)

- Registering the Extension and generating `TWITCH_EXTENSION_SECRET`.
- Configuring Asset Hosting paths and the Access allowlists.
- The eventual review submission for public release.
