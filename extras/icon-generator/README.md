# Icon and Twitch asset tools

Python tooling for RuneStream's plugin resources. CI and the plugin build use only the Python scripts. The previous JavaScript implementation and npm install are archived under `legacy-js/` for rollback; they are not used by CI or the plugin build.

Install the Twitch asset dependency from the repository root with `python -m pip install -r extras/icon-generator/requirements.txt`.

- `scripts/sync_twitch_assets.py` downloads Twitch avatars, emotes, and badges into `runestream-plugin/resources/twitch/`. It reads the `twitch` entries in root `verified-channels.json` and `TWITCH_CLIENT_ID` / `TWITCH_CLIENT_SECRET` from the environment or sibling `runestream-relay/.env`.
- `scripts/validate_verified_channels.py` validates the Twitch and YouTube entries in the verified channel catalog.
- `scripts/generate_twitch_asset_index.py <output.lua>` creates the Lua emote index used by the plugin build.
- `scripts/build_icons.py` renders the local StreamScape SVG icons. Install its extra renderer from the repository root with `python -m pip install -r extras/icon-generator/requirements-icons.txt`; use `--icons` to select the design handoff icon directory and `--output` to choose the resource output directory.
- `python extras/icon-generator/scripts/sync_twitch_assets.py --optimize-existing` resizes and recompresses the bundled Twitch images and ribbon icon offline, without contacting Twitch, and reports the byte savings.
