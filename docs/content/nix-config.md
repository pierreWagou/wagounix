---
title: "Flake, hosts & Darwin"
weight: 20
menu:
  main:
    weight: 20
aliases: ["/nix-config.html"]
---

```
wagounix/
├── flake.nix              # All inputs, darwinConfigurations, nixosConfigurations, checks, devShell
├── flake.lock             # Pinned dependency versions
├── .sops.yaml             # sops-nix encryption rules (age public keys)
├── .mise.toml             # Auto-activates nix develop on cd (installs git hooks)
├── lib/
│   ├── checks.nix         # Flake checks (lint + build all configs)
│   └── devshell.nix       # Dev shell definition (sops, ssh-to-age, git hooks)
│
├── hosts/
│   ├── common/                    # Cross-platform modules
│   │   ├── default.nix            # Imports packages, fonts, users
│   │   ├── packages.nix           # Cross-platform CLI packages (all machines)
│   │   ├── fonts.nix              # Cross-platform fonts (all machines)
│   │   └── users.nix              # Cross-platform user config (all machines)
│   ├── darwin/                    # macOS platform base
│   │   ├── default.nix            # Imports configuration, dock, homebrew, icons, packages, settings
│   │   ├── configuration.nix      # nix-darwin system config (stateVersion, PAM Touch ID)
│   │   ├── dock.nix               # wagou.dock options module (dock app categories)
│   │   ├── homebrew.nix           # Common Homebrew brews, casks, taps
│   │   ├── icons.nix              # Custom macOS app icons
│   │   ├── packages.nix           # Darwin-only nix packages (cocoapods, spicetify, etc.)
│   │   ├── icons/                 # .icns icon files
│   │   ├── settings/              # macOS system defaults
│   │   │   ├── default.nix        # Imports all settings modules
│   │   │   ├── dock.nix
│   │   │   ├── finder.nix
│   │   │   ├── keyboard.nix
│   │   │   └── ...
│   │   ├── wagou-mac/             # Personal Mac (aarch64-darwin)
│   │   │   ├── default.nix        # Imports packages, homebrew
│   │   │   ├── variables.nix
│   │   │   ├── packages.nix       # Personal nix packages (android-tools, mas)
│   │   │   └── homebrew.nix       # Personal casks (Steam, Ankama, etc.) + masApps
│   │   └── alan-mac/              # Work Mac (aarch64-darwin)
│   │       ├── default.nix        # Imports homebrew, packages; sets wagou.dock.communication/development
│   │       ├── variables.nix
│   │       ├── homebrew.nix       # 1password, figma, notion, slack
│   │       └── packages.nix       # awscli2, 1password-cli
│   └── nixos/                     # NixOS platform base
│       ├── default.nix            # Imports configuration, packages
│       ├── configuration.nix      # NixOS system config (SSH, auto-updates, users)
│       ├── packages.nix           # NixOS-only packages (ghostty.terminfo, ventoy)
│       └── wagoucorp/              # Home server (x86_64-linux, prime + clone share common/)
│           ├── common/            # Shared config — services, shared secrets
│           │   ├── default.nix    # Imports services/
│           │   ├── secrets.yaml   # Shared sops-encrypted secrets
│           │   └── services/      # One dir per service: <name>/default.nix + secrets.yaml
│           │       ├── default.nix
│           │       ├── lib/web-service.nix  # mkWebService / mkPostgres / mkValkey helpers
│           │       ├── secrets.nix          # Shared-only secrets
│           │       └── <service>/           # vaultwarden, immich, seafile, authentik, ...
│           ├── prime/             # wagou-prime (primary)
│           │   ├── default.nix    # Imports hardware.nix + ../common
│           │   ├── variables.nix
│           │   └── hardware.nix   # Auto-generated hardware config (nixos-generate-config)
│           └── clone/             # wagou-clone (warm standby)
│               ├── default.nix    # Imports hardware.nix + ../common + services-disabled.nix
│               ├── variables.nix
│               ├── hardware.nix
│               └── services-disabled.nix  # Disables all quadlet containers by default
│
└── .github/workflows/check.yml   # CI: lint + build darwin + build NixOS
```

# How the flake is wired

## Module layering

Each configuration loads modules in order:

1. **Common** (cross-platform) — `hosts/common` (packages, fonts, users)
2. **Platform** — `hosts/darwin` or `hosts/nixos`
3. **Host** — `hosts/<platform>/<host>` (darwin hosts are flat: `hosts/darwin/wagou-mac`, `hosts/darwin/alan-mac`)

In `flake.nix`, this is expressed as:

```nix
# Darwin host (modules are inlined per host — there is no shared `commonModules` var)
alan-mac = nix-darwin.lib.darwinSystem {
  system = "aarch64-darwin";
  modules = [
    ./hosts/common              # common
    ./hosts/darwin              # platform
    ./hosts/darwin/alan-mac     # host
  ];
  specialArgs = { inherit inputs; host = import ./hosts/darwin/alan-mac/variables.nix; };
};

# NixOS hosts (prime + clone share common/)
wagou-prime = nixpkgs.lib.nixosSystem {
  modules = [
    inputs.sops-nix.nixosModules.sops      # secrets management
    inputs.quadlet-nix.nixosModules.quadlet # declarative Podman containers
    ./hosts/common              # common
    ./hosts/nixos               # platform
    ./hosts/nixos/wagoucorp/common  # shared services + shared secrets
    ./hosts/nixos/wagoucorp/prime   # primary: hardware.nix + variables
  ];
  specialArgs = { inherit inputs; host = import ./hosts/nixos/wagoucorp/prime/variables.nix; };
};

wagou-clone = nixpkgs.lib.nixosSystem {
  modules = [
    inputs.sops-nix.nixosModules.sops
    inputs.quadlet-nix.nixosModules.quadlet
    ./hosts/common
    ./hosts/nixos
    ./hosts/nixos/wagoucorp/common  # same shared services
    ./hosts/nixos/wagoucorp/clone   # backup: hardware.nix + variables + services-disabled.nix
  ];
  specialArgs = { inherit inputs; host = import ./hosts/nixos/wagoucorp/clone/variables.nix; };
};
```

Nix **merges lists** from all modules automatically — packages from each module are combined, not replaced.

## Host variables pattern

Each host has a `variables.nix` that exports a plain attribute set (not a module):

```nix
rec {
  username = "wagou";
  homeDir = "/Users/${username}";     # /home/${username} for NixOS
  enableRosetta = false;                # darwin only
  hostname = "wagou-prime";      # NixOS only (wagou-prime / wagou-clone)
  domain = "wagou.fr";                  # NixOS only
  serverIP = "192.168.68.66";           # NixOS only (prime .66, clone .62)
  tailscaleIP = "100.97.36.56";         # NixOS only (per machine)
  networkInterface = "enp170s0";        # NixOS only (per machine)
  lanSubnet = "192.168.68.0/24";        # NixOS only
  renderGroupGid = "303";               # NixOS only (Jellyfin/Immich HW transcode)
  timezone = "Europe/Paris";            # NixOS only
  acmeEmail = "pierre.romon@gmail.com"; # NixOS only
  adminEmail = "pierre.romon@gmail.com"; # NixOS only
  cloudflareAccountId = "...";          # NixOS only
  cloudflareTunnelId = "...";           # NixOS only (per machine: prime vs clone tunnel)
  # NixOS only — full current lists live in prime/variables.nix (mirrored in clone/variables.nix);
  # do not copy them here, they drift. Shape:
  serviceTunnelSubdomains = [ "vault" "pixel" "dash" "..." ]; # Podman/quadlet-nix services via tunnel+Traefik
  appTunnelSubdomains = [ "creneau" "creneau-preview" ]; # Dokploy apps, additionally forwarded to Dokploy
  dnsOnlySubdomains = [ "satisfactory" "mail" "mc" ]; # AdGuard rewrite only + router port forwarding, no Traefik/tunnel (raw TCP/UDP)
  valkeyImage = "docker.io/valkey/valkey:9.1.0"; # NixOS only (shared by immich, authentik, seafile Redis)
  podmanCIDRs = [ "10.89.0.0/16" "172.16.0.0/12" ]; # NixOS only
  ports = { ttyd = 7681; webhook = 9000; }; # NixOS only
  latitude = 48.8566;                   # NixOS only (for weather widgets)
  longitude = 2.3522;                   # NixOS only
}
```

These are passed via `specialArgs` and available in all modules as `{ host, ... }:`.

# Adding packages

## Cross-platform CLI tool (all machines)

Edit `hosts/common/packages.nix`:
```nix
environment.systemPackages = with pkgs; [ ... new-package ... ];
```

## Darwin-only CLI tool

Edit `hosts/darwin/packages.nix`.

## Host-specific

Edit `hosts/darwin/<host>/packages.nix` (e.g. `hosts/darwin/wagou-mac/packages.nix`).

## Homebrew cask (GUI app)

Edit the appropriate `homebrew.nix` and add to the `casks` list.

## Homebrew brew (CLI formula)

Edit the appropriate `homebrew.nix` and add to the `brews` list.

## Mac App Store app

Add to `masApps` in the appropriate `homebrew.nix`:
```nix
masApps = { "App Name" = 123456789; };
```

# Adding a new darwin host

Darwin hosts are flat dirs under `hosts/darwin/` (no layer level): `wagou-mac/`, `alan-mac/`.

1. Create `hosts/darwin/<hostname>/variables.nix`:
   ```nix
   rec {
     username = "myuser";
     homeDir = "/Users/${username}";
     enableRosetta = false;
   }
   ```
2. Create `hosts/darwin/<hostname>/default.nix` (plus `homebrew.nix`/`packages.nix` if needed, imported from `default.nix`):
   ```nix
   _: { }
   ```
3. Add a `darwinConfigurations.<hostname>` entry in `flake.nix`:
   ```nix
   <hostname> = nix-darwin.lib.darwinSystem {
     system = "aarch64-darwin";
     modules = [
       ./hosts/common
       ./hosts/darwin
       ./hosts/darwin/<hostname>
     ];
     specialArgs = {
       inherit inputs;
       host = import ./hosts/darwin/<hostname>/variables.nix;
     };
   };
   ```

# Adding a new NixOS host

WagouCorp hosts share `hosts/nixos/wagoucorp/common/` (services + shared secrets). A new machine in the pair is a thin layer:

1. Create `hosts/nixos/wagoucorp/<name>/variables.nix` (hostname, IPs, tunnel ID — mirror `serviceTunnelSubdomains` / `appTunnelSubdomains` / `dnsOnlySubdomains` from its sibling)
2. Create `hosts/nixos/wagoucorp/<name>/default.nix` importing `hardware.nix` and `../common` (plus `services-disabled.nix` if it should idle like the clone)
3. Create `hosts/nixos/wagoucorp/<name>/hardware.nix` (from `nixos-generate-config` on the target machine)
4. Add a `nixosConfigurations.<hostname>` entry in `flake.nix` following the prime/clone pattern above

For a brand-new unrelated NixOS host (not part of wagoucorp): create `hosts/nixos/<hostname>/{default.nix,variables.nix,hardware.nix}` and add a `nixosConfigurations.<hostname>` entry.

# Adding a new NixOS service (wagoucorp)

Services live in `hosts/nixos/wagoucorp/common/services/<name>/` — one dir per service with `default.nix` (+ `secrets.yaml` if it needs secrets), built with the `lib/web-service.nix` helpers (`mkWebService`, `mkPostgres`, `mkValkey`). See [Adding services & apps](wagoucorp/adding-services.md) for the full walkthrough. Summary:

1. Create `common/services/<name>/default.nix` using `ws.mkWebService { name, subdomain, image, port, ... }`
2. Import `./<name>` in `common/services/default.nix`
3. Add the subdomain to `serviceTunnelSubdomains` in **both** `prime/variables.nix` and `clone/variables.nix`
4. If secrets are needed: create `<name>/secrets.yaml` (via `sops`), declare with `sopsFile = ./secrets.yaml` in the service module (`.sops.yaml` already covers `services/*/secrets.yaml`)

# Adding macOS settings

1. Create `hosts/darwin/settings/<category>.nix`:
   ```nix
   _: {
     system.defaults.<namespace> = {
       option = value;
     };
   }
   ```
2. Add it to the imports in `hosts/darwin/settings/default.nix`

Common `system.defaults` namespaces: `dock`, `finder`, `NSGlobalDomain`, `trackpad`, `CustomUserPreferences`, `menuExtraClock`, `screencapture`, `screensaver`, `spaces`, `controlcenter`, `magicmouse`, `SoftwareUpdate`.

# Configuring the dock

`hosts/darwin/dock.nix` defines a custom `wagou.dock` options module that assembles the dock's persistent apps from named categories. Set the categories in the host's `default.nix` (`hosts/darwin/<host>/default.nix`, e.g. `alan-mac` sets `communication`/`development`):

```nix
wagou.dock = {
  communication = [ "/Applications/Thunderbird.app" "/Applications/Slack.app" ];
  browser = [ "/Applications/Zen.app" ];
  development = [ "/Applications/Visual Studio Code.app" "/Applications/Ghostty.app" ];
  others = [ "/Applications/Spotify.app" ];
};
```

Categories: `communication`, `browser`, `development`, `others`. Platform defaults live in `hosts/darwin/dock.nix`; each host overrides per category in its own `default.nix`.

# Adding custom icons

1. Place `.icns` file in `hosts/darwin/icons/`
2. Add an entry in `hosts/darwin/icons.nix`:
   ```nix
   { path = "/Applications/AppName.app"; icon = ./icons/appname.icns; }
   ```

# Adding a Homebrew tap

1. Add the tap as a flake input in `flake.nix`:
   ```nix
   homebrew-newtap = { url = "github:owner/homebrew-repo"; flake = false; };
   ```
2. Register it in `nix-homebrew.taps` in the appropriate `homebrew.nix`:
   ```nix
   nix-homebrew.taps = { "owner/homebrew-repo" = inputs.homebrew-newtap; };
   ```


# Development workflow

## Pre-commit hooks (git-hooks.nix)

Hooks auto-install when entering the dev shell. On every commit:
- **nixfmt** — formatting check
- **statix** — lint for anti-patterns
- **deadnix** — find unused code

Full builds are verified by CI after push.

## Dev shell

```bash
nix develop          # manual entry
# or just cd into the repo — mise auto-activates via .mise.toml
```

## Flake checks

```bash
nix flake check      # runs all checks + builds
```

## CI (GitHub Actions)

- **lint** — nixfmt, statix, deadnix (ubuntu-latest)
- **build-darwin** — wagou-mac, alan-mac (macos-15, parallel)
- **build-nixos** — wagou-prime, wagou-clone (ubuntu-latest)
