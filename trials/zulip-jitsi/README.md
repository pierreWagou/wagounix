# Trial: Zulip (channel.wagou.fr) + Jitsi (nightcall.wagou.fr) on Dokploy

Split roles: Zulip carries persistent chat + Authentik OIDC; self-hosted Jitsi
carries guest-capable video + screen share. Zulip links to Jitsi as its call
provider, so no camera video is needed inside Zulip itself.

Trial artifacts in this dir (delete or promote after the trial):
`zulip.compose.yml`, `zulip.env.example`, `jitsi.compose.yml`, `jitsi.env.example`.

## 0. Nix changes (already in this branch)

- `channel`, `nightcall` added to `appTunnelSubdomains` (prime + clone) — auto-wires
  AdGuard rewrite + cloudflared ingress + Traefik → Dokploy routing.
- Firewall opened: UDP 10000 (JVB media), TCP 4443 (JVB TCP fallback).

Commit, push, rebuild prime (clone rebuild keeps it in sync):

```bash
git add -A && git commit -m "feat: trial Zulip + Jitsi subdomains and media ports" && git push
sudo nixos-rebuild switch --flake github:pierreWagou/wagounix#wagou-prime --refresh
```

## 1. Manual network steps (no code can do these)

1. DNS CNAMEs (once, from your Mac after `cloudflared login`):
   `cloudflared tunnel route dns wagou-prime channel.wagou.fr`
   `cloudflared tunnel route dns wagou-prime nightcall.wagou.fr`
2. Router (TP-Link Deco) port forwards → `192.168.68.66`:
   UDP 10000 (Jitsi media) + TCP 4443 (Jitsi TCP fallback). Required —
   Cloudflare Tunnel cannot carry UDP, without this there is no audio/video.
3. Verify from outside: `nc -u -z -v <public-ip> 10000`.

## 2. Dokploy app "channel" (Zulip 13.5-0)

1. Dokploy → Compose → Create `channel`, paste `zulip.compose.yml`.
2. Environment tab: fill everything from `zulip.env.example`
   (generate secrets with `openssl rand -hex 32`).
3. Domains: `channel.wagou.fr` → service `zulip`, port `80`.
4. Deploy. First boot takes several minutes (DB init + migrations).
5. Open `https://channel.wagou.fr`, create the organization + admin account.
   Keep email login enabled alongside SSO during the trial.

## 3. Authentik OIDC for Zulip (manual, UI)

1. Providers → Create → OAuth2/OpenID Provider: name `zulip`,
   client type Confidential, redirect URI `https://channel.wagou.fr/complete/oidc/`.
2. Applications → Create: slug `zulip`, provider `zulip`.
3. Copy client ID + secret into the Dokploy `channel` env
   (`ZULIP_OIDC_CLIENT_ID` / `ZULIP_OIDC_CLIENT_SECRET`), redeploy.
   Issuer Zulip uses: `https://auth.wagou.fr/application/o/zulip/`
   (already baked into `zulip.compose.yml`).

## 4. Dokploy app "nightcall" (Jitsi stable-11509-2)

1. Dokploy → Compose → Create `nightcall`, paste `jitsi.compose.yml`.
2. Environment tab: `JICOFO_AUTH_PASSWORD`, `JVB_AUTH_PASSWORD`
   (`openssl rand -hex 16`).
3. Domains: `nightcall.wagou.fr` → service `web`, port `80`.
4. Deploy. Open `https://nightcall.wagou.fr` — with `ENABLE_AUTH=1` only a
   prosody host account can create rooms; guests join via link.
5. Create one host account (exec into `prosody` container):
   `prosodyctl register <user> meet.jitsi <password>`
   (Not the JVB/jicofo internal users — a separate human account.)

## 5. Link Zulip → Jitsi

Zulip org settings → Organization settings → Video call provider: Jitsi Meet,
server URL `https://nightcall.wagou.fr`. From then on the call button in Zulip
spawns rooms on your Jitsi, joinable by guests with no Zulip account.

## 6. Smoke test

- [ ] OIDC login to Zulip via Authentik; email login still works
- [ ] Start call from a Zulip channel → lands on nightcall.wagou.fr
- [ ] Guest (logged-out browser) joins the Jitsi link, no account
- [ ] Screen share both directions; 3+ person call stable
- [ ] Mobile: Zulip app chat + Jitsi in mobile browser

## 7. After the trial

- Keep: pin images (already pinned), set up Zulip backups
  (`app:backup` in the `zulip` container → `/data/backups`), document restore.
- Recording needs Jibri (not in this trial compose) — say the word.
- Drop: delete both Dokploy apps, revert the `appTunnelSubdomains` and
  firewall edits, remove CNAMEs and router forwards.
