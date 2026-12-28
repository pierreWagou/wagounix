---
title: "Services"
weight: 20
menu:
  main:
    parent: wagoucorp
    weight: 20
aliases: ["/wagoulab/services/", "/wagoulab/services.html"]
---

Single canonical inventory for wagoucorp. When adding or removing a service, update this
page in the same commit (see [Adding services & apps](adding-services.md)) — do not copy
these tables into the skills or READMEs, link here instead. Subdomain tiers themselves
live in `prime/variables.nix` / `clone/variables.nix` (mirrored); routing tiers and
ports are canonical in [Topology](topology.md).


## NixOS-managed services (Podman / quadlet-nix)

| Service | NixOS config | Container port | Remote URL |
|---|---|---|---|
| Vaultwarden | `services/vaultwarden/` | 80 (Podman network) | `https://vault.wagou.fr` |
| Seafile | `services/seafile/` | 80 (Podman network) | `https://disk.wagou.fr` |
| Immich | `services/immich/` | 2283 (Podman network) | `https://pixel.wagou.fr` |
| Homepage | `services/homepage/` | 3000 (Podman network) | `https://dash.wagou.fr` |
| Home Assistant | `services/home-assistant/` | 8123 (Podman network) | `https://home.wagou.fr` |
| Jellyfin | `services/jellyfin/` | 8096 (Podman network) | `https://tape.wagou.fr` |
| Traefik | `services/traefik/` | 80, 443 (published to host) | - |
| AdGuard Home | `services/adguardhome/` | 5353 (mapped to host:53 on LAN/Tailscale/lo), 3000 (web UI) | `https://guard.wagou.fr` |
| Cloudflare Tunnel | `services/cloudflared/` | Outbound only | - |
| Tailscale | `services/tailscale.nix` | Native NixOS service (subnet router) | - |
| Fail2ban | `services/fail2ban.nix` | - | - |
| ttyd | `services/ttyd.nix` | 7681 (native systemd service) | `https://dev.wagou.fr` |
| rbw | `services/rbw.nix` | - (custom pinentry script) | - |
| Webhook | `services/webhook/` | 9000 (host service, native) | `https://relay.wagou.fr` |
| Renovate | `services/renovate/` | - (systemd oneshot + timer) | - |
| KitchenOwl | `services/kitchenowl/` | 8080 (Podman network) | `https://cabas.wagou.fr` |
| Authentik | `services/authentik/` | 9000 (Podman network) | `https://auth.wagou.fr` |
| OnlyOffice | `services/onlyoffice/` | 80 (Podman network) | `https://docs.wagou.fr` tunnel/internal (Seafile integration) |
| Penpot | `services/penpot/` | 8080 (Podman network, frontend) | `https://pantone.wagou.fr` |
| Stalwart Mail | `services/stalwart/` | 8080 (Podman network); mail ports 25/465/587/143/993/4190 direct | `https://mailbox.wagou.fr` + `mail.wagou.fr` (DNS-only) |
| Firecrawl | `services/firecrawl/` | 3002 (Podman network) | `https://crawl.wagou.fr` |
| Zulip | `services/zulip/` | 80 (Podman network) | `https://channel.wagou.fr` |
| Jitsi | `services/jitsi/` | 8000 (web, Podman network); UDP 10000 media direct | `https://nightcall.wagou.fr` |
| Mosquitto | `services/mosquitto/` | 1883 (native NixOS service, not a container) | internal (MQTT for Home Assistant) |
| Pelican (panel + Wings) | `services/pelican/` | 80 (panel), 8080 (Wings API) (Podman network); SFTP 2022 direct | `https://play.wagou.fr`, `https://node.wagou.fr` |
| Satisfactory (game server) | Pelican-managed (`services/pelican/`) | host networking (UDP/TCP 7777, 8888) | `satisfactory.wagou.fr` (DNS-only, no HTTPS); Minecraft allocations use `mc.wagou.fr` (25565) |
| Zerobyte | `services/zerobyte/` | 4096 (Podman network) | `https://backup.wagou.fr` |
| Branding (imgproxy) | `services/branding.nix` | 8080 (Podman network) | `https://assets.wagou.fr` |
| Dokploy | `services/dokploy/` | 3001 (UI, published to 127.0.0.1), 9080 (Traefik, internal) | `https://apps.wagou.fr` |

## Dokploy-managed apps (Docker Swarm)

| App | Image | Remote URL | Notes |
|---|---|---|---|
| Creneau (prod) | `ghcr.io/pierrewagou/creneau:latest` | `https://creneau.wagou.fr` | Persistent bind mount `/var/lib/creneau:/app/data`, no `SEED_ON_INIT` |
| Creneau (preview) | `ghcr.io/pierrewagou/creneau:latest` | `https://creneau-preview.wagou.fr` | `SEED_ON_INIT=true`, seeded with fake data on first boot |


## Service modules by directory

One dir per service — `<name>/default.nix` (+ `<name>/secrets.yaml` if it needs secrets), built with `lib/web-service.nix` (`mkWebService` / `mkPostgres` / `mkValkey`).

| File | Purpose |
|---|---|
| `default.nix` | Imports all service dirs |
| `lib/web-service.nix` | Shared helpers: `mkWebService` (proxy network, `noNewPrivileges`, Traefik labels), `mkPostgres`, `mkValkey` |
| `podman.nix` | Podman runtime, quadlet-nix shared `proxy` network |
| `secrets.nix` | Shared-only sops-nix declarations (`cloudflare-dns-token`, password hashes, `rbw-master-password`); per-service secrets live in `<name>/secrets.yaml` with `sopsFile = ./secrets.yaml` |
| `traefik/` | Traefik reverse proxy container (Let's Encrypt, HSTS headers, Cloudflare trusted IPs) |
| `vaultwarden/` | Password manager container |
| `seafile/` | File sync & sharing (Seafile MC + SeaDoc + MariaDB + Redis, OIDC SSO via Authentik) |
| `immich/` | Photo management (server, ML, PostgreSQL, Redis — 4 containers + internal network) |
| `adguardhome/` | DNS server container, ad blocking, blocklists, local DNS rewrites |
| `cloudflared/` | Cloudflare Tunnel container |
| `tailscale.nix` | Tailscale VPN (native NixOS service, subnet router for `192.168.68.0/24`) |
| `homepage/` | Homepage dashboard container (Catppuccin theme via branding module, service widgets, imgproxy backgrounds) |
| `authentik/` | Identity provider / SSO — OIDC (server, worker, PostgreSQL, Redis) |
| `onlyoffice/` | Document server (Seafile integration) |
| `penpot/` | Design & prototyping (frontend + backend + PostgreSQL + Valkey) |
| `stalwart/` | Email server (LDAP auth via Authentik) |
| `firecrawl/` | Web scraping API (api + Playwright + Redis + RabbitMQ + Postgres + SearXNG) |
| `branding.nix` | Shared Catppuccin theme + imgproxy assets server (logos, backgrounds, favicon, CSS) |
| `branding-assets/` | Source images and favicon served via imgproxy (`assets.wagou.fr`) |
| `home-assistant/` | Home automation container |
| `jellyfin/` | Media server container with Intel hardware transcoding |
| `fail2ban.nix` | Brute force protection |
| `firewall.nix` | Firewall rules (ports 22, 53, 80, 443) |
| `ttyd.nix` | Web terminal for remote dev access (Catppuccin theme, Nerd Font, plain zsh, native systemd service) |
| `rbw.nix` | Custom pinentry script for rbw (reads master password from sops secret) |
| `pelican/` | Pelican panel + Wings (subdomains `play`/`node`); hosts the Satisfactory/Minecraft game servers (game traffic direct, DNS-only `satisfactory`/`mc`, Wings SFTP 2022) |
| `zulip/` | Zulip chat (subdomain `channel`; server + PostgreSQL + Redis/RabbitMQ/memcached) |
| `jitsi/` | Jitsi Meet (subdomain `nightcall`; web + prosody + jicofo + jvb + jibri, UDP 10000 media) |
| `mosquitto/` | Mosquitto MQTT broker (native NixOS service on 1883, **not** a container — secrets stay out of the Nix store) |
| `zerobyte/` | Zerobyte backup control plane (subdomain `backup`, Restic; see Backup Strategy) |
| `dokploy/` | Dokploy PaaS — Docker Swarm stack (postgres, redis, traefik, ui), published at `apps.wagou.fr` |
| `webhook/` | GitHub webhook receiver (triggers rebuilds + Renovate) |
| `renovate/` | Dependency update bot (systemd oneshot + timer + token script) |
| `kitchenowl/` | Recipes & grocery lists container |


# Traefik routing

Traefik discovers services via the Docker/Podman provider. Each container declares Traefik labels to configure its router, TLS, and middlewares. All services share the `secure-headers@file` middleware (HSTS, X-Content-Type-Options, XSS protection).

Routing is determined by `Host()` rules matching the subdomain:

| Subdomain | Container | Container port | Notes |
|---|---|---|---|
| `vault.wagou.fr` | vaultwarden | 80 | `IP_HEADER = "X-Real-IP"` for audit logs |
| `pixel.wagou.fr` | immich-server | 2283 | - |
| `disk.wagou.fr` | seafile | 80 | SeaDoc + OIDC SSO via Authentik |
| `guard.wagou.fr` | adguard | 3000 | Web UI |
| `dash.wagou.fr` | homepage | 3000 | Dashboard (backgrounds via imgproxy) |
| `auth.wagou.fr` | authentik-server | 9000 | Identity provider / SSO (OIDC) |
| `assets.wagou.fr` | imgproxy | 8080 | Branding assets (logos, backgrounds, favicon) |
| `home.wagou.fr` | home-assistant | 8123 | - |
| `tape.wagou.fr` | jellyfin | 8096 | Intel VAAPI/QSV hardware transcoding |
| `dev.wagou.fr` | ttyd (host service) | 7681 | Routed via file provider dynamic config (not container labels) |
| `relay.wagou.fr` | webhook (host service) | 9000 | File provider dynamic config (not container labels) |
| `cabas.wagou.fr` | kitchenowl | 8080 | - |
| `mailbox.wagou.fr` | stalwart | 8080 | Web admin/API; mail protocols themselves are direct (see [Topology](topology.md)) |
| `docs.wagou.fr` | onlyoffice | 80 | Document server (Seafile integration) |
| `crawl.wagou.fr` | firecrawl-api | 3002 | Web scraping API |
| `pantone.wagou.fr` | penpot (frontend) | 8080 | Design & prototyping |
| `channel.wagou.fr` | zulip | 80 | Chat |
| `nightcall.wagou.fr` | jitsi-web | 8000 | Video meet; media UDP 10000 is direct, not via Traefik |
| `play.wagou.fr` | pelican (panel) | 80 | Game-server panel; game traffic bypasses Traefik/Tunnel |
| `node.wagou.fr` | pelican-wings | 8080 | Wings API; SFTP 2022 direct |
| `backup.wagou.fr` | zerobyte | 4096 | Backup control plane (see Backup Strategy) |
| `apps.wagou.fr` | dokploy UI | 3001 | File provider dynamic config |
| `creneau.wagou.fr` | Dokploy app | 3000 | Forwarded to Dokploy Traefik at 127.0.0.1:9080 |
| `creneau-preview.wagou.fr` | Dokploy app | 3000 | Forwarded to Dokploy Traefik at 127.0.0.1:9080 |

Canonical routing tiers and subdomain lists: [Topology](topology.md) → HTTP routing tiers; the lists themselves live in `prime/variables.nix` / `clone/variables.nix` (mirrored) — this table is a convenience copy, update it from code when adding a service.
