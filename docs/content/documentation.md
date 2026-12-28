---
title: "About this documentation"
weight: 40
menu:
  main:
    weight: 40
aliases: ["/documentation.html"]
---

This site is built with [Hugo](https://gohugo.io/) and the
[Hextra](https://github.com/imfing/hextra) theme from the Markdown in
`docs/content/`, and published to GitHub Pages on every push to `main`
(`.github/workflows/docs.yml`). There is no content outside `docs/content/`
except:

- The root `README.md` (the only README in the repo) — it is also this
  site's homepage: `docs/hugo.toml` mounts `../README.md` as
  `content/_index.md`, so the GitHub landing page and the site homepage are
  one file. Its links are absolute GitHub/Pages URLs so they resolve in
  both contexts. All other reader docs live only in this site under
  `docs/content/`; there are no copies or stubs under `hosts/`.
- `AGENTS.md` — agent index (conventions, gotchas). Agents load it from the repo root.
- `.agents/skills/*/SKILL.md` — agent entrypoints. They keep only agent-critical
  rules and link here for canonical reader docs; do not copy site content back into them.

## Anti-drift rules

1. **One canonical home per fact.** Link, don't copy. Network facts live in
   [Topology](wagoucorp/topology.md); service facts in [Services](wagoucorp/services.md);
   secrets procedure in [Secrets](wagoucorp/secrets.md); failover loop derives
   subdomains from `variables.nix` — never hand-list them anywhere.
2. **Code is the source of truth** for IPs/subdomains (`prime/variables.nix`,
   `clone/variables.nix`), secret key names (top-level keys of each `secrets.yaml`),
   and service wiring (`common/services/<name>/default.nix`). Docs link to those
   files instead of restating values that can be read there.
3. **Update docs in the same commit as the change.** Adding/removing a service:
   update [Services](wagoucorp/services.md) (checklist in
   [Adding services & apps](wagoucorp/adding-services.md)). Changing subdomains/IPs:
   update [Topology](wagoucorp/topology.md) in the same commit.
4. **Build must stay green:** `hugo -s docs --gc --minify` runs in CI on
   every PR touching docs or `.mise.toml`. Page frontmatter carries title/weight/menu
   (weights use gaps of 10 so insertions don't force renumbering); navbar
   entries come from page frontmatter, not `hugo.toml`. Last-updated
   stamps come from git history (`enableGitInfo`).

## Build & preview

Hugo, process-compose, and Portless are standalone dev tools, so they are
pinned in `.mise.toml` (`[tools]`, with Node 24 for Portless) rather than in
the Nix devShell — Nix stays for system configs, sops/hooks, and formatting.
Install once, then build/preview (in a mise-activated shell the pinned tools
are on `PATH` directly, which is how the `process-compose.yaml` process
commands invoke them):

```bash
mise install                          # installs tools pinned in .mise.toml (hugo, process-compose, portless)
hugo -s docs --gc --minify            # output in docs/public/
mise run dev                          # local preview (process-compose.yaml: hugo serve first)
```

Local preview runs behind Portless at `https://wagounix.localhost` (start
the proxy once with `portless proxy start`): the `hugo` process in
`process-compose.yaml` passes the Portless-injected `PORT`/`PORTLESS_URL`
as `--port`/`--baseURL`, because the production `baseURL` contains the
`/wagounix/` project path and a plain `hugo serve -s docs` would only serve
under `/wagounix/`. `PORTLESS=0 mise run dev` bypasses the proxy and falls
back to direct `http://localhost:1313/`.

Site config is `docs/hugo.toml`; the Hextra theme is imported as a Hugo
module (`[[module.imports]]` in `hugo.toml`, pinned in `docs/go.mod`).
Theme is a
single fixed **Catppuccin (Mocha)** look — Hextra dark-only
(`params.theme.default = "dark"`, `displayToggle = false`) with palette
overrides in `docs/assets/css/custom.css`. The navbar logo and favicon are
the WagouCorp SVGs mounted directly from
`hosts/nixos/wagoucorp/common/services/branding-assets/` (see
`[module.mounts]` in `docs/hugo.toml`). Site layout overrides in
`docs/layouts/` adopt Hextra's `docs` templates (sidebar + breadcrumbs on
content pages, sidebar rooted at the whole site) and `hugo.toml` defines
navbar menus (WagouCorp dropdown + search); the homepage keeps Hextra's
home layout (no sidebar). To upgrade: run
`hugo mod get github.com/imfing/hextra@<tag>` (in `docs/`) and bump the
`hugo` pin in `.mise.toml` together, recheck the layout overrides against
the new Hextra docs templates, then rebuild. There is no print output.
