---
title: "Network topology"
weight: 10
menu:
  main:
    parent: wagoucorp
    weight: 10
aliases: ["/wagoulab/topology/", "/wagoulab/topology.html"]
---

This file is the **single canonical description** of the home network: machines,
addresses, DNS resolution, HTTP routing, Tailscale, and port forwarding. Other
documents (`docs/content/wagoucorp/_index.md`, `AGENTS.md`, agent skills in `.agents/skills/`)
link here instead of duplicating it. Factual machine-readable sources remain
`prime/variables.nix` / `clone/variables.nix` (IPs, subdomain lists) and the
service modules linked in [Sources](#sources); update this file when they change.

Last verified against the live setup on **2026-12-27** (prime over SSH via its
Tailscale IP: `traefik`/`cloudflared`/`adguard`/`zerobyte` active; Tailscale
status from a client; public DNS via `dig @1.1.1.1`; Cloudflare API record
check for the `dnsOnly` names). Full original audit was 2026-12-25 (prime SSH,
Tailscale status, public DNS, admin-console screenshot) — the Dec-27 pass
re-checked machines/DNS/records, not a fresh console screenshot.
Items marked *manual* live outside NixOS and can drift — re-verify them there.

## Diagram

Structural view only; per-scenario packet flows are in the tables below.

```mermaid
flowchart TD
    Internet[Internet]
    Cloudflare[Cloudflare DNS Tunnel WAF]
    Deco[Deco router home LAN]
    Prime[wagou-prime active primary]
    Clone[wagou-clone standby]
    Traefik[Traefik on active machine]
    Services[Podman services proxy network]
    Dokploy[Dokploy apps]
    AdGuard[AdGuard Home DNS filtering]
    Tailscale[Tailscale subnet router and DNS]
    LANClients[LAN clients]
    RemoteClients[Remote and Tailscale clients]
    Direct[Direct game and mail ports]
    Internet --> Cloudflare
    Cloudflare -->|tunnel| Prime
    Cloudflare -.->|failover| Clone
    LANClients --> Deco
    Deco --> Prime
    Deco -.-> Clone
    RemoteClients --> Internet
    RemoteClients -.->|Tailscale| Tailscale
    Tailscale --> Prime
    Prime --> Traefik
    Prime --> AdGuard
    Prime --> Direct
    Traefik --> Services
    Traefik --> Dokploy
```

## Machines and addresses

| Machine | Role | LAN IP | Tailscale IP | Notes |
|---|---|---|---|---|
| wagou-prime | Active primary (re-verified 2026-12-27 over SSH: `adguard`, `cloudflared`, `traefik`, `zerobyte` active) | `192.168.68.66` | `100.97.36.56` | Beelink EQI13, NIC `enp170s0`, tunnel `wagou-prime`; Tailscale status shows it active/direct from clients |
| wagou-clone | Warm standby, same config, containers disabled by default | `192.168.68.62` | `100.81.107.72` | NIC `enp1s0`, tunnel `wagou-clone`; offline at verification (Tailscale last seen ~106 days earlier on 2026-12-27, SSH unreachable) |
| TP-Link Deco | Home router / DHCP / IPv6 | `192.168.68.0/24` | — | *Manual config*, see [Router](#router-deco-manual-config) |
| Home WAN IP | Public IPv4 for direct forwards | `90.0.147.27` | — | Verified 2026-12-27 via public DNS A records (`satisfactory`/`mail`/`mc`); ISP-assigned, may change |

Both servers share `common/` (`clone/services-disabled.nix` idles its
containers until failover) and differ only in their `prime/` / `clone/` layer
(`variables.nix`, `hardware.nix`). Tunnel IDs live in each `variables.nix`.

### Clients (Tailscale membership, verified 2026-12-25)

| Client | Tailscale IP | Tailscale DNS |
|---|---|---|
| wagou-iphone (iOS) | `100.87.245.89` | On — global override applies, ad-filtered remotely |
| wagou-mac (personal Mac) | — | On (default) — global override applies |
| alan-macbook (work Mac) | `100.118.167.61` | **Off** (`CorpDNS=false`) — corporate DNS preserved, `*.wagou.fr` resolves publicly via Cloudflare |
| alan-mac-rex (macOS) | `100.75.33.77` | On (default) |
| LAN devices (TV, hub, …) | — | No Tailscale; DNS from Deco DHCP → AdGuard |

Stale enrollments (`mac`, `rex-iphone`) were offline at verification and are
not part of the topology.

## DNS resolution

AdGuard Home runs on the active machine, published on its LAN IP, Tailscale
IP, and loopback port 53 → container 5353 (the split avoids Podman's
aardvark-dns on bridge gateways). Seed config:
`common/services/adguardhome/default.nix` — upstream DoH (Cloudflare +
Google) with plain `1.1.1.1`/`8.8.8.8` fallback, `load_balance` mode,
filter lists, `*.wagou.fr` rewrites to the machine's LAN IP, `.lan` host
entries mirroring Deco DHCP reservations.

| Scenario | Resolution path |
|---|---|
| LAN client, any domain | Deco DHCP hands out AdGuard (`*.66`) → filtered; `*.wagou.fr` rewritten to active machine LAN IP → direct Traefik, bypasses Cloudflare |
| Remote client, Tailscale DNS **on** (phone, personal Mac) | All queries → global nameserver `100.97.36.56` (prime AdGuard, via Tailscale quad100) → filtered everywhere, incl. ad/tracker blocking. Split rule for `wagou.fr` points at the same server (redundant). **If prime/AdGuard is down, DNS fails while Tailscale is connected** — toggle Tailscale off to fall back to local DNS |
| Remote client, no Tailscale | `*.wagou.fr` → Cloudflare public DNS → Tunnel → active machine Traefik. All other domains use the local network resolver, unfiltered |
| alan-mac (Tailscale DNS off) | Corporate/local DNS for everything, including `*.wagou.fr` (public Cloudflare path). Tailscale subnet routes still work; DNS is the only opt-out |
| Servers themselves | Own AdGuard first (`host.serverIP`), `1.1.1.1` fallback (`adguardhome/default.nix`); tailscaled runs with `--accept-dns=false` |

### Tailscale console state (*manual*, admin.tailscale.com → DNS)

Verified by screenshot 2026-12-25:

- MagicDNS: `tail0f5b12.ts.net` (`100.100.100.100`)
- Split DNS: `wagou.fr` → `100.97.36.56`
- **Global nameservers: `100.97.36.56` with "Override DNS servers" ON**

Per-device "Use Tailscale DNS settings" (default on) decides whether a device
consumes the above; alan-mac has it off. Prime advertises only the LAN subnet
route `192.168.68.0/24` (`common/services/tailscale.nix`) — **no exit node**,
so non-DNS traffic never hairpins through home. SSH to LAN IPs works from
anywhere via the subnet router.

## HTTP routing tiers

All web traffic terminates at Traefik (80/443, Podman-socket provider,
`proxy` network) on the active machine. Subdomain lists are the machine's
`variables.nix` contract (`AGENTS.md` "Gotchas"):

| Tier | Subdomains | Remote path (no Tailscale) | LAN / Tailscale path |
|---|---|---|---|
| `serviceTunnelSubdomains` | e.g. `dash vault pixel guard home tape auth … play node` (full list in `variables.nix`) | Cloudflare DNS CNAME (*manual*, per-host record) → Tunnel → ingress `https://<serverIP>:443` (`cloudflared/default.nix`) → Traefik → Podman service | AdGuard rewrite → `<serverIP>:443` direct |
| `appTunnelSubdomains` | `creneau`, `creneau-preview` | Same tunnel ingress → Traefik → Dokploy Traefik `host.containers.internal:9080` → Docker Swarm app | Same, direct |
| `dnsOnlySubdomains` | `satisfactory`, `mail`, `mc` | Public DNS-only A (grey cloud) → home WAN IP `90.0.147.27` → Deco port forward → host ports (below). All three verified `90.0.147.27` on 2026-12-27. `mc` previously had **no specific record** and fell through to the `*.wagou.fr` tunnel wildcard (proxied); fixed 2026-12-27 by creating a specific DNS-only A record for `mc.wagou.fr` → `90.0.147.27`, verified via `dig @1.1.1.1` (local resolver caches may lag) | AdGuard rewrite → LAN IP → host ports directly |

Pelican panel (`play`) and Wings API (`node`) are regular tunnel services;
game traffic itself bypasses Traefik/Tunnel entirely (`pelican/default.nix`).

## Ports

Host firewall (`common/services/firewall.nix`, plus Pelican additions).
Internal-only ports (ttyd, webhook, HA, Dokploy UI/Traefik) are bound to
loopback/LAN/`podman+` per that file — not repeated here.

| Ports | Proto | Purpose |
|---|---|---|
| 22 | TCP | SSH (key-only) |
| 53 | TCP+UDP | AdGuard DNS on LAN IP, Tailscale IP, loopback → container 5353 |
| 80, 443 | TCP | Traefik entrypoints (also Tunnel origin `:443`) |
| 25, 465, 587, 143, 993, 4190 | TCP | Stalwart mail (SMTP/IMAP) via Deco forwards |
| 7777, 8888 | TCP+UDP / TCP | Satisfactory game server via Deco forwards |
| 25565 | TCP+UDP | Minecraft (Pelican allocation) via Deco forwards |
| 2022 | TCP | Pelican Wings SFTP |
| 10000 | UDP | Jitsi Videobridge media |

Router port forwards must point at the *active* machine and move on failover.

## Router (Deco, *manual* config)

- LAN subnet `192.168.68.0/24`, IPv6 enabled
- DHCP DNS (IPv4): `192.168.68.66`; WAN DNS: AdGuard primary, `1.1.1.1` / `2606:4700:4700::1111` fallback
- DHCP reservation: prime MAC → `192.168.68.66`
- Port forwards → active machine: Satisfactory `7777/8888`, Minecraft `25565`, mail ports above

## Failover and backup status

- **Prime is active** (re-verified 2026-12-27 over SSH). **Clone is standby**: config
  deployed in repo, containers disabled by default, machine offline at
  verification (Tailscale last seen ~106d earlier). Failover = start clone containers, repoint Cloudflare
  CNAMEs to the `wagou-clone` tunnel, move Deco forwards to `192.168.68.62`
  — operational steps in [Failover](failover.md).
- **Backup implemented 2026-12-27 (local only)**: Zerobyte on prime
  (`backup.wagou.fr`, service `common/services/zerobyte/`) runs daily
  per-service Restic jobs (03:00 parallel) + hourly central DB dumps to the
  local repo `/var/lib/zerobyte/repositories/wagou-prime`. The clone mirror
  (append-only rest-server on clone) is **not built — clone is offline**, so
  backups do not yet survive prime loss. Jobs, dump webhooks, restore
  procedure, and gotchas: [Backup](backup.md).
- Failover caveat introduced by global DNS override: while clone is offline,
  Tailscale-DNS clients depend on prime alone for all resolution.

## External / manual state inventory

Not in NixOS config; changes here must be reflected above:

- **Tailscale admin console**: MagicDNS, split + global nameservers,
  Override toggle (state above); subnet-route approval for both servers;
  per-device "Use Tailscale DNS settings"
- **Cloudflare**: OVH-registered `wagou.fr` zone, per-subdomain CNAME to the
  active tunnel (`cloudflared tunnel route dns …`, done once per host),
  bare-domain redirect `wagou.fr → https://dash.wagou.fr`, WAF rate limiting;
  Let's Encrypt wildcard via DNS-01 (Traefik). DNS-only exceptions with
  specific A records (grey cloud, must beat the `*.wagou.fr` tunnel wildcard):
  `satisfactory`, `mail`, `mc` → WAN IP (see routing tiers above)
- **Deco router**: settings above

## Sources

| Fact | Source of truth |
|---|---|
| IPs, tunnel IDs, subdomain tiers | `prime/variables.nix`, `clone/variables.nix` |
| Tunnel ingress → Traefik | `common/services/cloudflared/default.nix` |
| DNS bindings, upstreams, filters, rewrites | `common/services/adguardhome/default.nix` |
| Subnet route, `--accept-dns=false`, GRO fix | `common/services/tailscale.nix` |
| Firewall / published ports | `common/services/firewall.nix` |
| Traefik entrypoints, Dokploy forward | `common/services/traefik/default.nix` |
| Pelican panel/Wings/game ports | `common/services/pelican/default.nix` |
| Failover operations | `docs/content/wagoucorp/failover.md` |
