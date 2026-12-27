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
      # One volume per service (standard Zerobyte layout). Each service's
      # pre-backup hook dumps only its own DB into its .zerobyte-dump/ dir, so
      # each job's snapshot pairs dump + files consistently and jobs can run
      # in parallel. db-dumps is the central dumps dir (hourly-db-dumps job).
      # pelican and stalwart-v1 stay for their nightly stopped jobs.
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

  # Pre-backup hook: dump ONE service's database into that service's own
  # .zerobyte-dump/ dir (paired with its files in the same snapshot), or with
  # the "all" arg every database into the central dumps dir (hourly-db-dumps
  # job). Per-service staging is what makes parallel jobs safe: no shared
  # mutable paths between jobs. Any failure exits non-zero, the webhook
  # answers error, and Zerobyte aborts the job before Restic runs.
  dumpScript = pkgs.writeShellScript "zerobyte-dump" ''
    set -euo pipefail
    export PATH="/run/current-system/sw/bin:$PATH"
    # adnanh/webhook answers 200 on trigger mismatch (no-op), so re-verify the
    # header secret here: a mismatch must fail the hook (500) and abort the job,
    # never silently skip the dumps.
    expected="$(grep '^ZEROBYTE_HOOK_SECRET=' /run/secrets/rendered/webhook.env | cut -d= -f2-)"
    [ -n "''${1:-}" ] && [ "$1" = "$expected" ] || { echo "hook secret mismatch" >&2; exit 1; }
    svc="''${2:-}"
    CENTRAL=/var/lib/zerobyte-db-dumps

    prepare() {
      mkdir -p "$(dirname "$1")"
      chmod 700 "$(dirname "$1")"
    }

    dump_pg() {
      ctr="$1"
      out="$2"
      prepare "$out"
      echo "pg_dump $ctr -> $out"
      podman exec "$ctr" sh -c 'pg_dump -U "$POSTGRES_USER" -d "$POSTGRES_DB" -Fc' \
        > "$out.partial"
      mv "$out.partial" "$out"
    }

    dump_dokploy() {
      out="$1"
      prepare "$out"
      cid="$(docker ps -q -f name=dokploy-postgres | head -n1)"
      [ -n "$cid" ] || { echo "dokploy-postgres container not found" >&2; exit 1; }
      echo "pg_dump dokploy (docker) -> $out"
      docker exec "$cid" sh -c 'pg_dump -U "$POSTGRES_USER" -d "$POSTGRES_DB" -Fc' \
        > "$out.partial"
      mv "$out.partial" "$out"
    }

    dump_mariadb() {
      out="$1"
      prepare "$out"
      echo "mariadb-dump seafile -> $out"
      podman exec seafile-db sh -c 'mariadb-dump -uroot -p"$MYSQL_ROOT_PASSWORD" --single-transaction --all-databases --routines --events' \
        > "$out.partial"
      mv "$out.partial" "$out"
    }

    dump_sqlite() {
      src="$1"
      out="$2"
      [ -f "$src" ] || { echo "missing sqlite source $src" >&2; exit 1; }
      prepare "$out"
      echo "sqlite $src -> $out"
      ${pkgs.sqlite}/bin/sqlite3 "$src" ".backup $out.partial"
      mv "$out.partial" "$out"
    }

    case "$svc" in
      authentik) dump_pg authentik-postgres /var/lib/authentik/.zerobyte-dump/authentik.dump ;;
      immich) dump_pg immich-postgres /var/lib/immich/.zerobyte-dump/immich.dump ;;
      omnigent) dump_pg omnigent-postgres /var/lib/omnigent/.zerobyte-dump/omnigent.dump ;;
      penpot) dump_pg penpot-postgres /var/lib/penpot/.zerobyte-dump/penpot.dump ;;
      zulip) dump_pg zulip-postgres /var/lib/zulip/.zerobyte-dump/zulip.dump ;;
      seafile) dump_mariadb /var/lib/seafile/.zerobyte-dump/seafile.sql ;;
      seadoc) dump_mariadb /var/lib/seadoc/.zerobyte-dump/seafile.sql ;;
      vaultwarden) dump_sqlite /var/lib/vaultwarden/db.sqlite3 /var/lib/vaultwarden/.zerobyte-dump/vaultwarden.sqlite ;;
      kitchenowl) dump_sqlite /var/lib/kitchenowl/database.db /var/lib/kitchenowl/.zerobyte-dump/kitchenowl.sqlite ;;
      home-assistant)
        dump_sqlite /var/lib/home-assistant/home-assistant_v2.db /var/lib/home-assistant/.zerobyte-dump/home-assistant.sqlite
        dump_sqlite /var/lib/home-assistant/zigbee.db /var/lib/home-assistant/.zerobyte-dump/ha-zigbee.sqlite
        ;;
      creneau) dump_sqlite /var/lib/creneau/creneau.db /var/lib/creneau/.zerobyte-dump/creneau.sqlite ;;
      all)
        rm -rf "$CENTRAL"
        mkdir -p "$CENTRAL"
        chmod 700 "$CENTRAL"
        dump_pg authentik-postgres "$CENTRAL/authentik.dump"
        dump_pg immich-postgres "$CENTRAL/immich.dump"
        dump_pg firecrawl-postgres "$CENTRAL/firecrawl.dump"
        dump_pg omnigent-postgres "$CENTRAL/omnigent.dump"
        dump_pg penpot-postgres "$CENTRAL/penpot.dump"
        dump_pg zulip-postgres "$CENTRAL/zulip.dump"
        dump_dokploy "$CENTRAL/dokploy.dump"
        dump_mariadb "$CENTRAL/seafile.sql"
        dump_sqlite /var/lib/vaultwarden/db.sqlite3 "$CENTRAL/vaultwarden.sqlite"
        dump_sqlite /var/lib/kitchenowl/database.db "$CENTRAL/kitchenowl.sqlite"
        dump_sqlite /var/lib/home-assistant/home-assistant_v2.db "$CENTRAL/home-assistant.sqlite"
        dump_sqlite /var/lib/home-assistant/zigbee.db "$CENTRAL/ha-zigbee.sqlite"
        dump_sqlite /var/lib/creneau/creneau.db "$CENTRAL/creneau.sqlite"
        du -sh "$CENTRAL"
        ;;
      *) echo "unknown zerobyte dump service: $svc" >&2; exit 1 ;;
    esac

    sync
  '';

  # Post-backup hook: plaintext dumps must not outlive the run. Scoped to the
  # one service (or the central dir for "all") so parallel jobs never delete
  # each other's staging.
  cleanupScript = pkgs.writeShellScript "zerobyte-cleanup" ''
    set -euo pipefail
    case "''${1:-}" in
      authentik|immich|seafile|seadoc|penpot|zulip|home-assistant|vaultwarden|kitchenowl|omnigent|creneau)
        rm -rf "/var/lib/$1/.zerobyte-dump"
        ;;
      all)
        rm -rf /var/lib/zerobyte-db-dumps/* /var/backup/staging/dumps
        ;;
      *) echo "unknown zerobyte cleanup service: ''${1:-}" >&2; exit 1 ;;
    esac
    exit 0
  '';

  # Services with a database dump paired into their snapshot. The remaining
  # daily jobs (adguardhome, jellyfin, onlyoffice, mosquitto) have no dump.
  dumpServices = [
    "authentik"
    "immich"
    "omnigent"
    "penpot"
    "zulip"
    "seafile"
    "seadoc"
    "vaultwarden"
    "kitchenowl"
    "home-assistant"
    "creneau"
  ];

  dumpHook =
    svc:
    builtins.toJSON {
      id = "zerobyte-dump-${svc}";
      execute-command = "/run/wrappers/bin/sudo";
      pass-arguments-to-command = [
        {
          source = "string";
          name = "${dumpScript}";
        }
        {
          source = "header";
          name = "X-Zerobyte-Hook-Secret";
        }
        {
          source = "string";
          name = svc;
        }
      ];
      include-command-output-in-response = true;
    };

  cleanupHook =
    svc:
    builtins.toJSON {
      id = "zerobyte-cleanup-${svc}";
      execute-command = "/run/wrappers/bin/sudo";
      pass-arguments-to-command = [
        {
          source = "string";
          name = "${cleanupScript}";
        }
        {
          source = "string";
          name = svc;
        }
      ];
      include-command-output-in-response = true;
      trigger-rule.match = {
        type = "value";
        value = "{{ getenv \"ZEROBYTE_HOOK_SECRET\" }}";
        parameter = {
          source = "header";
          name = "X-Zerobyte-Hook-Secret";
        };
      };
    };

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

  # Per-service dump/cleanup hooks on the shared webhook service, fired by
  # Zerobyte backup jobs (secret header checked by the trigger rule), plus
  # the "all" pair for the central hourly-db-dumps job. Per-service staging
  # lets all daily jobs start at the same time without racing.
  services.webhook.hooksTemplated =
    builtins.listToAttrs (
      map (svc: {
        name = "zerobyte-dump-${svc}";
        value = dumpHook svc;
      }) dumpServices
    )
    // builtins.listToAttrs (
      map (svc: {
        name = "zerobyte-cleanup-${svc}";
        value = cleanupHook svc;
      }) dumpServices
    )
    // {
      zerobyte-dump-all = dumpHook "all";
      zerobyte-cleanup-all = cleanupHook "all";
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
