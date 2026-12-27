# Wagounix

One declarative Nix flake for all machines: macOS workstations (`nix-darwin`)
and the `wagoulab` NixOS homeserver (primary + warm standby).

```mermaid
flowchart TD
    Flake[flake.nix]
    Common[hosts/common — packages, fonts, users]
    Darwin[hosts/darwin — wagou-mac / alan-mac]
    Wagoulab[hosts/nixos/wagoulab — common + prime/clone]
    Services[Podman services via lib/web-service.nix]
    Flake --> Common
    Flake --> Darwin
    Flake --> Wagoulab
    Wagoulab --> Services
```

## Machines

| Profile | System | Description |
|---|---|---|
| `wagou-mac` | aarch64-darwin | Personal Mac (Apple Silicon) |
| `alan-mac` | aarch64-darwin | Work Mac |
| `wagou-prime` | x86_64-linux | Homeserver primary (Podman services) |
| `wagou-clone` | x86_64-linux | Homeserver warm standby (services disabled by default, enabled on failover) |

## Start here

- [Wagoulab](wagoulab/index.md) — services, hardware, security, quick reference.
- [Network topology](wagoulab/topology.md) — canonical diagram, DNS/routing flows, ports, manual Tailscale/Cloudflare/Deco state.
- [Services](wagoulab/services.md) — canonical service inventory.
- [Flake, hosts & Darwin](nix-config.md) — module wiring, adding packages/hosts/settings.
- [About this documentation](documentation.md) — where facts live, how to build/preview.

## Quick reference

| Action | Command |
|---|---|
| Rebuild Mac | `darwin-rebuild switch --flake .#<profile>` |
| Rebuild NixOS | `sudo nixos-rebuild switch --flake .#<profile>` |
| Test build (no activate) | `darwin-rebuild build --flake .#<profile>` |
| Update deps | `nix flake update` |
| Search package | `nix search nixpkgs <name>` |
| Run all checks | `nix flake check` |
| Enter dev shell | `nix develop` |
| Build this book | `mise exec -- mdbook build docs` |
| Preview this book | `mise exec -- mdbook serve docs` |

Agent instructions (`AGENTS.md`, `.agents/skills/`) stay in the repo root and
link to these pages; they are not duplicated here.
