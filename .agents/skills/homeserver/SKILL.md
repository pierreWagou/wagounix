---
name: homeserver
description: Manage the NixOS homeserver (wagoucorp) — add services, configure secrets, DNS rewrites, Cloudflare Tunnel routes, Traefik reverse proxy, security hardening, backups, failover, and troubleshoot the primary/backup setup.
---

## Overview

The homeserver runs as a **warm standby** primary/backup pair serving self-hosted services with network-wide ad blocking and secure remote access.

| Machine | Role | Hardware | LAN IP | Tailscale IP | Cloudflare Tunnel |
|---|---|---|---|---|---|
| **wagou-prime** | Primary | Beelink | `192.168.68.66` | `100.97.36.56` | `wagou-prime` |
| **wagou-clone** | Backup | Different hardware | `192.168.68.62` | `100.81.107.72` | `wagou-clone` |

Domain: `wagou.fr` (registered at OVH, DNS managed by Cloudflare)

Both machines share `wagoucorp/common/` (services + shared secrets) via the wagounix flake — prime and clone differ only in their `hosts/nixos/wagoucorp/{prime,clone}/` layer (`variables.nix`, `hardware.nix`). The clone disables all quadlet containers by default (`clone/services-disabled.nix`) and sits idle until failover.

> **Canonical network topology:** diagram, DNS flows, routing tiers, ports, and manual Tailscale/Cloudflare/Deco state live in `docs/content/wagoucorp/topology.md`. Link there; do not duplicate topology facts in this skill.

## Primary/Backup Architecture

Canonical diagram and current status (prime active, clone standby offline,
each behind its own Cloudflare tunnel):
`docs/content/wagoucorp/topology.md`.


### How it works

- **Backups are LIVE on prime since 2026-12-27** via Zerobyte+Restic (`backup.wagou.fr`, service `common/services/zerobyte/`): daily per-service jobs at 03:00 (parallel) + hourly central DB-dump job, local repo on prime. Full details in the Backup Strategy section below
- **Clone mirror not built yet** — clone is offline at parents' home, so backups protect against mistakes/corruption on prime, *not* host/disk loss. Treat clone-local data as stale
- On primary failure: switch DNS CNAME to backup tunnel → services are live on backup machine

### Cloudflare Tunnel naming

| Tunnel | ID | Machine | Purpose |
|---|---|---|---|
| `wagou-prime` | `ca26559c-2858-4c78-867e-41e3c19edb52` | Primary | Active when primary is live |
| `wagou-clone` | `b1054c2d-9146-421d-9beb-4efe75a4b25f` | Backup | Active during failover |

DNS CNAME records point to whichever tunnel is active. Re-verified 2026-12-27: wagou-prime is active (SSH: `traefik`/`cloudflared`/`adguard`/`zerobyte` active on prime; clone offline, Tailscale last seen ~106d earlier) — see TOPOLOGY.md for current status.

IMPORTANT: `cloudflared tunnel route dns` creates individual CNAME records per hostname, not wildcards. A wildcard `*.wagou.fr` CNAME exists but specific records take precedence. During failover, update all individual CNAMEs using the single canonical loop in [docs/content/wagoucorp/failover.md](../../../docs/content/wagoucorp/failover.md) step 2 — it derives the subdomain list from `variables.nix`; never hand-list subdomains (a hand-list here previously missed `apps channel nightcall play node backup`).

### Variables that differ between machines

| Variable | wagou-prime (primary) | wagou-clone (backup) |
|---|---|---|
| `hostname` | `wagou-prime` | `wagou-clone` |
| `serverIP` | `192.168.68.66` | `192.168.68.62` |
| `cloudflareTunnelId` | `ca26559c-...` (wagou-prime) | `b1054c2d-...` (wagou-clone) |
| `networkInterface` | `enp170s0` | `enp1s0` |

Defined in `hosts/nixos/wagoucorp/prime/variables.nix` and `hosts/nixos/wagoucorp/clone/variables.nix` (subdomain lists mirrored).

## Backup Strategy

Canonical doc: [docs/content/wagoucorp/backup.md](../../../docs/content/wagoucorp/backup.md) — jobs/retention, dump-hook contract, restore drill, gotchas.

Agent-critical reminders (details in the doc):
- LIVE on prime since 2026-12-27, **local repo only** — clone mirror not built (clone offline); protects against mistakes/corruption, not host loss.
- Jobs/schedules live in Zerobyte's DB (API-created), not declarative — recreate from the doc's Jobs table if lost.
- Restore via Zerobyte UI/API only; host `restic` CLI cannot unlock the repo. Never `restic restore latest --target /`.

## Failover Procedure

Canonical doc: [docs/content/wagoucorp/failover.md](../../../docs/content/wagoucorp/failover.md) — restore order, the canonical `cloudflared tunnel route dns` loop (subdomains derived from `variables.nix`; never hand-list), direct A/MX switches, failback, port forwarding, Services-vs-Apps model and routing tiers.

## Current services

Canonical inventory (services, ports, URLs, Dokploy apps, service modules, Traefik routing): [docs/content/wagoucorp/services.md](../../../docs/content/wagoucorp/services.md). Do not copy those tables here — update that page in the same commit as a service change (checklist in [adding-services.md](../../../docs/content/wagoucorp/adding-services.md)).

### Platform-level NixOS config: `hosts/nixos/`

| File | Purpose |
|---|---|
| `default.nix` | Imports `configuration.nix` and `packages.nix` |
| `configuration.nix` | SSH (hardened, key-only), user account, timezone, locale, auto-updates |

### Secrets: `hosts/nixos/wagoucorp/common/` + per-service dirs

| File | Purpose |
|---|---|
| `common/secrets.yaml` | Shared sops-encrypted secrets (age encryption, keys readable, values encrypted) |
| `common/services/<name>/secrets.yaml` | Per-service secrets, colocated with the service module (`.sops.yaml` covers `services/*/secrets.yaml`) |

### Config: repo root

| File | Purpose |
|---|---|
| `.sops.yaml` | Defines age public keys and encryption rules for sops |

## Security

| Layer | Implementation |
|---|---|
| **SSH** | Key-only auth, password disabled, root login disabled (`hosts/nixos/configuration.nix`) |
| **Fail2ban** | Bans IPs after 5 failed SSH attempts for 1 hour (`services/fail2ban.nix`) |
| **Firewall** | SSH 22, DNS 53, Traefik 80/443, plus direct mail/game/Pelican/Jitsi ports — canonical list in `TOPOLOGY.md` → Ports (`common/services/firewall.nix` + Pelican additions) |
| **Service isolation** | All services on Podman internal network, behind Traefik reverse proxy |
| **Secrets** | sops-nix with age encryption, decrypted to tmpfs (`/run/secrets/`) |
| **Vaultwarden** | Signups disabled, admin panel protected with sops-managed token |
| **Network** | Web traffic via Cloudflare Tunnel (no inbound HTTP on router); direct router forwards only for mail ports and game/Pelican/Jitsi ports — see `TOPOLOGY.md` |
| **TLS** | Let's Encrypt wildcard certificate (DNS-01 via Cloudflare), served by Traefik |
| **DNS** | AdGuard Home with DNS-over-HTTPS upstream |
| **Rate limiting** | Cloudflare WAF rate limiting on `*.wagou.fr` |
| **Auto-updates** | Daily rebuild at 4:00 AM from flake (`system.autoUpgrade`) |

## Secrets management (sops-nix)

Canonical doc: [docs/content/wagoucorp/secrets.md](../../../docs/content/wagoucorp/secrets.md) — locations, names-only listing command (never inventory keys here), encryption keys, editing/adding secrets, recovery.

Shared (`common/secrets.yaml`, declared in `common/services/secrets.nix`): `cloudflare-dns-token`, `wagou-password-hash`, `root-password-hash`, `rbw-master-password`. Everything else is per-service in `common/services/<name>/secrets.yaml` with `sopsFile = ./secrets.yaml`.

## Network & routing

Canonical docs: [topology.md](../../../docs/content/wagoucorp/topology.md) (network/DNS/routing tiers/ports/manual state), [network.md](../../../docs/content/wagoucorp/network.md) (AdGuard/Home Assistant wiring notes), [services.md](../../../docs/content/wagoucorp/services.md) → Traefik routing. Link there; do not duplicate topology facts here.

## Adding services & apps

Canonical doc: [adding-services.md](../../../docs/content/wagoucorp/adding-services.md) — Dokploy apps (preview/prod, GHCR, bind mounts) and the NixOS-service walkthrough (`mkWebService`, import, subdomain in both `variables.nix`, secrets, Cloudflare DNS route, deploy both machines).

## SSH access

Canonical client config (both hosts): [docs/content/wagoucorp/_index.md](../../../docs/content/wagoucorp/_index.md) → "SSH access". SSH is key-only, no passwords/root. Do not duplicate the snippet here.

## Troubleshooting

Canonical doc: [docs/content/wagoucorp/troubleshooting.md](../../../docs/content/wagoucorp/troubleshooting.md). Do not duplicate steps here.

## Key commands

| Action | Command |
|---|---|
| SSH into primary | `ssh wagoucorp` |
| SSH into backup | `ssh wagou-clone` |
| Rebuild primary from GitHub | `sudo nixos-rebuild switch --flake github:pierreWagou/wagounix#wagou-prime --refresh` |
| Rebuild backup from GitHub | `sudo nixos-rebuild switch --flake github:pierreWagou/wagounix#wagou-clone --refresh` |
| Check service status | `systemctl status <service>` |
| View service logs | `journalctl -u <service> --no-pager -f` |
| Stop/start a service | `sudo systemctl stop/start <service>` |
| Edit shared secrets | `sops hosts/nixos/wagoucorp/common/secrets.yaml` |
| Edit service secrets | `sops hosts/nixos/wagoucorp/common/services/<name>/secrets.yaml` |
| Test build | `nix eval .#nixosConfigurations.wagou-prime.config.system.build.toplevel.drvPath` |
| List backup snapshots | Zerobyte UI (`backup.wagou.fr`) or `GET /api/v1/repositories/<shortId>/snapshots` — direct restic CLI cannot unlock the repo (see Backup Strategy) |
| Restore from backup | Zerobyte snapshot restore of the service volume + paired `.zerobyte-dump` (see Backup Strategy) — never `restore latest --target /` |
| Switch DNS to backup / primary | Canonical `cloudflared tunnel route dns` loop (subdomains derived from `variables.nix`) in [docs/content/wagoucorp/failover.md](../../../docs/content/wagoucorp/failover.md) step 2 — use `wagou-clone` or `wagou-prime` as the tunnel argument; never hand-list subdomains |

## Important rules

- Each service gets its own dir in `common/services/<name>/` (`default.nix` + `secrets.yaml`) — one service per dir, built with `lib/web-service.nix`
- All **NixOS-managed services** run as Podman containers via quadlet-nix on the `proxy` network (helper sets labels, `noNewPrivileges`, tmpfiles)
- **User-built apps** go through Dokploy — do NOT add app containers to NixOS config
- To expose a new app subdomain, add it to `appTunnelSubdomains` in **both** `prime/variables.nix` and `clone/variables.nix` (not `serviceTunnelSubdomains`); raw TCP/UDP services use `dnsOnlySubdomains`
- Traefik discovers services via Docker/Podman labels (set by the helper) — no manual routing config needed
- Shared secrets go in `hosts/nixos/wagoucorp/common/secrets.yaml`, per-service secrets in `common/services/<name>/secrets.yaml` (encrypted with sops, `sopsFile = ./secrets.yaml`) — NEVER as plain files on the server
- AdGuard Home DNS rewrites need `enabled = true` — defaults to `false`
- Traefik serves HTTPS with Let's Encrypt wildcard cert
- Cloudflare Tunnel routes use HTTPS to `traefik:443` (container network) with `noTLSVerify = true`
- AdGuard Home DNS rewrites for `*.wagou.fr` point to the local IP so LAN devices bypass Cloudflare
- `system.stateVersion = "25.05"` — never change this
- `hardware.nix` was generated by `nixos-generate-config` — only regenerate if hardware changes
- Always test builds before pushing: `nix eval .#nixosConfigurations.wagou-prime.config.system.build.toplevel.drvPath`
- SSH uses a dedicated key (`id_ed25519_homeserver`), separate from work SSH key
- Both machines share `common/` via the flake — changes in `common/services/` apply to both wagou-prime and wagou-clone (clone stays idle via `services-disabled.nix` until failover)
- Machine-specific settings go in `hosts/nixos/wagoucorp/{prime,clone}/variables.nix` (hostname, IP, tunnel ID, NIC)
- After deploying changes, rebuild **both** machines to keep them in sync
