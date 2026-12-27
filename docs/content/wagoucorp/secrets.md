---
title: "Secrets"
weight: 50
menu:
  main:
    parent: wagoucorp
    weight: 50
aliases: ["/wagoulab/secrets/", "/wagoulab/secrets.html"]
---

Secrets are encrypted with age and committed to Git, decrypted at NixOS activation time using the machine's SSH host key. Two locations:

- **Shared** (`hosts/nixos/wagoucorp/common/secrets.yaml`, declared in `common/services/secrets.nix`): `cloudflare-dns-token`, `wagou-password-hash`, `root-password-hash`, `rbw-master-password`
- **Per service** (`common/services/<name>/secrets.yaml`, declared in `<name>/default.nix` with `sopsFile = ./secrets.yaml`): everything else — each service owns its keys (e.g. `vaultwarden-admin-token`, `immich-*`, `authentik-*`, `seafile-*`, `penpot-*`, `stalwart-*`)

`.sops.yaml` has three rules: `common/secrets.yaml`, `clone/secrets.yaml`, and `common/services/*/secrets.yaml` (all readable by admin + wagou-prime + wagou-clone + wagou-mac keys).

## Current secrets — do not inventory here

Secret *key names* are the top-level keys of each `secrets.yaml` in the repo (values are
sops-encrypted; names are readable without decrypting). This doc previously carried a
hand-maintained inventory table that drifted (missing e.g. the 2026-12-24 `*-smtp-password`
keys and the Zerobyte keys). List the authoritative names, values never printed, with:

```bash
grep -hE '^[a-z0-9][a-z0-9_-]*:' \
  hosts/nixos/wagoucorp/common/secrets.yaml \
  hosts/nixos/wagoucorp/common/services/*/secrets.yaml \
  | grep -v '^sops:' | sed 's/:.*//' | sort -u
```

To see which service owns a key, grep the defining module instead
(`grep -rn "<key>" hosts/nixos/wagoucorp/common/services/<name>/default.nix`) — per-service
keys are declared next to their consumer with `sopsFile = ./secrets.yaml`, shared keys in
`common/services/secrets.nix` (`cloudflare-dns-token`, `wagou-password-hash`,
`root-password-hash`, `rbw-master-password`). SMTP sender secrets follow the
`<service>-smtp-password` naming in each service's own file.

## Encryption keys

| Key | Purpose |
|---|---|
| Admin age key (`.sops.yaml`) | Public key for encrypting. Generated with `age-keygen`, standalone (not SSH-derived) |
| Admin age private key (`~/.config/sops/age/keys.txt`) | Private key on Mac for decrypting/editing secrets |
| Homeserver SSH host key (`/etc/ssh/ssh_host_ed25519_key`) | Private key on Beelink for decrypting at activation (converted to age internally by sops-nix) |

## Editing secrets

```bash
# From the wagounix directory:
sops hosts/nixos/wagoucorp/common/secrets.yaml                  # shared secrets
sops hosts/nixos/wagoucorp/common/services/<name>/secrets.yaml  # per-service secrets
# Or in Neovim (sops.nvim auto-decrypts):
nvim hosts/nixos/wagoucorp/common/services/<name>/secrets.yaml
```

## Adding a new secret

Shared secret (used by platform config or multiple services):

1. Edit `hosts/nixos/wagoucorp/common/secrets.yaml` with `sops` — add a new key-value pair
2. Declare it in `common/services/secrets.nix` under `sops.secrets`

Per-service secret (used by one service):

1. Edit `common/services/<name>/secrets.yaml` with `sops` — add a new key-value pair
2. Declare it in `<name>/default.nix` with `sopsFile = ./secrets.yaml`:
   ```nix
   sops.secrets.my-secret = {
     sopsFile = ./secrets.yaml;
     mode = "0400";
   };
   ```
3. If the service needs `KEY=VALUE` env format, create a `sops.templates` entry:
   ```nix
   sops.templates."myservice.env" = {
     content = "SECRET_KEY=${config.sops.placeholder.my-secret}\n";
   };
   ```
4. Reference in the service config:
   - Raw secret: `config.sops.secrets.<name>.path` (resolves to `/run/secrets/<name>`)
   - Template: `config.sops.templates.<name>.path` (resolves to `/run/secrets/rendered/<name>`)

## Important notes about sops

- The admin age private key (`~/.config/sops/age/keys.txt`) is NOT in Git or chezmoi — it lives only on the Mac
- If you lose it, generate a new key with `age-keygen`, update `.sops.yaml` with the new public key, and re-encrypt with `sops updatekeys <each secrets.yaml>` (shared + every per-service file)
- The standalone age key was used instead of SSH-derived key because the SSH key is passphrase-protected (ssh-to-age can't handle passphrase-protected keys)
