---
title: "Adding services & apps"
weight: 70
menu:
  main:
    parent: wagoucorp
    weight: 70
aliases: ["/wagoulab/adding-services/", "/wagoulab/adding-services.html"]
---

Dokploy is the PaaS layer for user-built applications. Access it at `https://apps.wagou.fr`.

## Adding a new Dokploy app

**1. In `variables.nix`** — add the subdomain to `appTunnelSubdomains`:
```nix
appTunnelSubdomains = [
  "creneau-preview"
  "creneau"
  "mynewapp"  # <-- add here
];
```
This auto-wires the Cloudflare Tunnel ingress, AdGuard DNS rewrite, and NixOS Traefik → Dokploy forward router.

**2. Run `nixos-rebuild switch`** to apply the routing changes.

**3. In Dokploy UI** — create the application:
- Source: **Docker image** → `ghcr.io/<owner>/<app>:latest` (pre-built in CI, never build on server)
- Domain: `mynewapp.wagou.fr` port `<app port>`
- Volume: **bind mount** `/var/lib/<appname>:/data` for persistence
- Env vars: configure per environment (preview vs prod)

## Preview vs production environments

Apps should have two Dokploy environments:
- **Preview** (`app-preview.wagou.fr`): `SEED_ON_INIT=true` or equivalent, uses `latest` image tag
- **Production** (`app.wagou.fr`): no seed, uses `latest` or pinned image tag, persistent bind mount

Key principle: **same image, different env vars** — never separate Dockerfiles or images per environment.

## Deployment best practices

- **Build in CI** (GitHub Actions), push to GHCR, Dokploy pulls the pre-built image
- **Docker image source** — not Git provider (avoids building on the server)
- **Bind mounts** for persistent data (not named volumes) — easier to backup and inspect
- **Persistent data** lives at `/var/lib/<appname>/` on the host
- **To reset an app's DB**: `ssh wagoucorp`, `rm /var/lib/<appname>/<db file>`, redeploy in Dokploy UI
- **GHCR public images**: no registry registration needed in Dokploy — just use full image reference `ghcr.io/<owner>/<app>:<tag>`


# Adding a new NixOS service

This is for **infrastructure/homelab services** managed by NixOS (Podman/quadlet-nix). For user-built apps, use Dokploy instead (see section above).

## Step 1 — Create the service dir

Create `common/services/<newservice>/default.nix` using the shared helper (don't hand-write Traefik labels):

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

The helper sets the `proxy` network, `noNewPrivileges`, and the Traefik labels (`Host()` rule, `websecure`, `secure-headers@file`). For Postgres/Valkey sidecars use `ws.mkPostgres` / `ws.mkValkey` (see `immich/`). Variants (`exposeViaTraefik = false`, `networks = [ "host" ]`, `devices`, `healthCmd`, …) are documented in `lib/web-service.nix`.

## Step 2 — Import it

Add `./<newservice>` to the imports in `common/services/default.nix`.

## Step 3 — Add subdomain to variables

Add the subdomain to `serviceTunnelSubdomains` in **both** `hosts/nixos/wagoucorp/prime/variables.nix` and `hosts/nixos/wagoucorp/clone/variables.nix` (keep the lists mirrored):

```nix
# in prime/variables.nix AND clone/variables.nix (keep mirrored):
serviceTunnelSubdomains = [
  # ...existing entries...
  "newservice" # <-- add your new subdomain here
];
```

This automatically wires up:
- DNS rewrite in AdGuard Home (local HTTPS bypass)
- Tunnel ingress rule in cloudflared (remote access)
- NixOS Traefik router pointing directly to the Podman container

## Step 4 — Add secrets (if needed)

Create `common/services/<newservice>/secrets.yaml` (via `sops`) and declare each key in the service module with `sopsFile = ./secrets.yaml`:

```nix
sops.secrets.newservice-secret = {
  sopsFile = ./secrets.yaml;
  mode = "0400";
};

# If the service needs KEY=VALUE env format:
sops.templates."newservice.env" = {
  content = "SECRET=${config.sops.placeholder.newservice-secret}\n";
};
```

(`.sops.yaml` already covers `common/services/*/secrets.yaml` — no new rule needed.)

## Step 5 — Add Cloudflare DNS route

Run `cloudflared tunnel route dns wagou-prime newservice.wagou.fr` once from your Mac (requires `cert.pem` from `cloudflared login`).

## Step 6 — Deploy

```bash
git add -A && git commit -m "feat: add newservice" && git push
sudo nixos-rebuild switch --flake github:pierreWagou/wagounix#wagou-prime --refresh
```

NOTE: The clone disables all quadlet containers by default (`clone/services-disabled.nix`) — rebuilding it picks up the new service definition but leaves it idle until failover. Rebuild both to keep them in sync.
