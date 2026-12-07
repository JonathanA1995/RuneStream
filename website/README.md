# RuneStream Website

The public site. React + Tailwind + Vite, independent of [`twitch-extension`](twitch-extension/) - an npm workspace sibling, not a dependency of it.

Status: scaffold only (`src/App.jsx` is a placeholder). See the design spec (pages, sign-in model, website API, palette) that this should follow.

## Run

```sh
npm install   # once, from the repo root
npm run dev   # https://localhost:5173 (uses the same mkcert cert as the extension/relay, see ../certs/README.md)
npm run build
```
