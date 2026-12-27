---
title: "Wagoulab"
weight: 10
aliases: ["/wagoulab/index.html"]
---

NixOS homeserver running self-hosted services with network-wide ad blocking, secure remote access, and warm standby failover.

## Architecture

Canonical network topology — diagram, DNS flows, routing tiers, ports, and
the manual console/router state — lives in [Topology](topology.md). Link
there instead of duplicating it here.

Short version: remote browser → Cloudflare → Tunnel → Traefik → service;
LAN/Tailscale → AdGuard rewrite → Traefik directly; Tailscale subnet router
advertises the LAN and supplies global DNS (AdGuard) to clients that accept
Tailscale DNS.

## Primary/Backup Setup

| Machine | Role | IP | Tunnel | Status |
|---|---|---|---|---|
| wagou-prime | Primary | `192.168.68.66` | `wagou-prime` | Active (re-verified 2026-12-27 over SSH: traefik/cloudflared/adguard/zerobyte active) |
| wagou-clone | Backup | `192.168.68.62` | `wagou-clone` | Standby — offline at verification (Tailscale last seen ~106d earlier on 2026-12-27), containers disabled by default |

Both machines share `wagoulab/common/` (services + shared secrets) — prime and clone differ only in their `prime/` vs `clone/` layer (`variables.nix`, `hardware.nix`). The clone disables all quadlet containers by default (`clone/services-disabled.nix`) and sits idle until failover.

**Backup**: Zerobyte+Restic **live on prime since 2026-12-27** — daily per-service jobs (03:00 parallel) + hourly central DB dumps, local repo only; clone mirror pending (clone offline). Details/restore/gotchas: [Backup](backup.md). On primary failure, switch DNS CNAME to backup tunnel.

**Failover** (~10-15 min): Restore DB dumps → switch DNS → switch game server A record → switch MX record → verify.

**Failback** (when new primary arrives): Deploy NixOS → restore from backup → switch DNS to wagou-prime → move port forwarding.

Most NixOS services run as Podman containers managed by quadlet-nix on a shared `proxy` network (exceptions: Mosquitto/ttyd/webhook/tailscale are native services, Dokploy apps run under Docker Swarm). Host-published ports are Traefik (80/443), AdGuard Home (53 on LAN/Tailscale/loopback, 3000 on loopback), plus the direct mail/game/Pelican/Jitsi ports in [Topology](topology.md#ports). Traefik serves HTTPS with Let's Encrypt wildcard certificates (DNS-01 challenge via Cloudflare). The Cloudflare Tunnel connects to Traefik over HTTPS (container-to-container). On the local network, AdGuard Home rewrites `*.wagou.fr` to the Beelink's IP, bypassing Cloudflare.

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
| **Creneau (preview)** | Dokploy preview environment (seeded fake data) | `https://creneau-preview.wagou.fr` | 3000 |
| **Webhook** | GitHub webhook receiver | `https://relay.wagou.fr` | 9000 (native systemd service) |
| **Zerobyte** | Backup control plane (Restic; daily + hourly DB dumps) | `https://backup.wagou.fr` | 4096 |
| **Renovate** | Dependency update bot | - | Podman oneshot (timer + webhook trigger) |
| **KitchenOwl** | Recipes & grocery lists | `https://cabas.wagou.fr` | 8080 |
| **Authentik** | Identity provider / SSO (OIDC) | `https://auth.wagou.fr` | 9000 |
| **imgproxy** | Branding assets (logos, backgrounds, favicon) | `https://assets.wagou.fr` | 8080 |
| **Dokploy** | PaaS for user-built apps (Docker Swarm) | `https://apps.wagou.fr` | 3001, 9080 |
| **OnlyOffice** | Document server (Seafile integration) | `https://docs.wagou.fr` | 80 |
| **Penpot** | Design & prototyping | `https://pantone.wagou.fr` | 8080 |
| **Stalwart Mail** | Email server (LDAP auth via Authentik) | `https://mailbox.wagou.fr`, `mail.wagou.fr` (DNS-only) | 8080; mail 25/465/587/143/993/4190 direct |
| **Firecrawl** | Web scraping API (self-hosted, + SearXNG for search) | `https://crawl.wagou.fr` | 3002 |
| **Zulip** | Team chat | `https://channel.wagou.fr` | 80 |
| **Jitsi** | Video meetings | `https://nightcall.wagou.fr` | 8000; UDP 10000 direct |
| **Mosquitto** | MQTT broker for Home Assistant (native service, not a container) | internal | 1883 |
| **Pelican** | Game-server panel + Wings API | `https://play.wagou.fr`, `https://node.wagou.fr` | 80, 8080; SFTP 2022 direct |
| **Satisfactory** | Pelican-managed game server (direct UDP/TCP, DNS-only subdomain) | `satisfactory.wagou.fr` (`mc.wagou.fr` for Minecraft allocations) | 7777, 8888 (MC 25565) |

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
| **Network** | Web via Cloudflare Tunnel (no inbound HTTP on router); direct forwards only for mail + game/Pelican/Jitsi ports — see [Topology](topology.md#ports) |
| **TLS** | Let's Encrypt wildcard certificate (DNS-01 via Cloudflare), served by Traefik |
| **SSH** | Key-only authentication, password auth disabled, root login disabled |
| **Fail2ban** | Bans IPs after 5 failed SSH attempts for 1 hour |
| **Firewall** | 22 (SSH), 53 (DNS), 80/443 (Traefik) + direct mail/game/Pelican/Jitsi ports — canonical list in [Topology](topology.md#ports) |
| **DNS** | AdGuard Home with DNS-over-HTTPS upstream (Cloudflare + Google) |
| **Secrets** | sops-nix with age encryption, decrypted to RAM only (`/run/secrets/`) |
| **Vaultwarden** | Signups disabled, admin panel protected with token |
| **Rate limiting** | Cloudflare WAF rate limiting on all `*.wagou.fr` |
| **Auto-updates** | Daily rebuild at 4:00 AM from flake |
| **Service isolation** | All services on Podman internal network, behind Traefik reverse proxy |

## Secrets (sops-nix)

Secrets are encrypted with age in `common/secrets.yaml` (shared) and `common/services/<name>/secrets.yaml` (per service) and decrypted at activation time on the server.

No secret inventory is maintained here — it drifted (missing e.g. the 2026-12-24
`*-smtp-password` keys, Zerobyte and Jitsi keys). Key *names* are the top-level keys of
each `secrets.yaml` (values stay encrypted); the authoritative names-only listing command
and the shared-vs-per-service split live in [Secrets](secrets.md). Shared keys are declared in
`services/secrets.nix`; per-service keys in `services/<name>/default.nix` with
`sopsFile = ./secrets.yaml`, rendered to `/run/secrets/rendered/<name>.env` templates or
raw files under `/run/secrets/` as declared next to their consumer.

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

Canonical procedure (shared vs per-service placement, declaration, templates):
[Secrets](secrets.md) → "Adding a new secret". Do not duplicate the steps here.

### Encryption keys

| Key | Purpose | Location |
|---|---|---|
| Admin age key (public) | Encrypt secrets from your Mac | `.sops.yaml` |
| Admin age key (private) | Decrypt secrets for editing | `~/.config/sops/age/keys.txt` (Mac only) |
| Homeserver SSH host key | Decrypt secrets at activation | `/etc/ssh/ssh_host_ed25519_key` (Beelink) |

## Network setup

Router (Deco) configuration, DNS resolution flow, Tailscale (subnet router +
global DNS override), and domain setup are documented canonically in
[Topology](topology.md#dns-resolution) and
[Topology](topology.md#router-deco-manual-config). Do not duplicate them
here — this section previously claimed "Override local DNS is disabled",
which no longer matches the Tailscale console.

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

Canonical walkthrough (helper snippet, import, subdomain wiring, secrets, Cloudflare
DNS route, deploy): [Adding services & apps](adding-services.md) → "Adding a new NixOS service". Summary:

1. Create `common/services/<newservice>/default.nix` with `lib/web-service.nix`
   (`mkWebService`/`mkPostgres`/`mkValkey`) — never hand-write Traefik labels.
2. Import `./<newservice>` in `common/services/default.nix`.
3. Add the subdomain to `serviceTunnelSubdomains` in **both** `prime/variables.nix` and
   `clone/variables.nix` (wires AdGuard rewrite + tunnel ingress + Traefik router).
4. Secrets if needed: `<newservice>/secrets.yaml` with `sopsFile = ./secrets.yaml`.
5. Add the Cloudflare DNS CNAME once (`cloudflared tunnel route dns wagou-prime <sub>.wagou.fr`).
6. Update the Services table above (canonical copy: [services.md](services.md)), push, rebuild prime
   (clone picks up the definition but stays idle), rebuild both to stay in sync.

For user-built apps use Dokploy instead (skill → "Dokploy — deploying apps"); add those
subdomains to `appTunnelSubdomains`, raw TCP/UDP services to `dnsOnlySubdomains`.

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

Canonical troubleshooting lives in [Troubleshooting](troubleshooting.md): Seafile seeding/env failures, Ghostty TERM,
Cloudflare Tunnel down, 502s, local DNS, captive-portal blocks, and lost sops age key.
Do not duplicate steps here — this section previously repeated that text verbatim and the
copies had started to diverge.

## Planned services

| Service | Purpose | Status |
|---|---|---|
| Ollama | Local LLM inference | Planned |
| Backups | Zerobyte/Restic daily + hourly DB dumps (local implemented 2026-12-27; clone mirror pending) | **Partially implemented** |
| Monitoring | Uptime Kuma or similar | Planned |
