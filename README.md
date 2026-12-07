# RuneStream

See Twitch/YouTube live status and chat from inside RS3.

This repo has four parts:

- [`runestream-plugin`](runestream-plugin/) — the RS3 Lua plugin.
- [`runestream-relay`](runestream-relay/) — the Rust relay server it talks to.
- [`website`](website/) — the public site. React + Tailwind + Vite.
  - [`website/twitch-extension`](website/twitch-extension/) — the Twitch Extension panel viewers see on the stream. React + Vite; nested here since both are "frontend" surfaces, but builds and packages fully independently of the website.

`website` and `website/twitch-extension` are npm workspaces (root `package.json`) - run `npm install` once at the repo root, then each has its own `npm run dev`/`build` from inside its folder. They don't depend on each other; the extension's build/zip never touches the website.

See each folder's own README for details.

## Attributions

The plugin depends on two third-party libraries, used as-is:

- **[PrettyUI](https://github.com/PrettyRS/prettyui)** by PrettyRS — BSD 3-Clause licence. Used for the panel UI framework.
- **[zyklib](runestream-plugin/zyklib/)** — its `json.lua` is a modified version of [rxi/json.lua](https://github.com/rxi/json.lua) by rxi, MIT licence.
