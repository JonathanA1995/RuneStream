# RuneStream Extension

The Twitch Extension viewers/broadcasters see on the stream:

- `overlay/` - a Video Overlay showing live gear, inventory, skills, and quest progress, as a tab strip over the player that opens a flyout per category.
- `mobile/` - the equivalent panel view shown on the Twitch mobile app.
- `config/` - the broadcaster-only Config page for channel-event notification settings (toast/chat/overhead/Twitch-chat per event type).
- `shared/` - the EBS base URL, item/skill name tables, and viewer rendering logic used by `mobile/`.

All three pull from [runestream-relay](../runestream-relay/): `overlay`/`mobile` from `/ext/loadout`, `config` from `/ext/settings`.

## Testing locally

The Twitch Developer Rig is retired with no official replacement, and Video Overlay extensions only render while actually live, not on the offline channel page.

- `overlay/preview.html` and `config/dev-test.html` (and `overlay/dev-test.html`) stub `window.Twitch.ext` with a self-signed JWT matching the relay's `TWITCH_EXTENSION_SECRET`, so the real fetch/render code runs without needing Twitch at all. `preview.html` also embeds a real Twitch video behind the overlay for a realistic layout check.
- Seeing it for real requires: registering the Extension in the [Developer Console](https://dev.twitch.tv/console/extensions), setting its Asset Hosting Testing Base URI to a local https server (self-signed cert accepted once per origin in-browser), adding your own account to the Access tab's allowlists, then installing/activating it on your own channel while live.

## Manual steps only (not code)

- Registering the Extension and generating `TWITCH_EXTENSION_SECRET`.
- Configuring Asset Hosting paths and the Access allowlists.
- The eventual review submission for public release.
