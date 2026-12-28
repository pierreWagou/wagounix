# Wagounix — Agent Guide

Declarative Nix flake for macOS (`nix-darwin`) + NixOS. Source of truth: `~/Projects/wagou/wagounix/`.

## Layout

- `flake.nix` — all inputs, `darwinConfigurations` (`wagou-mac`, `alan-mac` / `aarch64-darwin`), `nixosConfigurations` (`wagou-prime`, `wagou-clone` / `x86_64-linux`), `checks`, `devShells`
- `hosts/common/` — cross-platform (packages, fonts, users)
- `hosts/darwin/` — macOS platform + per-host dirs `wagou-mac/` / `alan-mac/` (`{default.nix,variables.nix,homebrew.nix,packages.nix}` each; no layer dirs)
- `hosts/nixos/wagoucorp/{common,prime,clone}/` — server config, `variables.nix` per machine (`prime`/`clone`), shared `common/services/<name>/` (one dir per service: `default.nix` + `secrets.yaml` via `lib/web-service.nix`); reader docs live in the Hugo site under `docs/content/` (`docs/content/wagoucorp/topology.md` is the canonical network topology doc — diagram, DNS/routing flows, ports, manual console/router state — link there, don't duplicate topology in other docs; the root `README.md` is the only README in the repo)
- `docs/` — Hugo site (GitHub Pages, Hextra theme via Hugo module import pinned in `docs/go.mod`): `hugo.toml` (mounts root `README.md` as homepage), `content/`, `assets/css/custom.css` (Catppuccin Mocha); build `hugo -s docs --gc --minify`, preview `mise run dev` (process-compose + Portless: `https://wagounix.localhost`, `PORTLESS=0` → `:1313`)
- `lib/checks.nix`, `lib/devshell.nix` — `nix flake check` + dev shell
- `.sops.yaml` — age keys + encryption rules; `.mise.toml` — pins standalone dev tools (`hugo` for `docs/`, `process-compose`) and auto-enters `nix develop` on `cd` (installs git hooks). Boundary: mise = dev tools, Nix = system configs + sops/hooks/formatting shell

Module layering per host: `hosts/common` → platform (`hosts/darwin` or `hosts/nixos`) → host dir. `specialArgs = { inherit inputs; host = import .../variables.nix; }` — host identity comes from `variables.nix`, never hardcode hostnames/IPs. Lists (e.g. `environment.systemPackages`) merge across modules; scalars conflict.

## Skills

Agent entrypoints live in `.agents/skills/` — load them before non-trivial work. Canonical reader documentation lives in the Hugo site (`docs/content/`); skills keep agent-critical rules inline and link to site pages instead of duplicating them. Don't re-expand skills with site content.

- `nix-config` — pointers to `docs/content/nix-config.md` + `docs/content/nix-language.md` (repo structure, module wiring, adding packages/hosts/settings, Nix patterns, dev workflow), plus inline key commands/rules
- `homeserver` — pointers to `docs/content/wagoucorp/` (services, topology, secrets, backups/failover, troubleshooting, adding services), plus inline architecture/rules

`AGENTS.md` is the index; book pages are canonical for readers, skills for agent rules. Don't duplicate either here.

## Commands

```bash
nix flake check                                            # lint (nixfmt, statix, deadnix) + build all configs
nix develop                                                # dev shell (sops, ssh-to-age, hooks); auto via mise on cd
darwin-rebuild switch --flake .#<wagou-mac|alan-mac>       # macOS activate (use `build` first to test)
sudo nixos-rebuild switch --flake .#<wagou-prime|wagou-clone>  # NixOS activate
sudo nixos-rebuild switch --flake github:pierreWagou/wagounix#wagou-prime --refresh  # rebuild on server
nix search nixpkgs <name>                                  # package search
nix flake update [<input>]                                 # update deps
```

CI (`.github/workflows/check.yml`): lint + build darwin (macos-15) + build NixOS on push to `main`/PRs.

## Conventions

- New packages: cross-platform → `hosts/common/packages.nix`; darwin-only → `hosts/darwin/packages.nix`; host-specific → `hosts/darwin/<host>/packages.nix`. GUI apps → Homebrew casks in `homebrew.nix`; CLI → nix packages. `onActivation.cleanup = "uninstall"` means removal uninstalls; `mutableTaps = false` means new taps must be flake inputs.
- New darwin host: `hosts/darwin/<host>/{default.nix,variables.nix}` (+ `homebrew.nix`/`packages.nix` as needed) + `darwinConfigurations` entry in `flake.nix` (see `nix-config` skill).
- New NixOS service: `common/services/<name>/default.nix` (dir per service, built with `lib/web-service.nix` `mkWebService`/`mkPostgres`/`mkValkey`) + import `./<name>` in `services/default.nix` + subdomain in `serviceTunnelSubdomains` (`prime`/`clone` `variables.nix`). Secrets colocated as `<name>/secrets.yaml` with `sopsFile`. User-built apps go to Dokploy, not NixOS config (see `docs/content/wagoucorp/adding-services.md`).
- macOS settings: new file in `hosts/darwin/settings/` + import in its `default.nix`.
- No home-manager — dotfiles are chezmoi-managed elsewhere.

## Gotchas (rules behind deleted comments — do not reintroduce)

- Homepage `siteMonitor` must never target host-bound ports via loopback: ttyd/webhook bind the host LAN IP, unreachable from inside containers; every failed poll logs a stack trace (~200k journal lines/day, Nov 2026).
- Firecrawl postgres DB must stay `postgres` (nuq-postgres hardcodes `cron.database_name`); renaming requires wiping the volume. Stay on Redis (upstream marks Valkey untested). Sized for one search user: 1 worker/job, minimal pools, `MemoryMax` caps on all six units.
- AdGuard: keep `schema_version` pinned (upstream migration broken); never add `prime` to subdomain lists (shadows `prime.wagou.fr`); keep the 1.1.1.1 fallback and the `.lan`/PTR overrides (removal reintroduces 2s PTR timeouts and breaks `.lan`).
- Seafile: never create the conf dir yourself — its absence is the first-init signal.
- Mosquitto runs as a native service, not a container, so secrets never land in the Nix store.
- `variables.nix` wiring contracts: `serviceTunnelSubdomains` → tunnel ingress + AdGuard rewrite + manual Cloudflare CNAME; `appTunnelSubdomains` → additionally forwarded to Dokploy; `dnsOnlySubdomains` → AdGuard rewrite only + router port forwarding.
- Journald is capped (`SystemMaxUse=500M`, `RuntimeMaxUse=128M`) and zram swap enabled because the Nov 2026 incident showed journald holding 2.2 GB RAM (+4.1 GB disk) on a box with zero stock swap.
- alan-mac: work MDM reinstalls apps as root, so the ownership fixup runs before the Homebrew step, as root, and must never fail the switch.
- darwin: `nix.enable = false` — the daemon is owned by the external Nix installer, not nix-darwin.
- Zerobyte backup hooks: per-service staging only (`.zerobyte-dump/` in each service dir). Shared staging races when the daily jobs run in parallel at 03:00; cleanup must stay scoped per service.
- Zerobyte cleanup hooks need raw `{{ getenv "..." }}` templates, never `builtins.toJSON` (escaped quotes → adnanh Go-template parse error → hooks silently 404; dump hooks unaffected).
- Zerobyte derives the repo password internally — host `restic` with the sops `ZEROBYTE_REPO_PASSWORD` fails ("wrong password"); manage snapshots via UI/API only. Jobs/schedules live in Zerobyte's DB (API-created), not declarative — recreate from the Backup Strategy table in `docs/content/wagoucorp/backup.md` if lost.

## Secrets (sops-nix)

- Encrypted `secrets.yaml` at `common/` (shared) and colocated per service (`common/services/<name>/secrets.yaml` with `sopsFile = ./secrets.yaml`); rules in `.sops.yaml` (keys: admin + all machines).
- Edit with `sops hosts/.../secrets.yaml` inside `nix develop`; shared secrets declared in `common/services/secrets.nix`, per-service secrets in `<name>/default.nix` with `sopsFile = ./secrets.yaml`; use `config.sops.placeholder.*` templates for `KEY=VALUE` env files. Never commit plaintext.
- See `docs/content/wagoucorp/secrets.md` for key locations, adding secrets, and recovery.

## Don'ts

- Don't hand-edit `flake.lock`; don't `--no-verify` bypass hooks; don't add flake inputs without `inputs.nixpkgs.follows` where applicable.
- Don't change `system.stateVersion`; don't commit another machine's `hardware.nix` (generate on target via `nixos-generate-config`).
- Don't build user apps on the server — build in CI, push to GHCR, Dokploy pulls.
- Commit + push after successful rebuilds; rebuild both NixOS machines to keep prime/clone in sync.
