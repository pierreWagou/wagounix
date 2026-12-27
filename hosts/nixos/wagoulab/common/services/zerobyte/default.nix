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
      # One volume per service (standard Zerobyte layout). Each DB dump is
      # copied into its service dir (.zerobyte-dump/) by the pre-backup hook,
      # so each job's snapshot pairs dump + files consistently. db-dumps is
      # the central dir for stateless dumps (firecrawl, dokploy). pelican and
      # stalwart-v1 stay for their nightly stopped jobs.
      volumes =
        map (v: volume v.id v.path) [
          {
            id = "db-dumps";
            path = "/var/lib/zerobyte-db-dumps";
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
            id = "penpot";
            path = "/var/lib/penpot";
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
            id = "authentik";
            path = "/var/lib/authentik";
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
            id = "mosquitto";
            path = "/var/lib/mosquitto";
          }
          {
            id = "creneau";
            path = "/var/lib/creneau";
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
            id = "wagou-prime";
            path = "/var/lib";
          }
        ];
    }
  );

  # Pre-backup hook: dump every database into the central dumps dir and copy
  # each dump into its service's .zerobyte-dump/ dir (so that service's job
  # snapshot pairs dump + files). Any failure exits non-zero, the webhook
  # answers error, and Zerobyte aborts the job before Restic runs.
  dumpScript = pkgs.writeShellScript "zerobyte-dump" ''
    set -euo pipefail
    export PATH="/run/current-system/sw/bin:$PATH"
    # adnanh/webhook answers 200 on trigger mismatch (no-op), so re-verify the
    # header secret here: a mismatch must fail the hook (500) and abort the job,
    # never silently skip the dumps.
    expected="$(grep '^ZEROBYTE_HOOK_SECRET=' /run/secrets/rendered/webhook.env | cut -d= -f2-)"
    [ -n "''${1:-}" ] && [ "$1" = "$expected" ] || { echo "hook secret mismatch" >&2; exit 1; }
    CENTRAL=/var/lib/zerobyte-db-dumps
    rm -rf "$CENTRAL"
    mkdir -p "$CENTRAL"
    chmod 700 "$CENTRAL"

    place() {
      file="$1"
      svc="$2"
      [ -n "$svc" ] || return 0
      mkdir -p "$svc/.zerobyte-dump"
      chmod 700 "$svc/.zerobyte-dump"
      cp "$CENTRAL/$file" "$svc/.zerobyte-dump/$file"
    }

    dump_pg() {
      name="$1"
      ctr="$2"
      svc="$3"
      echo "pg_dump $name ($ctr)"
      podman exec "$ctr" sh -c 'pg_dump -U "$POSTGRES_USER" -d "$POSTGRES_DB" -Fc' \
        > "$CENTRAL/$name.dump.partial"
      mv "$CENTRAL/$name.dump.partial" "$CENTRAL/$name.dump"
      place "$name.dump" "$svc"
    }

    dump_pg authentik authentik-postgres /var/lib/authentik
    dump_pg immich immich-postgres /var/lib/immich
    dump_pg firecrawl firecrawl-postgres ""
    dump_pg omnigent omnigent-postgres /var/lib/omnigent
    dump_pg penpot penpot-postgres /var/lib/penpot
    dump_pg zulip zulip-postgres /var/lib/zulip

    echo "pg_dump dokploy (docker)"
    cid="$(docker ps -q -f name=dokploy-postgres | head -n1)"
    [ -n "$cid" ] || { echo "dokploy-postgres container not found" >&2; exit 1; }
    docker exec "$cid" sh -c 'pg_dump -U "$POSTGRES_USER" -d "$POSTGRES_DB" -Fc' \
      > "$CENTRAL/dokploy.dump.partial"
    mv "$CENTRAL/dokploy.dump.partial" "$CENTRAL/dokploy.dump"

    echo "mariadb-dump seafile"
    podman exec seafile-db sh -c 'mariadb-dump -uroot -p"$MYSQL_ROOT_PASSWORD" --single-transaction --all-databases --routines --events' \
      > "$CENTRAL/seafile.sql.partial"
    mv "$CENTRAL/seafile.sql.partial" "$CENTRAL/seafile.sql"
    place seafile.sql /var/lib/seafile
    place seafile.sql /var/lib/seadoc

    dump_sqlite() {
      name="$1"
      src="$2"
      svc="$3"
      [ -f "$src" ] || { echo "missing sqlite source $src" >&2; exit 1; }
      echo "sqlite $name ($src)"
      ${pkgs.sqlite}/bin/sqlite3 "$src" ".backup $CENTRAL/$name.sqlite.partial"
      mv "$CENTRAL/$name.sqlite.partial" "$CENTRAL/$name.sqlite"
      place "$name.sqlite" "$svc"
    }

    dump_sqlite vaultwarden /var/lib/vaultwarden/db.sqlite3 /var/lib/vaultwarden
    dump_sqlite kitchenowl /var/lib/kitchenowl/database.db /var/lib/kitchenowl
    dump_sqlite home-assistant /var/lib/home-assistant/home-assistant_v2.db /var/lib/home-assistant
    dump_sqlite ha-zigbee /var/lib/home-assistant/zigbee.db /var/lib/home-assistant
    dump_sqlite creneau /var/lib/creneau/creneau.db /var/lib/creneau

    sync
    du -sh "$CENTRAL"
  '';

  # Post-backup hook: plaintext dumps must not outlive the run.
  cleanupScript = pkgs.writeShellScript "zerobyte-cleanup" ''
    rm -rf /var/lib/zerobyte-db-dumps/* /var/backup/staging/dumps
    find /var/lib -maxdepth 2 -name .zerobyte-dump -type d -exec rm -rf {} + 2>/dev/null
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
    # nested mount. Per-service volumes are provisioned subdirs of it.
    volumes = [
      "/var/lib:/var/lib:ro"
      "/var/lib/zerobyte:/var/lib/zerobyte"
      "${provisioning}:/config/provisioning.json:ro"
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
    "d /var/lib/zerobyte-db-dumps 0700 root root -"
  ];
}
