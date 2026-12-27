# About this documentation

This book is built with [mdBook](https://rust-lang.github.io/mdBook/) from the
Markdown in `docs/src/` and published to GitHub Pages on every push to `main`
(`.github/workflows/docs.yml`). There is no content outside `docs/src/` except:

- `AGENTS.md` — agent index (conventions, gotchas). Agents load it from the repo root.
- `.agents/skills/*/SKILL.md` — agent entrypoints. They keep only agent-critical
  rules and link here for canonical reader docs; do not copy book content back into them.
- The root `README.md` (the only README in the repo) — it is also this book's
  homepage: `docs/src/index.md` is a one-line mdBook include directive
  referencing `../../README.md`, so the GitHub landing page and the book
  homepage are one file. Its links are
  absolute GitHub/Pages URLs so they resolve in both contexts. All other
  reader docs live only in this book under `docs/src/`; there are no copies
  or stubs under `hosts/`.

## Anti-drift rules

1. **One canonical home per fact.** Link, don't copy. Network facts live in
   [Topology](wagoulab/topology.md); service facts in [Services](wagoulab/services.md);
   secrets procedure in [Secrets](wagoulab/secrets.md); failover loop derives
   subdomains from `variables.nix` — never hand-list them anywhere.
2. **Code is the source of truth** for IPs/subdomains (`prime/variables.nix`,
   `clone/variables.nix`), secret key names (top-level keys of each `secrets.yaml`),
   and service wiring (`common/services/<name>/default.nix`). Docs link to those
   files instead of restating values that can be read there.
3. **Update docs in the same commit as the change.** Adding/removing a service:
   update [Services](wagoulab/services.md) (checklist in
   [Adding services & apps](wagoulab/adding-services.md)). Changing subdomains/IPs:
   update [Topology](wagoulab/topology.md) in the same commit.
4. **Build must stay green:** `mise exec -- mdbook build docs` runs in CI
   on every PR touching docs or NixOS config.

## Build & preview

mdBook is a standalone dev tool, so it is pinned in `.mise.toml` (`[tools]`)
rather than in the Nix devShell — Nix stays for system configs, sops/hooks,
and formatting. Install once, then build/preview:

```bash
mise install                      # installs tools pinned in .mise.toml (mdbook, mprocs)
mise exec -- mdbook build docs    # output in docs/book/
mise exec -- mdbook serve docs    # local preview with reload
mise run mprocs                   # same preview under mprocs (mprocs.yaml, mdbook first)
```

In a mise-activated shell the pinned tools are on `PATH` directly (`mdbook`,
`mprocs`), which is how the `mprocs.yaml` process commands invoke them.

Book config is `docs/book.toml`; navigation is `docs/src/SUMMARY.md`. Mermaid
blocks render client-side (see `docs/mermaid-init.js`).

Theme is a single fixed **Catppuccin (Mocha)** mdBook theme — no theme
picker. It lives in `docs/theme/` (`index.hbs`, `book.js`,
`css/variables.css`), vendored from the mdBook 0.5.4 builtin theme with the
picker removed, the theme forced to `.catppuccin`, and Mocha variables
applied. On an mdBook upgrade, re-dump the builtin theme
(`mdbook init --theme` in a scratch book) and reapply those three edits.
