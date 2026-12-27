---
title: "Troubleshooting"
weight: 80
menu:
  main:
    parent: wagoucorp
    weight: 80
aliases: ["/wagoulab/troubleshooting/", "/wagoulab/troubleshooting.html"]
---

> Canonical troubleshooting lives in this section. `docs/content/wagoucorp/_index.md` links here — do not duplicate steps there.

## Seafile branding/config not applied

`seahub_settings.py` and the Catppuccin `custom.css` are seeded automatically by an `ExecStartPre` step on every container start (Seafile only reads them from inside its self-initialized data dir, so they can't be plain mounts). The seed is skipped until first init has created the conf dir. No manual step.

## Seafile fails to start ("Failed to load environment files")

sops-nix decrypts secrets during the NixOS activation script (before services start). If Seafile can't find its environment file, check:
1. `sudo ls -la /run/secrets/rendered/seafile.env` — should exist
2. `journalctl -u seafile --no-pager | tail -20` — check for specific error
3. sops-nix does NOT use a systemd service — do NOT add `after = [ "sops-nix.service" ]`

## Ghostty terminal error when SSHing

If you see `'xterm-ghostty': unknown terminal type`, the `ghostty.terminfo` package is installed on the server. If it happens again, run `export TERM=xterm-256color` as a workaround.

## Cloudflare Tunnel not connecting

1. `systemctl status cloudflared` (quadlet-nix container unit)
2. `journalctl -u cloudflared --no-pager -f`
3. Common error: "couldn't read tunnel credentials" — check `cloudflare-credentials-prime` / `cloudflare-credentials-clone` sops secrets and credentials-file path

## 502 Bad Gateway from Cloudflare

Tunnel connected but service not responding:
1. Is Traefik running? `systemctl status traefik`
2. Is the service running? `systemctl status <service>`
3. Check Traefik logs: `journalctl -u traefik --no-pager -f`
4. Ensure the container is on the `proxy` network and has correct Traefik labels

## DNS not resolving locally

1. `scutil --dns | grep nameserver` — should show `192.168.68.66`
2. Force DHCP renewal: `sudo ipconfig set en0 DHCP`
3. Test directly: `nslookup vault.wagou.fr 192.168.68.66`
4. Do NOT use `.local` domains — macOS intercepts them for mDNS. Use `*.wagou.fr` with AdGuard Home rewrites.

## "Internet not available" on macOS

If IPv6 is enabled on the Deco and the Beelink's IPv6 DNS is configured, this should not happen. If it does, check if `captive.apple.com` is being blocked in AdGuard Home query log. If so, add an allowlist rule.

## Can't decrypt sops secrets (on Mac)

Ensure `~/.config/sops/age/keys.txt` exists and contains your age private key. If not, regenerate with `age-keygen -o ~/.config/sops/age/keys.txt` and update the public key in `.sops.yaml`, then re-encrypt with `sops updatekeys hosts/nixos/wagoucorp/common/secrets.yaml` (or the relevant `services/<name>/secrets.yaml`).
