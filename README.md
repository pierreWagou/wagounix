<div align="center">

![header](https://capsule-render.vercel.app/api?type=waving&height=220&color=0:cba6f7,25:b4befe,50:89dceb,75:f5c2e7,100:f38ba8&text=Wagounix&fontSize=60&fontColor=11111b&desc=one%20flake%20to%20rule%20them%20all&descSize=18&descAlignY=62&descAlign=50&fontAlignY=38&animation=fadeIn&fontAlign=50)

[![Check](https://github.com/pierreWagou/wagounix/actions/workflows/check.yml/badge.svg)](https://github.com/pierreWagou/wagounix/actions/workflows/check.yml)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](LICENSE)
![Nix Flake](https://img.shields.io/badge/Nix-Flake-5277C3?logo=nixos&logoColor=white)
![nix-darwin](https://img.shields.io/badge/nix--darwin-macOS-000000?logo=apple&logoColor=white)
![NixOS](https://img.shields.io/badge/NixOS-Linux-5277C3?logo=nixos&logoColor=white)

</div>

## Overview

This repository manages multiple machines through a layered, reproducible configuration:

- **Cross-platform** — shared packages, fonts, and user config across macOS and NixOS
- **Platform modules** — Homebrew, macOS settings, and icons for darwin; bootloader, networking, and services for NixOS
- **Role-based layers** — personal and work layers for macOS machines
- **Prime/clone pair** — NixOS homeserver runs as `wagou-prime` (primary) + `wagou-clone` (warm standby) sharing `wagoulab/common/`
- **Per-host overrides** — machine-specific config where needed
- **Quality gates** — pre-commit hooks via [git-hooks.nix](https://github.com/cachix/git-hooks.nix) and CI via GitHub Actions

## Architecture

Each configuration is assembled from layered modules — common packages are shared across all machines, platform modules add OS-specific config, and each host can override further.

```
  ┌───────────────────────────────────────────────────────────────┐
  │                         flake.nix                             │
  ├───────────────────────────────────────────────────────────────┤
  │                      hosts/common/                            │  common
  │                packages · fonts · users                       │
  ├──────────────────────────────────┬────────────────────────────┤
  │         hosts/darwin/            │        hosts/nixos/        │  platform
  ├────────────────┬─────────────────┼────────────────────────────┤
  │   personal/    │     alan-mac/        │        wagoulab/           │  layer / host
  │   wagou-mac     │                  │                            │
  └────────────────┴─────────────────┴────────────────────────────┘
```

## Structure

```
wagounix/
├── flake.nix          # Entrypoint — all configurations, checks, devShell
└── hosts/
    ├── common/        # Cross-platform — packages, fonts, users
    ├── darwin/        # macOS — platform config, settings, Homebrew, icons
    │   ├── personal/  # Personal Mac (wagou-mac)
    │   └── alan-mac/      # Work Mac (alan-mac)
    └── nixos/         # NixOS — platform config, services
        └── wagoulab/
            ├── common/      # Shared services (one dir per service + lib/web-service.nix)
            ├── prime/       # Primary machine (variables.nix, hardware.nix)
            └── clone/       # Backup machine (variables.nix, hardware.nix, services-disabled.nix)
```

<details>
<summary>Full directory tree</summary>

```
wagounix/
├── flake.nix
├── flake.lock
├── .sops.yaml
├── LICENSE
├── .mise.toml
├── .github/workflows/check.yml
├── lib/
│   ├── checks.nix
│   └── devshell.nix
│
└── hosts/
    ├── common/
    │   ├── default.nix
    │   ├── packages.nix
    │   ├── fonts.nix
    │   └── users.nix
    ├── darwin/
    │   ├── default.nix
    │   ├── configuration.nix
    │   ├── dock.nix
    │   ├── homebrew.nix
    │   ├── packages.nix
    │   ├── icons.nix
    │   ├── icons/                  # .icns icon files
    │   ├── settings/
    │   │   ├── default.nix
    │   │   ├── dock.nix
    │   │   ├── finder.nix
    │   │   ├── global-domain.nix
    │   │   ├── keyboard.nix
    │   │   └── ...
    │   ├── personal/
    │   │   ├── default.nix
    │   │   ├── packages.nix
    │   │   ├── homebrew.nix
    │   │   └── wagou-mac/
    │   │       ├── default.nix
    │   │       └── variables.nix
    │   └── alan-mac/
    │       ├── default.nix
    │       ├── variables.nix
    │       ├── homebrew.nix
    │       └── packages.nix
    └── nixos/
        ├── default.nix
        ├── configuration.nix
        ├── packages.nix
        └── wagoulab/
            ├── common/
            │   ├── default.nix        # Imports services/
            │   ├── secrets.yaml       # Shared secrets (sops-encrypted)
            │   └── services/          # One dir per service: <name>/default.nix + secrets.yaml
            │       ├── default.nix    # Imports all service dirs
            │       ├── lib/web-service.nix  # mkWebService / mkPostgres / mkValkey helpers
            │       ├── secrets.nix    # Shared-only secrets
            │       └── <service>/     # vaultwarden, immich, seafile, authentik, ...
            ├── prime/                 # wagou-prime (primary)
            │   ├── default.nix
            │   ├── variables.nix
            │   └── hardware.nix
            └── clone/                 # wagou-clone (warm standby, services disabled by default)
                ├── default.nix
                ├── variables.nix
                ├── hardware.nix
                └── services-disabled.nix
```

</details>

## Hosts

### macOS

| Profile | System | Layer | Description |
|---|---|---|---|
| `wagou-mac` | aarch64-darwin | personal | Personal Mac (Apple Silicon) |
| `alan-mac` | aarch64-darwin | work | Work Mac |

### NixOS

| Profile | System | Description |
|---|---|---|
| `wagou-prime` | x86_64-linux | Home server, primary (Podman services) |
| `wagou-clone` | x86_64-linux | Home server, warm standby (services disabled by default, enabled on failover) |

## Getting Started

### macOS

Profiles: `wagou-mac`, `alan-mac`

```bash
# 1. Install Nix
curl --proto '=https' --tlsv1.2 -L https://nixos.org/nix/install | sh
. /nix/var/nix/profiles/default/etc/profile.d/nix-daemon.sh

# 2. Enable flakes
mkdir -p ~/.config/nix
echo "experimental-features = nix-command flakes" > ~/.config/nix/nix.conf

# 3. Apply the configuration
sudo nix run nix-darwin -- switch --flake github:pierreWagou/wagounix#<profile>
```

### NixOS

Profiles: `wagou-prime` (primary), `wagou-clone` (warm standby)

```bash
# 1. Install NixOS with Nix
sh <(curl -L https://nixos.org/nix/install) install

# 2. Apply the configuration
sudo nixos-rebuild switch --flake github:pierreWagou/wagounix#wagou-prime --refresh
```

> Note: `hosts/nixos/wagoulab/{prime,clone}/hardware.nix` must be generated on the target machine (`sudo nixos-generate-config --show-hardware-config`) and committed to the repo before the first deploy.

### Rebuild

```bash
# macOS
darwin-rebuild switch --flake ~/Projects/wagou/wagounix#<profile>

# NixOS (local)
sudo nixos-rebuild switch --flake ~/Projects/wagou/wagounix#wagou-prime

# NixOS (from GitHub, on server)
sudo nixos-rebuild switch --flake github:pierreWagou/wagounix#wagou-prime --refresh
```

## Development

Git hooks auto-install when entering the project directory (via [mise](https://mise.jdx.dev/)), or manually with `nix develop`.

### Hooks

Managed by [git-hooks.nix](https://github.com/cachix/git-hooks.nix):

| Stage | Check | Description |
|---|---|---|
| commit | **nixfmt** | Formatting |
| commit | **statix** | Anti-pattern linting |
| commit | **deadnix** | Unused code detection |

### CI

GitHub Actions runs on push to `main` and on PRs:

| Job | Runner | Profiles |
|---|---|---|
| Lint | ubuntu-latest | nixfmt, statix, deadnix |
| Build darwin | macos-15 | wagou-mac, alan-mac (parallel) |
| Build NixOS | ubuntu-latest | wagou-prime, wagou-clone |

## Operational notes

- First Dokploy boot: run `docker swarm init` once after `nixos-rebuild switch`. Traefik on the host uses port 80 (not 8080) to avoid clashing with Dokploy's generated config.
- Failover to `wagou-clone`: services are disabled by default and started manually; Home Assistant stays off to avoid ZHA coordinator conflicts. Details in the `homeserver` skill.
- Network topology (canonical diagram, DNS/routing flows, ports, manual Tailscale/Cloudflare/Deco state): [`hosts/nixos/wagoulab/common/TOPOLOGY.md`](hosts/nixos/wagoulab/common/TOPOLOGY.md).

## Quick Reference

| Action | Command |
|---|---|
| Rebuild Mac | `darwin-rebuild switch --flake .#<profile>` |
| Rebuild NixOS | `sudo nixos-rebuild switch --flake .#<profile>` |
| Test build (no activate) | `darwin-rebuild build --flake .#<profile>` |
| Update deps | `nix flake update` |
| Search package | `nix search nixpkgs <name>` |
| Run all checks | `nix flake check` |
| Enter dev shell | `nix develop` |

## License

[MIT](LICENSE)
