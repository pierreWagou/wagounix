{ config, host, ... }:

let
  inherit (config.virtualisation.quadlet) networks;
  ws = import ../lib/web-service.nix { inherit config host; };
  flags = "disable-registration enable-prepl-server disable-secure-session-cookies enable-mcp enable-admin-console enable-login-with-oidc enable-oidc-registration enable-access-tokens";
  publicUri = "https://pantone.${host.domain}";
  penpotEnv = config.sops.templates."penpot.env".path;
  pgUnit = {
    unitConfig = {
      After = [ "network-online.target" ];
    };
    serviceConfig = {
      Restart = "always";
      TimeoutStartSec = 300;
    };
  };
  pg = ws.mkPostgres {
    name = "penpot-postgres";
    image = "docker.io/library/postgres:15";
    db = "penpot";
    user = "penpot";
    passwordEnvFile = penpotEnv;
    dataDir = "/var/lib/penpot/postgres";
    networks = [ networks.penpot-internal.ref ];
    initdbArgs = "--data-checksums";
    inherit (pgUnit) unitConfig serviceConfig;
  };
  cache = ws.mkValkey {
    name = "penpot-valkey";
    image = "docker.io/valkey/valkey:8.1";
    dataDir = null;
    persist = false;
    networks = [ networks.penpot-internal.ref ];
    inherit (pgUnit) unitConfig serviceConfig;
  };
  frontend = ws.mkWebService {
    name = "penpot";
    subdomain = "pantone";
    image = "docker.io/penpotapp/frontend:2.18";
    port = 8080;
    env = {
      PENPOT_FLAGS = flags;
      PENPOT_HTTP_SERVER_MAX_BODY_SIZE = "367001600";
      PENPOT_PUBLIC_URI = publicUri;
      PENPOT_ADMIN_CONSOLE_URI = "http://penpot-admin-console:3000";
    };
    volumes = [ "/var/lib/penpot/assets:/opt/data/assets" ];
    extraNetworks = [ networks.penpot-internal.ref ];
    unitConfig = {
      After = [ "network-online.target" ];
    };
    serviceConfig = {
      Restart = "always";
      TimeoutStartSec = 300;
    };
  };
in
{
  sops = {
    secrets = {
      penpot-secret-key = {
        sopsFile = ./secrets.yaml;
        mode = "0400";
      };

      penpot-postgres-password = {
        sopsFile = ./secrets.yaml;
        mode = "0400";
      };

      penpot-oidc-client-secret = {
        sopsFile = ./secrets.yaml;
        mode = "0400";
      };

      penpot-smtp-password = {
        sopsFile = ./secrets.yaml;
        mode = "0400";
      };
    };

    templates = {
      "penpot.env" = {
        content = ''
          PENPOT_SECRET_KEY=${config.sops.placeholder.penpot-secret-key}
          PENPOT_DATABASE_PASSWORD=${config.sops.placeholder.penpot-postgres-password}
          POSTGRES_PASSWORD=${config.sops.placeholder.penpot-postgres-password}
          PENPOT_OIDC_CLIENT_SECRET=${config.sops.placeholder.penpot-oidc-client-secret}
          PENPOT_SMTP_PASSWORD=${config.sops.placeholder.penpot-smtp-password}
        '';
      };
    };
  };

  virtualisation.quadlet.networks.penpot-internal = { };

  virtualisation.quadlet.containers = {
    penpot-frontend = {
      inherit (frontend) containerConfig unitConfig serviceConfig;
    };

    penpot-backend = {
      containerConfig = {
        image = "docker.io/penpotapp/backend:2.20";
        noNewPrivileges = true;
        networks = [ networks.penpot-internal.ref ];
        volumes = [ "/var/lib/penpot/assets:/opt/data/assets" ];
        environments = {
          PENPOT_FLAGS = flags;
          PENPOT_HTTP_SERVER_MAX_BODY_SIZE = "367001600";
          PENPOT_PUBLIC_URI = publicUri;
          PENPOT_ADMIN_CONSOLE_URI = "http://penpot-admin-console:3000";
          PENPOT_DATABASE_URI = "postgresql://penpot-postgres/penpot";
          PENPOT_DATABASE_USERNAME = "penpot";
          PENPOT_REDIS_URI = "redis://penpot-valkey/0";
          PENPOT_OBJECTS_STORAGE_BACKEND = "fs";
          PENPOT_OBJECTS_STORAGE_FS_DIRECTORY = "/opt/data/assets";
          PENPOT_TELEMETRY_ENABLED = "false";
          PENPOT_OIDC_CLIENT_ID = "qM3JaYCvEWcwl2Iub0YPZFlpCWcaml0FXRR8mcyL";
          PENPOT_OIDC_BASE_URI = "https://auth.${host.domain}";
          PENPOT_OIDC_SCOPES = "openid profile email";
          PENPOT_OIDC_NAME = "Authentik";
          PENPOT_SSRF_ALLOWED_HOSTS = "auth.${host.domain}";
          PENPOT_OIDC_AUTH_URI = "https://auth.${host.domain}/application/o/authorize/";
          PENPOT_OIDC_TOKEN_URI = "https://auth.${host.domain}/application/o/token/";
          PENPOT_OIDC_USER_URI = "https://auth.${host.domain}/application/o/userinfo/";
          PENPOT_OIDC_JWKS_URI = "https://auth.${host.domain}/application/o/penpot/jwks/";
          # Outbound mail (invites) via self-hosted Stalwart (465 = implicit TLS).
          PENPOT_SMTP_HOST = "mail.${host.domain}";
          PENPOT_SMTP_PORT = "465";
          PENPOT_SMTP_SSL = "true";
          PENPOT_SMTP_USERNAME = "pantone@${host.domain}";
          PENPOT_SMTP_DEFAULT_FROM = "pantone@${host.domain}";
          PENPOT_SMTP_DEFAULT_REPLY_TO = "pantone@${host.domain}";
        };
        environmentFiles = [ penpotEnv ];
      };
      unitConfig = {
        After = [
          "network-online.target"
          "penpot-postgres.service"
          "penpot-valkey.service"
        ];
        Requires = [
          "penpot-postgres.service"
          "penpot-valkey.service"
        ];
      };
      serviceConfig = {
        Restart = "always";
        TimeoutStartSec = 300;
      };
    };

    penpot-exporter = {
      containerConfig = {
        image = "docker.io/penpotapp/exporter:2.18";
        noNewPrivileges = true;
        networks = [ networks.penpot-internal.ref ];
        environments = {
          PENPOT_FLAGS = flags;
          PENPOT_PUBLIC_URI = publicUri;
          PENPOT_INTERNAL_URI = "http://penpot-frontend:8080";
          PENPOT_REDIS_URI = "redis://penpot-valkey/0";
        };
        environmentFiles = [ penpotEnv ];
      };
      unitConfig = {
        After = [
          "network-online.target"
          "penpot-postgres.service"
          "penpot-valkey.service"
        ];
        Requires = [
          "penpot-postgres.service"
          "penpot-valkey.service"
        ];
      };
      serviceConfig = {
        Restart = "always";
        TimeoutStartSec = 300;
      };
    };

    penpot-admin-console = {
      containerConfig = {
        image = "docker.io/penpotapp/admin-console:2.18";
        noNewPrivileges = true;
        networks = [ networks.penpot-internal.ref ];
        environments = {
          PENPOT_PUBLIC_URI = publicUri;
          PENPOT_DATABASE_URI = "postgresql://penpot-postgres/penpot";
          PENPOT_DATABASE_USERNAME = "penpot";
          PENPOT_INTERNAL_URI = "http://penpot-frontend:8080";
        };
        environmentFiles = [ penpotEnv ];
      };
      unitConfig = {
        After = [
          "network-online.target"
          "penpot-postgres.service"
        ];
        Requires = [ "penpot-postgres.service" ];
      };
      serviceConfig = {
        Restart = "always";
        TimeoutStartSec = 300;
      };
    };

    penpot-mcp = {
      containerConfig = {
        image = "docker.io/penpotapp/mcp:2.18";
        noNewPrivileges = true;
        networks = [ networks.penpot-internal.ref ];
      };
      unitConfig = {
        After = [ "network-online.target" ];
      };
      serviceConfig = {
        Restart = "always";
        TimeoutStartSec = 300;
      };
    };

    penpot-postgres = {
      inherit (pg) containerConfig unitConfig serviceConfig;
    };

    penpot-valkey = {
      inherit (cache) containerConfig unitConfig serviceConfig;
    };
  };

  systemd.tmpfiles.rules = [
    # Backend runs as penpot:penpot (UID/GID 1001) and must write uploads/thumbnails here.
    "d /var/lib/penpot 0755 1001 1001 -"
    "d /var/lib/penpot/assets 0755 1001 1001 -"
  ]
  ++ pg.tmpfilesRules
  ++ cache.tmpfilesRules;
}
