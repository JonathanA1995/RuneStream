# RuneStream

See Twitch/YouTube live status and chat from inside RS3.

This repo has three parts:

- [`runestream-plugin`](runestream-plugin/) — the RS3 Lua plugin.
- [`runestream-relay`](runestream-relay/) — the Rust relay server it talks to.
- [`runestream-extension`](runestream-extension/) — the Twitch Extension panel viewers see on the stream.

See each folder's own README for details.

## Attributions

The plugin depends on two third-party libraries, used as-is:

- **[PrettyUI](https://github.com/PrettyRS/prettyui)** by PrettyRS — BSD 3-Clause licence. Used for the panel UI framework.
- **[zyklib](runestream-plugin/zyklib/)** — its `json.lua` is a modified version of [rxi/json.lua](https://github.com/rxi/json.lua) by rxi, MIT licence.
