---
title: "Network & AdGuard Home"
weight: 60
menu:
  main:
    parent: wagoucorp
    weight: 60
aliases: ["/wagoulab/network/", "/wagoulab/network.html"]
---

Canonical topology (diagram, DNS flows, routing tiers, ports, manual console state): [Topology](topology.md).


Canonical: router (Deco) settings, DNS resolution flow per scenario,
Tailscale console state (global nameserver `100.97.36.56` + Override ON,
split `wagou.fr` redundant, per-device opt-out on alan-mac), and domain
setup are documented in [Topology](topology.md). Do not
restate them here.

UDP GRO optimization (unchanged): a systemd oneshot service
(`tailscale-ethtool`) runs on boot to enable UDP GRO forwarding on the
physical NIC (`enp170s0`), improving subnet router throughput. See
`services/tailscale.nix`.


# AdGuard Home configuration

Runs as a Podman container with a seed config. The declarative config from Nix is copied into the container on every start, ensuring it's always the starting point. AdGuard may migrate the schema at runtime, which is fine — the seed is reapplied on each container restart.

## Upstream DNS
- `https://dns.cloudflare.com/dns-query` (DNS-over-HTTPS)
- `https://dns.google/dns-query` (DNS-over-HTTPS)

## Blocklists

| Name | URL |
|---|---|
| AdGuard DNS filter | `https://adguardteam.github.io/HostlistsRegistry/assets/filter_1.txt` |
| Malicious URL Blocklist | `https://adguardteam.github.io/HostlistsRegistry/assets/filter_11.txt` |
| OISD Big | `https://big.oisd.nl` |
| Liste FR - French ads | `https://adguardteam.github.io/HostlistsRegistry/assets/filter_16.txt` |
