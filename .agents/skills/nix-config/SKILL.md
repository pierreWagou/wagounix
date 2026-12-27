---
name: nix-config
description: Full reference for the wagounix flake — repo structure, module wiring, adding packages/hosts/settings, dev workflow, and Nix language patterns
---

## Canonical reference (Hugo site)

Full reader reference moved to the Hugo site — read the relevant page before non-trivial work, do not duplicate it here:

- [docs/content/nix-config.md](../../../docs/content/nix-config.md) — repository structure, flake wiring, host-variables pattern, adding packages / darwin hosts / NixOS hosts / NixOS services, macOS settings, dock, icons, Homebrew taps, development workflow.
- [docs/content/nix-language.md](../../../docs/content/nix-language.md) — Nix language essentials and the module system.
- WagouCorp services/runbooks: [docs/content/wagoucorp/adding-services.md](../../../docs/content/wagoucorp/adding-services.md) (canonical service walkthrough).

Agent essentials that must stay inline are [Key commands](#key-commands) and [Important rules](#important-rules) below.

## Key commands

| Command | What it does |
|---|---|
| `darwin-rebuild switch --flake .#<profile>` | Build and activate macOS config |
| `darwin-rebuild build --flake .#<profile>` | Build without activating (test) |
| `sudo nixos-rebuild switch --flake .#<profile>` | Build and activate NixOS config |
| `nix search nixpkgs <name>` | Search for a package |
| `nix flake update` | Update all inputs |
| `nix flake update <input>` | Update a single input |
| `nix develop` | Enter dev shell (installs hooks) |
| `nix flake check` | Run all checks |

## Important rules

- ALWAYS work in `~/Projects/wagou/wagounix/` — this is the source of truth
- Use `build` first to test, then `switch` to activate
- When adding a package, check if it exists: `nix search nixpkgs <name>`
- GUI apps -> Homebrew casks; CLI tools -> nix packages (prefer nix when available)
- `onActivation.cleanup = "uninstall"` — removing a cask/brew from config WILL uninstall it
- `mutableTaps = false` — add new taps as flake inputs
- No home-manager — user dotfiles are managed by chezmoi separately
- macOS: Nix daemon is managed by the standard Nix installer (`nix.enable = false` in darwin config)
- NixOS: `system.stateVersion` must match the version at install time — never change it
- NixOS: `hardware.nix` is auto-generated per machine (`prime/`, `clone/`) — replace with real one from the server
- NixOS services: one dir per service in `common/services/<name>/`, built with `lib/web-service.nix` — don't hand-write Traefik labels; secrets colocated (`sopsFile = ./secrets.yaml`); see [adding-services.md](../../../docs/content/wagoucorp/adding-services.md) for the canonical walkthrough
- Commit and push after successful rebuilds
