<div align="center">

![header](https://capsule-render.vercel.app/api?type=waving&height=220&color=0:cba6f7,25:b4befe,50:89dceb,75:f5c2e7,100:f38ba8&text=Wagounix&fontSize=60&fontColor=11111b&desc=one%20flake%20to%20rule%20them%20all&descSize=18&descAlignY=62&descAlign=50&fontAlignY=38&animation=fadeIn&fontAlign=50)

[![Check](https://github.com/pierreWagou/wagounix/actions/workflows/check.yml/badge.svg)](https://github.com/pierreWagou/wagounix/actions/workflows/check.yml)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](https://github.com/pierreWagou/wagounix/blob/main/LICENSE)
![Nix Flake](https://img.shields.io/badge/Nix-Flake-5277C3?logo=nixos&logoColor=white)
![nix-darwin](https://img.shields.io/badge/nix--darwin-macOS-000000?logo=apple&logoColor=white)
![NixOS](https://img.shields.io/badge/NixOS-Linux-5277C3?logo=nixos&logoColor=white)

</div>

## Overview

Declarative Nix flake managing multiple machines through layered modules —
cross-platform packages/config, OS-specific platform modules, and per-host
overrides:

- **macOS** — `wagou-mac` (personal), `alan-mac` (work), `aarch64-darwin`
- **NixOS homeserver** — `wagou-prime` (primary) + `wagou-clone` (warm standby)
  sharing `hosts/nixos/wagoucorp/common/`

## Documentation

Full documentation is a [Hugo](https://gohugo.io/) site (Hextra theme) built
from [`docs/content/`](https://github.com/pierreWagou/wagounix/tree/main/docs/content)
and published to GitHub Pages on push to `main`. This README is mounted as
the site's homepage (`docs/hugo.toml`), so this file is the single source
for both places:

- **Online:** <https://pierrewagou.github.io/wagounix/>
- **Other pages:** `docs/content/` — wagoucorp services, topology, failover,
  backups, secrets, flake/host reference
- **Preview locally:** `mise run dev` (Hugo serve behind Portless at
  <https://wagounix.localhost>; `PORTLESS=0 mise run dev` falls back to
  `http://localhost:1313/`) or `hugo serve -s docs`

Agent instructions stay in
[`AGENTS.md`](https://github.com/pierreWagou/wagounix/blob/main/AGENTS.md) and
[`.agents/skills/`](https://github.com/pierreWagou/wagounix/tree/main/.agents/skills)
and link to the book instead of duplicating it.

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
| Build docs | `hugo -s docs --gc --minify` |

## Getting started

```bash
# macOS (Nix installer, then):
sudo nix run nix-darwin -- switch --flake github:pierreWagou/wagounix#<wagou-mac|alan-mac>

# NixOS, on the server:
sudo nixos-rebuild switch --flake github:pierreWagou/wagounix#wagou-prime --refresh
```

Git hooks auto-install via [mise](https://mise.jdx.dev/) on `cd`, or with
`nix develop`. CI (`.github/workflows/check.yml`) lints and builds all
configurations on push to `main` and on PRs.

## License

[MIT](https://github.com/pierreWagou/wagounix/blob/main/LICENSE)
