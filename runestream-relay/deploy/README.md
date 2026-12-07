# Relay auto-deploy

Pushing to the `production` branch runs `.github/workflows/deploy-relay.yml`, which SSHes
into the VPS and runs `deploy.sh`: writes `.env` from the secrets passed through the SSH
session, `git fetch` + `git reset --hard origin/production`, `cargo build --release`, then
restarts the `runestream-relay` systemd service. If the build fails, the script exits before
the restart step, so a broken push never takes down the currently-running good version.

`.env` is generated fresh on every deploy - nothing is hand-edited on the server, and the
real secret values never touch the repo. The only things in it that aren't a GitHub secret
are fixed, non-sensitive production config (port numbers, the public URL, etc.), hardcoded
directly in `deploy.sh`.

One-time setup on the VPS (as root or an existing sudo user):

```bash
# 1. Dedicated user, no login shell needed beyond what SSH/sudo requires
adduser --disabled-password --gecos "" runestream

# 2. Clone the repo
mkdir -p /opt/runestream
chown runestream:runestream /opt/runestream
su - runestream -c "git clone https://github.com/JonathanA1995/RuneStream.git /opt/runestream"
su - runestream -c "cd /opt/runestream && git checkout production"

# 3. Rust toolchain, as the runestream user
su - runestream -c "curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh -s -- -y"

# 4. First build, so the binary exists before the service tries to start.
#    cargo build doesn't need .env to exist - that's only read when the binary actually runs,
#    which happens for real the first time CI deploys (step 8 below).
su - runestream -c "source ~/.cargo/env && cd /opt/runestream/runestream-relay && cargo build --release"

# 5. Install and start the systemd service
cp /opt/runestream/runestream-relay/deploy/runestream-relay.service /etc/systemd/system/
systemctl daemon-reload
systemctl enable --now runestream-relay
systemctl status runestream-relay

# 6. Let the runestream user restart/check only this one service without a password
#    (needed since the deploy script runs non-interactively over SSH). The !requiretty
#    override matters if the system has `Defaults requiretty` set globally (common on some
#    distros) - that blocks sudo from running without a TTY regardless of NOPASSWD, and a
#    plain non-interactive SSH command doesn't have one.
cat <<'EOF' > /etc/sudoers.d/runestream-relay-deploy
Defaults:runestream !requiretty
runestream ALL=(root) NOPASSWD: /usr/bin/systemctl restart runestream-relay, /usr/bin/systemctl status runestream-relay --no-pager
EOF
# sudoers.d files must not be world-readable, or sudo silently ignores them entirely.
chmod 440 /etc/sudoers.d/runestream-relay-deploy
visudo -cf /etc/sudoers.d/runestream-relay-deploy
```

## Public access: Cloudflare Tunnel

No reverse proxy, no cert files, no open inbound ports - `cloudflared` runs on the VPS and
makes an outbound-only connection to Cloudflare's edge, which terminates public HTTPS for
`api.runestream.net` and forwards to the relay's plain HTTP port locally. This is why
`deploy.sh` doesn't write `TLS_CERT_PATH`/`TLS_KEY_PATH` into `.env` - nothing public ever
reaches the relay's own HTTPS listener, so its ephemeral self-signed fallback there is fine
left as-is.

This part is a one-time setup in the Cloudflare dashboard (needs your own Cloudflare login,
so it can't be scripted from here):

1. **Cloudflare Zero Trust dashboard → Networks → Tunnels → Create a tunnel**, connector
   type "Cloudflared", name it something like `runestream-relay`.
2. The dashboard gives you an install command for Linux - run it on the VPS (as root). It
   both installs the `cloudflared` binary and registers/starts it as its own systemd service
   (`cloudflared.service`), separate from `runestream-relay.service` - nothing in `deploy.sh`
   needs to touch it, since its config lives in the Cloudflare dashboard, not a local file.
3. Still in the tunnel's dashboard page, add a **Public Hostname**: hostname
   `api.runestream.net`, service type `HTTP`, URL `localhost:8080` (matching `BIND_PORT` in
   `.env`). This also creates the DNS record for you - no separate `cloudflared tunnel route
   dns` command needed.
4. Confirm it's up: `systemctl status cloudflared` on the VPS, and `curl
   https://api.runestream.net/events/poll?channel=test` from anywhere should reach the relay.

Then, generate a dedicated SSH keypair for GitHub Actions to use (don't reuse your own):

```bash
ssh-keygen -t ed25519 -f ./runestream-deploy-key -N ""
# append runestream-deploy-key.pub to /opt/runestream/.ssh/authorized_keys on the server
# (as the runestream user)
```

In the GitHub repo, add these under **Settings → Secrets and variables → Actions**:

| Secret | Value |
|---|---|
| `DEPLOY_HOST` | the VPS's IP or hostname |
| `DEPLOY_USER` | `runestream` |
| `DEPLOY_SSH_KEY` | contents of `runestream-deploy-key` (the private key) |
| `DEPLOY_PORT` | only needed if SSH isn't on port 22 |
| `TWITCH_CLIENT_ID` | from the Twitch Developer Console |
| `TWITCH_CLIENT_SECRET` | from the Twitch Developer Console |
| `TWITCH_EXTENSION_SECRET` | base64, from the Extension's Asset Hosting page once registered |
| `YOUTUBE_API_KEY` | optional - YouTube features degrade gracefully without it |
| `INTERNAL_JOB_SECRET` | any random string (e.g. `openssl rand -hex 32`) - shared with the weekly "Open emote request PR" workflow below, nothing else needs it |

After that, every push to `production` deploys automatically - it writes a fresh `.env` from
these secrets, builds, and restarts. Nothing else (the plugin, the website, dev tooling) is
touched by this workflow; it only rebuilds and restarts the relay.
