---
title: "Failover"
weight: 30
menu:
  main:
    parent: wagoucorp
    weight: 30
aliases: ["/wagoulab/failover/", "/wagoulab/failover.html"]
---

## When primary dies (RTO: ~10-15 min once clone mirror exists; RPO: 24h files / 1h DB dumps)

**Current gap:** the Zerobyte repo is local to prime only — if prime dies today, clone has no backup copies (mirror not built, clone offline). The restore steps below apply to targeted restores on prime and to a future clone mirror.

1. **Restore database dumps first** (from Zerobyte snapshot restore per Backup Strategy above, using each container's own env vars):
   ```bash
   sudo podman exec immich-postgres sh -c 'pg_restore -U "$POSTGRES_USER" -d "$POSTGRES_DB"' < immich.dump
   sudo podman exec authentik-postgres sh -c 'pg_restore -U "$POSTGRES_USER" -d "$POSTGRES_DB"' < authentik.dump
   sudo podman exec seafile-db sh -c 'mariadb -uroot -p"$MYSQL_ROOT_PASSWORD"' < seafile.sql
   sudo systemctl restart immich authentik seafile
   ```
2. **Switch Cloudflare DNS** (canonical loop — run from repo root; derives every tunnel-routed name from `variables.nix`, service + Dokploy app subdomains; `dnsOnlySubdomains` are *not* tunnel names and are handled in steps 3–4):
   ```bash
   subs=$(nix eval --raw --impure --expr 'let h = import ./hosts/nixos/wagoucorp/prime/variables.nix; in builtins.concatStringsSep " " (h.serviceTunnelSubdomains ++ h.appTunnelSubdomains)')
   for sub in $subs; do TUNNEL_FORCE_PROVISIONING_DNS=true cloudflared tunnel route dns wagou-clone "$sub.wagou.fr"; done
   ```
3. **Switch direct A records** (`dnsOnlySubdomains`: `satisfactory.wagou.fr`, `mail.wagou.fr`, `mc.wagou.fr`) → backup's public IP. These are DNS-only A records in Cloudflare (grey cloud), not tunnel CNAMEs — `mc` got its specific A record on 2026-12-27 so it no longer falls through to the tunnel wildcard.
4. **Switch MX record**: `wagou.fr` → backup's public IP
5. **Verify**: `curl -I https://dash.wagou.fr`

**File-based services** (Vaultwarden, Immich photos, Seafile files, HA, etc.): restore the service's whole volume from its Zerobyte snapshot (paired dump included) — do not mix a central hourly dump with another day's files. Only database-backed services (Immich, Authentik, Seafile DBs) additionally need the dump/restore step above.

## When new primary arrives

1. Install NixOS, deploy wagoucorp config
2. Restore data from backup via Restic
3. Switch Cloudflare DNS to wagou-prime: run the same canonical loop as step 2 above with `wagou-prime` instead of `wagou-clone`.
4. Update game server A record and MX record → primary's public IP
5. Move port forwarding on home router → primary IP

## When backup moves to parents' home

1. Update `wagou-clone/variables.nix`: `serverIP` → parents' LAN IP, `tailscaleIP` → new Tailscale IP, `networkInterface` → actual NIC
2. Set up port forwarding on parents' router (same ports as primary)
3. Backups continue over Tailscale

## Port forwarding

| Port | Protocol | Purpose |
|---|---|---|
| 7777, 8888 | TCP+UDP | Satisfactory game server |
| 25, 465, 587 | TCP | Stalwart SMTP |
| 143, 993, 4190 | TCP | Stalwart IMAP/Sieve |

Port forwarding switches to whichever machine is active. Cloudflare Tunnel (web services) needs no port forwarding.

## Services vs Apps — two-tier deployment model

The homeserver uses a **two-tier deployment model**:

| Tier | What | Managed by | Container runtime | Config location |
|---|---|---|---|---|
| **Services** | Infrastructure & homelab services (Vaultwarden, Immich, Jellyfin, etc.) | NixOS / quadlet-nix | Podman | `hosts/nixos/wagoucorp/common/services/<name>/` (dir per service, via `lib/web-service.nix`) |
| **Apps** | User-built applications (creneau, future apps) | Dokploy | Docker (Swarm) | Dokploy UI + app repo `docker-compose.yml` |

**Services** are declared in the wagounix flake and deployed via `nixos-rebuild switch`. They run as Podman containers on the shared `proxy` network, discovered by Traefik via Podman labels.

**Apps** are deployed via **Dokploy** (`apps.wagou.fr`), a self-hosted PaaS running as a Docker Swarm stack on the same server. Dokploy manages container lifecycle, rolling deploys, environment variables, and volumes. Apps use pre-built Docker images from GHCR (built by CI — never built on the server).

## Routing architecture

Canonical tiers (service -> Traefik -> Podman, app -> Dokploy Traefik
:9080, dnsOnly -> direct host ports) are documented in
`docs/content/wagoucorp/topology.md`. Both subdomain lists are
defined per machine in `hosts/nixos/wagoucorp/{prime,clone}/variables.nix`
(keep them mirrored) and automatically wire up: Cloudflare Tunnel ingress
rule, AdGuard Home DNS rewrite, and the NixOS Traefik router.


## Container runtimes

- **Podman** (quadlet-nix): used for NixOS-managed services. Containers on the `proxy` Podman network. Traefik listens on the Podman socket (`/run/podman/podman.sock`) for label discovery.
- **Docker Swarm** (Dokploy): used for user apps. Containers on the `apps` Docker overlay network. Dokploy has its own Traefik instance on port 9080 (internal) that NixOS Traefik forwards app subdomains to.

Tailscale runs as a native NixOS service (not a container) and acts as a subnet router, advertising the home LAN (`192.168.68.0/24`). This provides remote SSH access and access to any LAN device from anywhere. The Beelink's Tailscale IP is `100.97.36.56`.

IMPORTANT: AdGuard Home DNS rewrites for `*.wagou.fr` point to the local IP so LAN devices bypass Cloudflare and connect directly to Traefik HTTPS.
IMPORTANT: AdGuard Home DNS is published on specific IPs (`192.168.68.66`, Tailscale IP, `127.0.0.1`) on port 53, mapped to container port 5353. This avoids conflicts with Podman's aardvark-dns which binds port 53 on bridge gateway IPs. The firewall restricts access to known interfaces only.
