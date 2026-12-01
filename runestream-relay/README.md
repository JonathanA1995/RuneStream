# RuneStream Relay

Rust server that polls Twitch/YouTube on behalf of all players and relays live status and chat to the RuneStream plugin. Dedupes by channel, not by player, so one popular channel only gets checked once no matter how many players follow it.

## Run

```
cp .env.example .env   # fill in Twitch/YouTube API credentials
cargo run
```

Listens on `0.0.0.0:8080` by default (override with `BIND_ADDR`).

## Endpoints

- `POST /check` — given a list of channels, returns their live status.
- `GET /chat` — returns buffered chat messages for one channel since a cursor.
