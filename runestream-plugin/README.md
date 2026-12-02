# RuneStream Plugin

RS3 Lua plugin that shows a list of followed Twitch/YouTube streamers, live status, and lets you open a channel's chat in its own window in-game.

## Requires

- [PrettyUI](https://github.com/PrettyRS/prettyui)
- A running [runestream-relay](../runestream-relay/) instance (set its URL in `plugin.json` under `urls.relay`)

## Build

```
./build.sh
```

Copies the plugin into the client's `dev_plugins` folder. Use `--live` to point at the production relay instead of localhost, or `--package` to zip it for the Plugin Hub.

## Bundled Twitch channel assets

The curated channel list is [`channels/twitch-channels.json`](channels/twitch-channels.json). Add Twitch login names there through a pull request. A pull request workflow validates the list; the scheduled or manually triggered asset workflow downloads channel avatars, channel emotes, channel badges, Twitch global emotes, and global chat badges under `resources/twitch/`.

Each channel folder contains `avatar.png`, `emotes.json`, `badges.json`, and `emotes/` and `badges/` directories. Twitch global assets are stored under `resources/twitch/global/`. Images are resized within 30×30 pixels, preserve aspect ratio, and are palette-compressed PNGs. Generated JSON manifests are minified. Animated emotes are split into numbered PNG frames, with their frame durations recorded in `emotes.json`, because the game plugin image resources are static images. The frame count is capped at 48 per animated emote.

To run the downloader locally, it reads `TWITCH_CLIENT_ID` and `TWITCH_CLIENT_SECRET` from the sibling `runestream-relay/.env` file (or from the process environment), then run `npm run sync:twitch-assets`. Configure those values as repository Actions secrets with the same names to enable the scheduled workflow. Never put Twitch credentials in the channel list or plugin files.

The generated resources are bundled by `build.sh`. Twitch chat messages render bundled channel and global badges and emotes. If an emote referenced by a message is not in the bundled assets, its text is omitted from the rendered message. YouTube chat remains text-only.
