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
