# Wagoulab

NixOS homeserver running self-hosted services with network-wide ad blocking, secure remote access, and warm standby failover.

## Architecture

```
Remote access:  Browser -> Cloudflare (HTTPS) -> Tunnel (encrypted) -> Traefik (HTTPS :443) -> Service/App
Remote access:  SSH/LAN -> Tailscale (WireGuard) -> Subnet router -> LAN
Local access:   Browser -> AdGuard Home (*.wagou.fr -> serverIP) -> Traefik (HTTPS :443) -> Service/App
```

## Primary/Backup Setup

| Machine | Role | IP | Tunnel | Status |
|---|---|---|---|---|
| wagoulab | Primary | `192.168.68.66` | `wagou-prime` | Pending (new hardware arriving) |
| wagou-clone | Backup | `192.168.68.62` | `wagou-clone` | Live |

Both machines share `wagoulab/common/` (services + shared secrets) — prime and clone differ only in their `prime/` vs `clone/` layer (`variables.nix`, `hardware.nix`). The clone disables all quadlet containers by default (`clone/services-disabled.nix`) and sits idle until failover.

**Backup**: Restic hourly from primary → backup machine. After each backup, backup restores snapshot to regular files. On primary failure, switch DNS CNAME to backup tunnel.

**Failover** (~10-15 min): Restore DB dumps → switch DNS → switch game server A record → switch MX record → verify.

**Failback** (when new primary arrives): Deploy NixOS → restore from backup → switch DNS to wagou-prime → move port forwarding.

All services run as Podman containers managed by quadlet-nix. They communicate over a shared `proxy` Podman network — no ports are published to the host except Traefik (80/443), AdGuard Home (53 on LAN/Tailscale/loopback, 3000 on loopback). Traefik serves HTTPS with Let's Encrypt wildcard certificates (DNS-01 challenge via Cloudflare). The Cloudflare Tunnel connects to Traefik over HTTPS (container-to-container). On the local network, AdGuard Home rewrites `*.wagou.fr` to the Beelink's IP, bypassing Cloudflare.

## Services

| Service | Purpose | Remote URL | Container port |
|---|---|---|---|
| **Vaultwarden** | Password manager (Bitwarden-compatible) | `https://vault.wagou.fr` | 80 |
| **Seafile** | File sync & sharing (SeaDoc + OIDC SSO) | `https://disk.wagou.fr` | 80 |
| **Immich** | Photo management (Google Photos replacement) | `https://pixel.wagou.fr` | 2283 |
| **Homepage** | Dashboard (Catppuccin Mocha theme) | `https://dash.wagou.fr` | 3000 |
| **Home Assistant** | Home automation | `https://home.wagou.fr` | 8123 |
| **Jellyfin** | Media server (hardware transcoding) | `https://tape.wagou.fr` | 8096 |
| **Traefik** | Reverse proxy + HTTPS termination | - | 80, 443 |
| **AdGuard Home** | DNS server + ad blocker | `https://guard.wagou.fr` | 5353 (→ host:53), 3000 |
| **Cloudflare Tunnel** | Secure remote access (web services) | - | Outbound only |
| **Tailscale** | VPN + subnet router (SSH, LAN access) | - | Native NixOS service |
| **Fail2ban** | Brute force protection | - | - |
| **ttyd** | Web-based terminal (remote dev access) | `https://dev.wagou.fr` | 7681 (native service) |
| **rbw** | Bitwarden CLI (custom pinentry for zero-touch unlock) | - | - |
| **Creneau** | Appointment scheduling (Dokploy-managed app, see below) | `https://creneau.wagou.fr` | 3000 |
| **Webhook** | GitHub webhook receiver | `https://relay.wagou.fr` | 9000 (native systemd service) |
| **Renovate** | Dependency update bot | - | Podman oneshot (timer + webhook trigger) |
| **KitchenOwl** | Recipes & grocery lists | `https://cabas.wagou.fr` | 8080 |
| **Authentik** | Identity provider / SSO (OIDC) | `https://auth.wagou.fr` | 9000 |
| **imgproxy** | Branding assets (logos, backgrounds, favicon) | `https://assets.wagou.fr` | 8080 |
| **Dokploy** | PaaS for user-built apps (Docker Swarm) | `https://apps.wagou.fr` | 3001, 9080 |
| **OnlyOffice** | Document server (Seafile integration) | internal | 80 |
| **Penpot** | Design & prototyping | `https://pantone.wagou.fr` | 9001 |
| **Stalwart Mail** | Email server (LDAP auth via Authentik) | `https://mailbox.wagou.fr` | 8080 |
| **OmniGent** | AI agent gateway (OIDC via Authentik) | `https://ai.wagou.fr` | 8000 |
| **Firecrawl** | Web scraping API (self-hosted, + SearXNG for search) | `https://crawl.wagou.fr` | 3002 |
| **Satisfactory** | Pelican-managed game server (direct UDP/TCP, DNS-only subdomain) | `satisfactory.wagou.fr` | 7777, 8888 |

## Hardware

| Spec | Value |
|---|---|
| Machine | Beelink EQI13 |
| CPU | Intel (x86_64) |
| RAM | 32 GB |
| Storage | 512 GB NVMe |
| OS | NixOS 25.05 |
| IP | 192.168.68.66 |

### Disk partitions

| Partition | Type | Size | Mount |
|---|---|---|---|
| `nvme0n1p1` | FAT32 (EFI) | 512 MB | `/boot` |
| `nvme0n1p2` | Swap | 8 GB | swap |
| `nvme0n1p3` | ext4 | ~457 GB | `/` |

## Files

```
hosts/nixos/wagoulab/                # Home server (prime + clone share common/)
├── common/                  # Shared config — services + shared secrets
│   ├── default.nix          # Imports services/
│   ├── secrets.yaml         # Shared sops-encrypted secrets
│   └── services/            # One dir per service: <name>/default.nix + secrets.yaml
│       ├── default.nix      # Imports all service dirs
│       ├── lib/web-service.nix  # mkWebService / mkPostgres / mkValkey helpers
│       └── <service>/       # vaultwarden, immich, seafile, authentik, ...
├── prime/                   # wagou-prime (primary)
│   ├── default.nix          # Imports hardware.nix + ../common
│   ├── variables.nix        # Primary-specific vars (hostname, IP, tunnel ID)
│   └── hardware.nix         # Primary hardware config
└── clone/                   # wagou-clone (warm standby)
    ├── default.nix          # Imports hardware.nix + ../common + services-disabled.nix
    ├── variables.nix        # Backup-specific vars (hostname, IP, tunnel ID)
    ├── hardware.nix         # Backup-specific hardware config
    └── services-disabled.nix  # Disables all quadlet containers by default (idle until failover)
```

Platform-level config at `hosts/nixos/`:

| File | Purpose |
|---|---|
| `configuration.nix` | SSH (hardened), user account, timezone, auto-updates, firewall enable |
| `packages.nix` | NixOS-only packages (ghostty.terminfo, ventoy) |

## Security

| Layer | Protection |
|---|---|
| **Network** | No open ports on router, all traffic through Cloudflare Tunnel |
| **TLS** | Let's Encrypt wildcard certificate (DNS-01 via Cloudflare), served by Traefik |
| **SSH** | Key-only authentication, password auth disabled, root login disabled |
| **Fail2ban** | Bans IPs after 5 failed SSH attempts for 1 hour |
| **Firewall** | Only ports 22 (SSH), 53 (DNS), 80 (HTTP redirect), 443 (HTTPS) open |
| **DNS** | AdGuard Home with DNS-over-HTTPS upstream (Cloudflare + Google) |
| **Secrets** | sops-nix with age encryption, decrypted to RAM only (`/run/secrets/`) |
| **Vaultwarden** | Signups disabled, admin panel protected with token |
| **Rate limiting** | Cloudflare WAF rate limiting on all `*.wagou.fr` |
| **Auto-updates** | Daily rebuild at 4:00 AM from flake |
| **Service isolation** | All services on Podman internal network, behind Traefik reverse proxy |

## Secrets (sops-nix)

Secrets are encrypted with age in `common/secrets.yaml` (shared) and `common/services/<name>/secrets.yaml` (per service) and decrypted at activation time on the server.

| Secret | Used by | Runtime path |
|---|---|---|
| `cloudflare-credentials-prime` | Cloudflare Tunnel credentials (wagou-prime) | `/run/secrets/cloudflare-credentials-prime` |
| `cloudflare-credentials-clone` | Cloudflare Tunnel credentials (wagou-clone) | `/run/secrets/cloudflare-credentials-clone` |
| `vaultwarden-admin-token` | Vaultwarden (via sops template) | `/run/secrets/rendered/vaultwarden.env` |
| `immich-db-username` | Immich + PostgreSQL (via sops template) | `/run/secrets/rendered/immich.env` |
| `immich-db-password` | Immich + PostgreSQL (via sops template) | `/run/secrets/rendered/immich-postgres.env` |
| `wagou-password-hash` | User password | `/run/secrets/wagou-password-hash` |
| `root-password-hash` | Root password | `/run/secrets/root-password-hash` |
| `immich-api-key` | Homepage widget (via sops template) | `/run/secrets/rendered/homepage.env` |
| `adguard-password` | Homepage widget (via sops template) | `/run/secrets/rendered/homepage.env` |
| `cloudflare-tunnel-token` | Homepage widget (via sops template) | `/run/secrets/rendered/homepage.env` |
| `cloudflare-dns-token` | ACME DNS-01 challenge (via sops template) | `/run/secrets/rendered/traefik.env` |
| `jellyfin-api-key` | Homepage widget (via sops template) | `/run/secrets/rendered/homepage.env` |
| `rbw-master-password` | rbw custom pinentry (zero-touch vault unlock) | `/run/secrets/rbw-master-password` |
| `github-webhook-secret` | Webhook HMAC verification | `webhook.env` template |
| `renovate-github-app-id` | GitHub App ID for Renovate | Raw secret file |
| `renovate-github-app-key` | GitHub App private key (base64 PEM) | Raw secret file |
| `renovate-installation-id` | GitHub App installation ID | Raw secret file |
| `kitchenowl-jwt-secret` | JWT signing key for KitchenOwl | `kitchenowl.env` template |
| `kitchenowl-oidc-client-secret` | KitchenOwl OIDC client secret (Authentik SSO) | `kitchenowl.env` template |
| `authentik-secret-key` | Authentik server secret key | `authentik.env` template |
| `authentik-postgres-password` | Authentik PostgreSQL password | `authentik.env` + `authentik-postgres.env` |
| `seafile-secret-key` | Seafile SECRET_KEY (seahub) | `seahub_settings.py` template |
| `seafile-oauth-client-secret` | Seafile OIDC client secret (Authentik SSO) | `seahub_settings.py` template |
| `seafile-mysql-root-password` | Seafile MariaDB root password | `seafile.env` + `seafile-db.env` |
| `seafile-mysql-password` | Seafile MariaDB user password | `seafile.env` template |
| `seafile-jwt-key` | Seafile internal JWT key | `seafile.env` template |

### Editing secrets

```bash
sops hosts/nixos/wagoulab/common/secrets.yaml        # shared secrets
sops hosts/nixos/wagoulab/common/services/<name>/secrets.yaml  # per-service secrets
```

Or in Neovim (sops.nvim auto-decrypts):

```bash
nvim hosts/nixos/wagoulab/common/services/<name>/secrets.yaml
```

### Adding a new secret

1. Edit the right file with `sops` — shared secret → `common/secrets.yaml`, service secret → `common/services/<name>/secrets.yaml`
2. Declare it: shared in `services/secrets.nix`, per-service in `<name>/default.nix` with `sopsFile = ./secrets.yaml`
3. If it needs `KEY=VALUE` format, create a `sops.templates` entry
4. Reference `config.sops.secrets.<name>.path` or `config.sops.templates.<name>.path` in the service config

### Encryption keys

| Key | Purpose | Location |
|---|---|---|
| Admin age key (public) | Encrypt secrets from your Mac | `.sops.yaml` |
| Admin age key (private) | Decrypt secrets for editing | `~/.config/sops/age/keys.txt` (Mac only) |
| Homeserver SSH host key | Decrypt secrets at activation | `/etc/ssh/ssh_host_ed25519_key` (Beelink) |

## Network setup

### Router configuration (TP-Link Deco)

| Setting | Value |
|---|---|
| DHCP DNS server (IPv4) | `192.168.68.66` (Beelink) |
| Internet Connection DNS (IPv4) | `192.168.68.66` (primary), `1.1.1.1` (fallback) |
| Internet Connection DNS (IPv6) | Beelink's IPv6 (primary), `2606:4700:4700::1111` (fallback) |
| IPv6 | Enabled |
| DHCP reservation | Beelink MAC -> `192.168.68.66` |

### DNS resolution flow

| Query | Resolution |
|---|---|
| `*.wagou.fr` (remote, no Tailscale) | Cloudflare DNS -> Cloudflare Tunnel -> Beelink |
| `*.wagou.fr` (remote, Tailscale) | Split DNS -> AdGuard Home (`100.97.36.56:53`) -> `192.168.68.66` -> Tailscale subnet -> Traefik |
| `*.wagou.fr` (local devices) | AdGuard Home rewrite -> `192.168.68.66` (direct HTTPS, bypasses Cloudflare) |
| Ad/tracker domains | AdGuard Home -> blocked (`0.0.0.0`) |
| Everything else | AdGuard Home -> Cloudflare/Google DoH -> Internet |

### Tailscale (remote access)

Tailscale runs as a native NixOS service (subnet router) with IP `100.97.36.56`. It advertises `192.168.68.0/24`, giving remote devices access to the entire home LAN via WireGuard.

**Split DNS** is configured in the Tailscale admin console (admin.tailscale.com -> DNS):
- Domain `wagou.fr` -> custom nameserver `100.97.36.56`
- "Override local DNS" is **disabled** (preserves work/corporate DNS resolution)

This means when connected to Tailscale from outside:
- `*.wagou.fr` resolves via AdGuard Home -> `192.168.68.66` -> routed through Tailscale subnet -> Traefik (bypasses Cloudflare, direct path)
- SSH to `192.168.68.66` works from anywhere
- All other DNS uses the local network's resolver (no conflict with corporate VPN)
- Ad blocking applies only to `wagou.fr` domains when remote

**Performance:** A systemd oneshot (`tailscale-ethtool`) enables UDP GRO forwarding on `enp170s0` at boot for improved subnet routing throughput.

### Domain

| Component | Provider |
|---|---|
| Registrar | OVH (`wagou.fr`) |
| DNS | Cloudflare (nameservers pointed from OVH) |
| TLS certificates | Let's Encrypt (wildcard via DNS-01, Cloudflare DNS) |
| Email | OVH Zimbra (MX records in Cloudflare) |
| Tunnel | Cloudflare Zero Trust |
| Bare domain redirect | `wagou.fr` -> `https://dash.wagou.fr` (Cloudflare redirect rule, not in NixOS) |

## SSH access

SSH is hardened — key-only authentication, no passwords, no root login.

SSH config on Mac (`~/.ssh/config`, managed by chezmoi):

```
Host wagoulab
    HostName 192.168.68.66
    User wagou
    IdentityFile ~/.ssh/id_ed25519_homeserver
    AddKeysToAgent yes
    UseKeychain yes

Host wagou-clone
    HostName 192.168.68.62
    User wagou
    IdentityFile ~/.ssh/id_ed25519_homeserver
    AddKeysToAgent yes
    UseKeychain yes
```

The homeserver uses a dedicated SSH key (`id_ed25519_homeserver`), separate from the work SSH key for identity separation. The public key is declared in `hosts/nixos/configuration.nix` under `users.users.wagou.openssh.authorizedKeys.keys`.

## Adding a new service

Services live in `common/services/<name>/` — one dir per service with `default.nix` (+ `secrets.yaml` if needed), built with the `lib/web-service.nix` helpers (`mkWebService`, `mkPostgres`, `mkValkey`).

1. **Create** `common/services/<newservice>/default.nix` with the helper:
   ```nix
   { config, host, ... }:

   let
     ws = import ../lib/web-service.nix { inherit config host; };
     svc = ws.mkWebService {
       name = "newservice";
       subdomain = "newservice";
       image = "org/newservice:latest";
       port = 80;
       volumes = [ "/var/lib/newservice:/data" ];
       environmentFiles = [ config.sops.templates."newservice.env".path ];
       dataDirs = [ "/var/lib/newservice" ];
     };
   in
   {
     virtualisation.quadlet.containers.newservice.containerConfig = svc.containerConfig;
     systemd.tmpfiles.rules = svc.tmpfilesRules;
   }
   ```
   The helper sets the `proxy` network, `noNewPrivileges`, and the Traefik labels (`Host()` rule, `websecure`, `secure-headers@file`). For DB/cache sidecars use `ws.mkPostgres` / `ws.mkValkey` (see `immich/` or `omnigent/`).
2. **Import** `./<newservice>` in `common/services/default.nix`
3. **Add subdomain** to `serviceTunnelSubdomains` in **both** `prime/variables.nix` and `clone/variables.nix`. This automatically wires up:
   - DNS rewrite in AdGuard Home (local HTTPS bypass)
   - Tunnel ingress rule in cloudflared (remote access)
4. **Add secrets** if needed: create `<newservice>/secrets.yaml` (via `sops`), declare with `sopsFile = ./secrets.yaml` in the service module (`.sops.yaml` already covers `services/*/secrets.yaml`)
5. **Add DNS CNAME record**: Run `cloudflared tunnel route dns wagou-prime newservice.wagou.fr` once from a machine with `cert.pem` (your Mac after `cloudflared login`).
6. **Push and rebuild**:
   ```bash
   git add -A && git commit -m "feat: add newservice" && git push
   sudo nixos-rebuild switch --flake github:pierreWagou/wagounix#wagou-prime --refresh
   ```

## Quick reference

| Action | Command |
|---|---|
| SSH into server | `ssh wagoulab` |
| Rebuild from GitHub | `sudo nixos-rebuild switch --flake github:pierreWagou/wagounix#wagou-prime --refresh` |
| Check service status | `systemctl status <service>` |
| View service logs | `journalctl -u <service> --no-pager -f` |
| Stop/start a service | `sudo systemctl stop/start <service>` |
| Edit secrets | `sops hosts/nixos/wagoulab/common/secrets.yaml` (shared) or `sops hosts/nixos/wagoulab/common/services/<name>/secrets.yaml` |
| Test build locally | `nix eval .#nixosConfigurations.wagou-prime.config.system.build.toplevel.drvPath` |
| AdGuard Home dashboard | `https://guard.wagou.fr` |
| Homepage dashboard | `https://dash.wagou.fr` |
| Vaultwarden | `https://vault.wagou.fr` |
| Seafile | `https://disk.wagou.fr` |
| Immich | `https://pixel.wagou.fr` |
| Home Assistant | `https://home.wagou.fr` |
| Jellyfin | `https://tape.wagou.fr` |
| Authentik | `https://auth.wagou.fr` |

## Troubleshooting

### Seafile branding/config not applied

`seahub_settings.py` and the Catppuccin `custom.css` are seeded automatically by an `ExecStartPre` step on every container start (Seafile only reads them from inside its self-initialized data dir, so they can't be plain mounts). The seed is skipped until first init has created the conf dir. No manual step.

### Seafile fails to start ("Failed to load environment files")

sops-nix decrypts secrets during activation (before services start). Check:
1. `sudo ls -la /run/secrets/rendered/seafile.env` — should exist
2. `journalctl -u seafile --no-pager | tail -20`
3. sops-nix does NOT use a systemd service — do NOT add `after = [ "sops-nix.service" ]`

### Ghostty terminal error when SSHing

If you see `'xterm-ghostty': unknown terminal type`, the `ghostty.terminfo` package is installed on the server. Workaround: `export TERM=xterm-256color`.

### Cloudflare Tunnel not connecting

1. `systemctl status cloudflared`
2. `journalctl -u cloudflared --no-pager -f`
3. Common: "couldn't read tunnel credentials" — check `cloudflare-credentials` sops secret

### 502 Bad Gateway from Cloudflare

1. Is Traefik running? `systemctl status traefik`
2. Is the service running? `systemctl status <service>`
3. Traefik logs: `journalctl -u traefik --no-pager -f`
4. Ensure container is on `proxy` network with correct Traefik labels

### DNS not resolving locally

1. `scutil --dns | grep nameserver` — should show `192.168.68.66`
2. Force DHCP renewal: `sudo ipconfig set en0 DHCP`
3. Test directly: `nslookup vault.wagou.fr 192.168.68.66`
4. Do NOT use `.local` domains — macOS intercepts them for mDNS

### "Internet not available" on macOS

Check if `captive.apple.com` is being blocked in AdGuard Home query log. If so, add an allowlist rule.

### Can't decrypt sops secrets (on Mac)

Ensure `~/.config/sops/age/keys.txt` exists. If lost, regenerate with `age-keygen`, update `.sops.yaml` with the new public key, re-encrypt with `sops updatekeys <each secrets.yaml>`.

## Planned services

| Service | Purpose | Status |
|---|---|---|
| Ollama | Local LLM inference | Planned |
| Backups | Restic hourly primary → backup with restore-after-backup | **Planned (not implemented yet)** |
| Monitoring | Uptime Kuma or similar | Planned |
| Stalwart Mail | Email server (LDAP auth via Authentik) | Partially working (LDAP auth needs testing) |
