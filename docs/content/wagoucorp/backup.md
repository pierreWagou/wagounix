---
title: "Backup — Zerobyte + Restic"
weight: 40
menu:
  main:
    parent: wagoucorp
    weight: 40
aliases: ["/wagoulab/backup/", "/wagoulab/backup.html"]
---

**Status (2026-12-27): LIVE on prime, local repo only.** UI: `https://backup.wagou.fr` (Authentik SSO — provider ID must be exactly `authentik`, app slug `zerobyte`; keep the local break-glass admin + download its recovery key to a password manager). Service: `common/services/zerobyte/` (quadlet via `mkWebService`, pinned image `ghcr.io/nicotsx/zerobyte:v0.47.1`, Renovate manual-review). Repo `wagou-prime-local` at `/var/lib/zerobyte/repositories/wagou-prime`. **Clone mirror NOT built** — clone is offline at parents' home; until an append-only `rest-server` mirror exists on clone, backups protect against mistakes/corruption on prime, not host/disk loss.

```mermaid
graph TD
    Jobs[Zerobyte jobs<br/>daily 03:00 parallel + hourly dumps] --> Pre[Pre-hook: per-service DB dump<br/>webhook :9000]
    Pre --> DumpDir[/var/lib/&lt;svc&gt;/.zerobyte-dump]
    Jobs --> Snap[Restic snapshot<br/>local repo on prime]
    DumpDir --> Snap
    Snap --> Post[Post-hook: scoped cleanup]
```

## Jobs and retention

Jobs/schedules live **only in Zerobyte's app DB** (created via REST API `/api/v1/backups`, not declarative) — if Zerobyte state is lost, recreate from this table. Volumes/repo are declarative (provisioning in `zerobyte/default.nix`).

| Job | Cron | Retention | Notes |
|---|---|---|---|
| `hourly-db-dumps` | `0 * * * *` | 48 hourly / 7 daily / 4 weekly / 6 monthly | Central: dumps *every* DB into `/var/lib/zerobyte-db-dumps` (incl. firecrawl + dokploy swarm PG). 1h DB-only RPO |
| 14 × `daily-<svc>` | `0 3 * * *` (parallel) | 14 daily / 8 weekly / 6 monthly | immich, seafile, seadoc, penpot, zulip, home-assistant, adguardhome, vaultwarden, kitchenowl, authentik, jellyfin, onlyoffice, mosquitto, creneau |

One volume per service (`/var/lib/<svc>`, plus `db-dumps`, `pelican`, `stalwart-v1` provisioned for future nightly jobs). Narrow mounts exclude container storage (~102 GB) by construction — no excludes file. Live DB files excluded per job instead of dumped: penpot `postgres/**`, vaultwarden/kitchenowl/home-assistant/creneau live sqlite files, jellyfin `data/jellyfin.db*`, adguardhome `work/**`.

**Not yet scheduled:** pelican nightly, stalwart nightly (needs stopped-service stop/start hooks — RocksDB has no dump path). Notifications/dead-man's-switch: **not configured** — failures are only visible in the UI.

## DB consistency: per-service dump webhooks

Shared adnanh/webhook service on the LAN IP `:9000` (`common/services/webhook/`). Hooks generated in the zerobyte module: `zerobyte-dump-<svc>` / `zerobyte-cleanup-<svc>` per dump service, plus `-all` pair for `hourly-db-dumps`. Contract:

- The dump script (`zerobyte-dump` in `zerobyte/default.nix`) verifies the `X-Zerobyte-Hook-Secret` header against `/run/secrets/rendered/webhook.env` itself — adnanh answers 200 no-op on trigger mismatch and the dump hook has no trigger-rule, so the script is the gate: wrong secret → exit 1 → HTTP 500 → Zerobyte aborts. (Cleanup hooks do carry a trigger-rule: wrong secret → 200 "rules were not satisfied", no deletion.)
- Each service hook dumps **only its own DB**, atomically (`.partial` → rename, dir mode 0700) into `/var/lib/<svc>/.zerobyte-dump/`, so the job's snapshot pairs dump + files consistently: `pg_dump -Fc` via `podman exec <svc>-postgres sh -c 'pg_dump -U "$POSTGRES_USER" -d "$POSTGRES_DB" -Fc'` (dokploy PG via docker swarm container lookup); `mariadb-dump --single-transaction` for seafile (seadoc dumps it independently into its own dir); sqlite `.backup` for vaultwarden/kitchenowl/home-assistant(+zigbee)/creneau.
- Cleanup removes **only that service's** `.zerobyte-dump/` (`all` → central dir only). Per-service staging is what makes parallel jobs safe — never reintroduce shared staging.
- No-DB jobs (adguardhome, jellyfin, onlyoffice, mosquitto) have **no webhooks**. OnlyOffice has no `pg_dump` in its container — file-copy only, no dump.
- Secrets: `zerobyte-hook-secret` in `webhook/secrets.yaml`; `zerobyte-app-secret` + `zerobyte-repo-password` in `zerobyte/secrets.yaml` (sops templates).

## Restore (drill-verified 2026-12-27)

Targeted restores only — **never `restic restore latest --target /`**. Via UI or API: `POST /api/v1/repositories/<repoShortId>/restore` with `include: ["/var/lib/<svc>/.zerobyte-dump"]` (**directory**, not file — file include fails) and `targetPath: /var/lib/zerobyte/restore-drill`; files land flat in the target. Then e.g. `pg_restore` into a scratch/live PG container using *its* env vars (`-U "$POSTGRES_USER" -d "$POSTGRES_DB"`), or sqlite `integrity_check`. Verified: authentik dump → scratch Postgres, 0 errors / 215 tables; vaultwarden sqlite → ok, 29 tables, 6 users.

**Direct `restic` CLI on the host does not unlock this repo**: Zerobyte derives the repo password internally, so `ZEROBYTE_REPO_PASSWORD` from sops/env gives "wrong password or no key found" even inside the container. Manage snapshots only via UI/API: run job `POST /backups/<shortId>/run`, delete snapshot `DELETE /repositories/<shortId>/snapshots/<snapshotId>` (async task — poll `/tasks/<taskId>`), update schedule `PATCH /backups/<shortId>` (must resend `repositoryId` + `cronExpression`; preserve `maxRetries`/`retryDelay` from GET or they reset to defaults). API auth: `x-api-key` header (mint in Settings → API keys; revoke provisioning keys after use). Beware rate limiting (HTTP 429) after bursts of failed auth calls.

## Gotchas

- Cleanup hooks **must** be raw template strings with unescaped `{{ getenv "..." }}` (like the rebuild/renovate hooks). `builtins.toJSON` escapes the quotes → Go template parse error (`unexpected "\\"`) → hooks silently 404 while dump hooks (no template vars) load fine.
- Push-triggered `nixos-upgrade` on prime can race a manual `nixos-rebuild` (transient-unit error, webhook briefly down). After any switch, verify `readlink /run/current-system`.
- Parallel 03:00 batch measured (incremental): peak ~77% CPU for ~2s on 16 cores, +0.6 GB RAM, loadavg 0.85→1.40 — comfortable. First/post-change runs will be heavier.
