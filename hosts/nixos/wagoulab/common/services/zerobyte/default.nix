{
  config,
  host,
  pkgs,
  ...
}:

let
  ws = import ../lib/web-service.nix { inherit config host; };

  organizationId = "01a2b47e-f12d-7546-9ef1-43e3c7b61987";

  volume = id: path: {
    inherit id path organizationId;
    name = id;
    backend = "directory";
    autoRemount = true;
    config = {
      backend = "directory";
      inherit path;
    };
  };

  provisioning = pkgs.writeText "zerobyte-provisioning.json" (
    builtins.toJSON {
      version = 1;
      repositories = [
        {
          id = "wagou-prime-local";
          inherit organizationId;
          name = "wagou-prime-local";
          backend = "local";
          compressionMode = "auto";
          config = {
            backend = "local";
            path = "/var/lib/zerobyte/repositories/wagou-prime";
            isExistingRepository = false;
            customPassword = "env://ZEROBYTE_REPO_PASSWORD";
          };
        }
      ];
      # One hourly volume rooted at /var/lib: dumps (staged nested at
      # /var/lib/backup-staging) and service files land in a single consistent
      # snapshot; live DB dirs/caches are excluded per-job in Zerobyte.
      # pelican/stalwart-v1 stay separate for their nightly stopped jobs.
      volumes =
        map (v: volume v.id v.path) [
          {
            id = "wagou-prime";
            path = "/var/lib";
          }
          {
            id = "pelican";
            path = "/var/lib/pelican";
          }
          {
            id = "stalwart-v1";
            path = "/var/lib/stalwart-v1";
          }
        ]
        ++ map (v: (volume v.id v.path) // { delete = true; }) [
          {
            id = "db-dumps";
            path = "/var/backup/staging";
          }
          {
            id = "immich";
            path = "/var/lib/immich";
          }
          {
            id = "seafile";
            path = "/var/lib/seafile";
          }
          {
            id = "seadoc";
            path = "/var/lib/seadoc";
          }
          {
            id = "penpot-assets";
            path = "/var/lib/penpot/assets";
          }
          {
            id = "zulip";
            path = "/var/lib/zulip";
          }
          {
            id = "home-assistant";
            path = "/var/lib/home-assistant";
          }
          {
            id = "adguardhome";
            path = "/var/lib/adguardhome";
          }
          {
            id = "vaultwarden";
            path = "/var/lib/vaultwarden";
          }
          {
            id = "kitchenowl";
            path = "/var/lib/kitchenowl";
          }
          {
            id = "omnigent";
            path = "/var/lib/omnigent";
          }
          {
            id = "jellyfin";
            path = "/var/lib/jellyfin";
          }
          {
            id = "onlyoffice";
            path = "/var/lib/onlyoffice";
          }
          {
            id = "authentik";
            path = "/var/lib/authentik";
          }
          {
            id = "mosquitto";
            path = "/var/lib/mosquitto";
          }
          {
            id = "creneau";
            path = "/var/lib/creneau";
          }
        ];
    }
  );

  # Excludes for the monolithic /var/lib hourly volume, passed to restic via
  # --exclude-file (see WEBHOOK_ALLOWED_ORIGINS note in the job config).
  # Absolute container paths; grouped as: container/docker storage, Zerobyte
  # itself, live DB dirs + sqlite files (covered by dumps in backup-staging),
  # rebuildable caches/queues, nightly-only trees (stalwart-v1, pelican volumes).
  excludesFile = pkgs.writeText "zerobyte-excludes.txt" (
    builtins.concatStringsSep "\n" [
      "/var/lib/containers/**"
      "/var/lib/docker/**"
      "/var/lib/zerobyte/**"
      "/var/lib/immich-ml-cache/**"
      "/var/lib/authentik-postgres/**"
      "/var/lib/immich-postgres/**"
      "/var/lib/firecrawl-postgres/**"
      "/var/lib/omnigent-postgres/**"
      "/var/lib/zulip-postgres/**"
      "/var/lib/seafile-mysql/**"
      "/var/lib/penpot/postgres/**"
      "/var/lib/stalwart-v1/**"
      "/var/lib/pelican/volumes/**"
      "/var/lib/stalwart-logs/**"
      "/var/lib/jitsi-storage-jibri/**"
      "/var/lib/immich-redis/**"
      "/var/lib/seafile-redis/**"
      "/var/lib/penpot-valkey/**"
      "/var/lib/zulip-redis/**"
      "/var/lib/zulip-rabbitmq/**"
      "/var/lib/zulip-memcached/**"
      "/var/lib/firecrawl-redis/**"
      "/var/lib/firecrawl-rabbitmq/**"
      "/var/lib/authentik-redis/**"
      "/var/lib/vaultwarden/db.sqlite3"
      "/var/lib/vaultwarden/db.sqlite3-wal"
      "/var/lib/vaultwarden/db.sqlite3-shm"
      "/var/lib/kitchenowl/database.db"
      "/var/lib/home-assistant/home-assistant_v2.db"
      "/var/lib/home-assistant/home-assistant_v2.db-wal"
      "/var/lib/home-assistant/home-assistant_v2.db-shm"
      "/var/lib/home-assistant/zigbee.db"
      "/var/lib/home-assistant/zigbee.db-wal"
      "/var/lib/home-assistant/zigbee.db-shm"
      "/var/lib/creneau/creneau.db"
      "/var/lib/creneau/creneau.db-wal"
      "/var/lib/creneau/creneau.db-shm"
    ]
    + "\n"
  );

  # Pre-backup hook: dump every database into the staging dir shared with the
  # Zerobyte container. Any failure exits non-zero, the webhook answers error,
  # and Zerobyte aborts the job before Restic runs (no half-consistent snapshot).
  dumpScript = pkgs.writeShellScript "zerobyte-dump" ''
    set -euo pipefail
    export PATH="/run/current-system/sw/bin:$PATH"
    # adnanh/webhook answers 200 on trigger mismatch (no-op), so re-verify the
    # header secret here: a mismatch must fail the hook (500) and abort the job,
    # never silently skip the dumps.
    expected="$(grep '^ZEROBYTE_HOOK_SECRET=' /run/secrets/rendered/webhook.env | cut -d= -f2-)"
    [ -n "''${1:-}" ] && [ "$1" = "$expected" ] || { echo "hook secret mismatch" >&2; exit 1; }
    STAGING=/var/backup/staging/dumps
    rm -rf "$STAGING"
    mkdir -p "$STAGING"
    chmod 700 "$STAGING"

    dump_pg() {
      name="$1"
      ctr="$2"
      echo "pg_dump $name ($ctr)"
      podman exec "$ctr" sh -c 'pg_dump -U "$POSTGRES_USER" -d "$POSTGRES_DB" -Fc' \
        > "$STAGING/$name.dump.partial"
      mv "$STAGING/$name.dump.partial" "$STAGING/$name.dump"
    }

    dump_pg authentik authentik-postgres
    dump_pg immich immich-postgres
    dump_pg firecrawl firecrawl-postgres
    dump_pg omnigent omnigent-postgres
    dump_pg penpot penpot-postgres
    dump_pg zulip zulip-postgres

    echo "pg_dump dokploy (docker)"
    cid="$(docker ps -q -f name=dokploy-postgres | head -n1)"
    [ -n "$cid" ] || { echo "dokploy-postgres container not found" >&2; exit 1; }
    docker exec "$cid" sh -c 'pg_dump -U "$POSTGRES_USER" -d "$POSTGRES_DB" -Fc' \
      > "$STAGING/dokploy.dump.partial"
    mv "$STAGING/dokploy.dump.partial" "$STAGING/dokploy.dump"

    echo "mariadb-dump seafile"
    podman exec seafile-db sh -c 'mariadb-dump -uroot -p"$MYSQL_ROOT_PASSWORD" --single-transaction --all-databases --routines --events' \
      > "$STAGING/seafile.sql.partial"
    mv "$STAGING/seafile.sql.partial" "$STAGING/seafile.sql"

    dump_sqlite() {
      name="$1"
      src="$2"
      [ -f "$src" ] || { echo "missing sqlite source $src" >&2; exit 1; }
      echo "sqlite $name ($src)"
      ${pkgs.sqlite}/bin/sqlite3 "$src" ".backup $STAGING/$name.sqlite.partial"
      mv "$STAGING/$name.sqlite.partial" "$STAGING/$name.sqlite"
    }

    dump_sqlite vaultwarden /var/lib/vaultwarden/db.sqlite3
    dump_sqlite kitchenowl /var/lib/kitchenowl/database.db
    dump_sqlite home-assistant /var/lib/home-assistant/home-assistant_v2.db
    dump_sqlite ha-zigbee /var/lib/home-assistant/zigbee.db
    dump_sqlite creneau /var/lib/creneau/creneau.db

    sync
    du -sh "$STAGING"
  '';

  # Post-backup hook: plaintext dumps must not outlive the run.
  cleanupScript = pkgs.writeShellScript "zerobyte-cleanup" ''
    rm -rf /var/backup/staging/dumps
    exit 0
  '';

  svc = ws.mkWebService {
    name = "zerobyte";
    subdomain = "backup";
    image = "ghcr.io/nicotsx/zerobyte:v0.47.1";
    port = 4096;
    env = {
      BASE_URL = "https://backup.${host.domain}";
      # Traefik terminates TLS and forwards to the container over HTTP.
      TRUST_PROXY = "true";
      # Authentik origin, required for Zerobyte to trust OIDC discovery/token fetching.
      TRUSTED_ORIGINS = "https://auth.${host.domain}";
      TZ = host.timezone;
      RESTIC_HOSTNAME = host.hostname;
      # Pre-backup dump webhooks can exceed the 60s default.
      WEBHOOK_TIMEOUT = "600";
      # Existing adnanh/webhook service on the LAN IP (reachable from the proxy network).
      WEBHOOK_ALLOWED_ORIGINS = "http://${host.serverIP}:${toString host.ports.webhook}";
      PROVISIONING_PATH = "/config/provisioning.json";
    };
    # /var/lib is the backup-source tree (identical host/container paths so
    # snapshot paths match the host); own state stays writable via the
    # nested mount, plus the DB-dump staging dir.
    volumes = [
      "/var/lib:/var/lib:ro"
      "/var/lib/zerobyte:/var/lib/zerobyte"
      "/var/backup/staging:/var/backup/staging"
      # Same staging dir nested under /var/lib so the wagou-prime volume
      # snapshot includes the dumps in the same consistent snapshot.
      "/var/backup/staging:/var/lib/backup-staging"
      "${provisioning}:/config/provisioning.json:ro"
      "${excludesFile}:/config/excludes.txt:ro"
    ];
    environmentFiles = [ config.sops.templates."zerobyte.env".path ];
    dataDirs = [ "/var/lib/zerobyte" ];
  };
in
{
  sops = {
    secrets = {
      zerobyte-app-secret = {
        sopsFile = ./secrets.yaml;
        mode = "0400";
      };

      zerobyte-repo-password = {
        sopsFile = ./secrets.yaml;
        mode = "0400";
      };
    };

    templates."zerobyte.env" = {
      content = ''
        APP_SECRET=${config.sops.placeholder.zerobyte-app-secret}
        ZEROBYTE_REPO_PASSWORD=${config.sops.placeholder.zerobyte-repo-password}
      '';
    };
  };

  virtualisation.quadlet.containers.zerobyte.containerConfig = svc.containerConfig;

  # Dump/cleanup hooks on the shared webhook service, fired by Zerobyte
  # backup jobs (secret header checked by the trigger rule).
  services.webhook.hooksTemplated = {
    zerobyte-dump = ''
      {
        "id": "zerobyte-dump",
        "execute-command": "/run/wrappers/bin/sudo",
        "pass-arguments-to-command": [
          { "source": "string", "name": "${dumpScript}" },
          { "source": "header", "name": "X-Zerobyte-Hook-Secret" }
        ],
        "include-command-output-in-response": true
      }
    '';

    zerobyte-cleanup = ''
      {
        "id": "zerobyte-cleanup",
        "execute-command": "/run/wrappers/bin/sudo",
        "pass-arguments-to-command": [
          { "source": "string", "name": "${cleanupScript}" }
        ],
        "include-command-output-in-response": true,
        "trigger-rule": {
          "match": {
            "type": "value",
            "value": "{{ getenv "ZEROBYTE_HOOK_SECRET" }}",
            "parameter": { "source": "header", "name": "X-Zerobyte-Hook-Secret" }
          }
        }
      }
    '';
  };

  security.sudo.extraRules = [
    {
      users = [ "webhook" ];
      commands = [
        {
          command = "${dumpScript}";
          options = [ "NOPASSWD" ];
        }
        {
          command = "${cleanupScript}";
          options = [ "NOPASSWD" ];
        }
      ];
    }
  ];

  systemd.tmpfiles.rules = svc.tmpfilesRules ++ [
    "d /var/backup/staging 0700 root root -"
  ];
}
