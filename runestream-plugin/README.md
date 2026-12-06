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

## Bundled channel assets

The verified asset-source catalog is at the repository root: [`verified-channels.json`](../verified-channels.json), with separate `twitch` and `youtube` arrays. Add channel logins or handles there through a pull request. The pull request workflow validates both lists. The scheduled or manually triggered asset workflow currently downloads Twitch channel avatars, emotes, badges, global emotes, and global chat badges under `resources/twitch/`.

Each channel folder contains `avatar.png`, `emotes.json`, `badges.json`, and `emotes/` and `badges/` directories. Twitch global assets are stored under `resources/twitch/global/`. Avatars are generated at 32×32 pixels for the live popup, chat emotes at a maximum of 20×20, and badges at a maximum of 16×16. Aspect ratio is preserved. Images are palette-optimized PNGs with metadata removed and maximum PNG compression. Generated JSON manifests are minified. Animated emotes are split into numbered PNG frames, with their frame durations recorded in `emotes.json`, because the game plugin image resources are static images. The frame count is capped at 48 per animated emote.

To run the Twitch asset downloader locally, install its Python dependency from the repository root with `python -m pip install -r extras/icon-generator/requirements.txt`, then run `python ../extras/icon-generator/scripts/sync_twitch_assets.py` from this directory. It reads `TWITCH_CLIENT_ID` and `TWITCH_CLIENT_SECRET` from the sibling `runestream-relay/.env` file or process environment. Configure those values as repository Actions secrets with the same names to enable the scheduled workflow. Never put Twitch credentials in the channel catalog or plugin files.

The generated resources are bundled by `build.sh`. Twitch chat messages render bundled channel and global badges and emotes. If an emote referenced by a message is not in the bundled assets, its text is omitted from the rendered message. YouTube chat remains text-only.
