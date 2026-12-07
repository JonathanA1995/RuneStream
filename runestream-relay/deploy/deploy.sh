#!/usr/bin/env bash
set -euo pipefail

REPO_DIR="${RUNESTREAM_REPO_DIR:-/opt/runestream}"
SERVICE_NAME="runestream-relay"

# A non-interactive SSH command (what the deploy workflow runs) doesn't source the shell
# profile that normally puts cargo on PATH for an interactive login shell. $HOME isn't
# reliably set in that context either, so add both the $HOME-relative and the known absolute
# path - harmless if one of them doesn't exist, but covers whichever one actually does.
export PATH="$HOME/.cargo/bin:/home/runestream/.cargo/bin:$PATH"
echo "deploying as $(whoami), HOME=$HOME, cargo=$(command -v cargo || echo 'not found')"

cd "$REPO_DIR"
git fetch origin production
git reset --hard origin/production

cd "$REPO_DIR/runestream-relay"

# Secrets arrive via the SSH session's environment (the workflow exports them from GitHub
# repo secrets); everything else here is fixed production config, not sensitive, safe to
# have in plain text. ${VAR:?missing} fails loudly instead of silently deploying with an
# empty required secret if a GitHub secret was never set.
cat > .env <<EOF
TWITCH_CLIENT_ID=${TWITCH_CLIENT_ID:?missing TWITCH_CLIENT_ID secret}
TWITCH_CLIENT_SECRET=${TWITCH_CLIENT_SECRET:?missing TWITCH_CLIENT_SECRET secret}
YOUTUBE_API_KEY=${YOUTUBE_API_KEY:-}
TWITCH_EXTENSION_SECRET=${TWITCH_EXTENSION_SECRET:?missing TWITCH_EXTENSION_SECRET secret}
INTERNAL_JOB_SECRET=${INTERNAL_JOB_SECRET:?missing INTERNAL_JOB_SECRET secret}
BIND_PORT=8080
TOKEN_STORE_PATH=./data/streamers.json
RELAY_PUBLIC_BASE_URL=https://api.runestream.net
OAUTH_CALLBACK_PORT=8443
OAUTH_CALLBACK_BASE_URL=https://api.runestream.net
DEV_ALLOW_EVENT_INJECT=false
EOF
# No TLS_CERT_PATH/TLS_KEY_PATH - Cloudflare Tunnel terminates public HTTPS at Cloudflare's
# edge and proxies to this process over plain HTTP (BIND_PORT above), so the relay's own
# HTTPS listener (OAUTH_CALLBACK_PORT) never gets reached by anything public - its ephemeral
# self-signed fallback is fine as-is. See deploy/README.md for the one-time cloudflared setup.
chmod 600 .env

# If this fails, the script exits here (set -e) and the restart below never runs -
# a broken build can never take down the currently-running good version.
cargo build --release

sudo systemctl restart "$SERVICE_NAME"
sudo systemctl status "$SERVICE_NAME" --no-pager
