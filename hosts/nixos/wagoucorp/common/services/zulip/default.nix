{ config, host, ... }:

let
  inherit (config.virtualisation.quadlet) networks;
  ws = import ../lib/web-service.nix { inherit config host; };
  zulipVersion = "13.5-0";

  svc = ws.mkWebService {
    name = "zulip";
    subdomain = "channel";
    image = "ghcr.io/zulip/zulip-server:${zulipVersion}";
    port = 80;
    env = {
      TZ = "Europe/Paris";
      SETTING_EXTERNAL_HOST = "channel.${host.domain}";
      SETTING_ZULIP_ADMINISTRATOR = host.adminEmail;
      SETTING_REMOTE_POSTGRES_HOST = "zulip-postgres";
      SETTING_MEMCACHED_LOCATION = "zulip-memcached:11211";
      SETTING_RABBITMQ_HOST = "zulip-rabbitmq";
      SETTING_REDIS_HOST = "zulip-redis";
      # Outbound mail (invites, notifications) via self-hosted Stalwart.
      SETTING_EMAIL_HOST = "mail.${host.domain}";
      SETTING_EMAIL_PORT = "465";
      SETTING_EMAIL_HOST_USER = "channel@${host.domain}";
      SETTING_EMAIL_USE_SSL = "True";
      SETTING_NOREPLY_EMAIL_ADDRESS = "channel@${host.domain}";
      SETTING_ADD_TOKENS_TO_NOREPLY_ADDRESS = "False";
      # TEMPORARY: allow creating the first organization, then remove + rebuild.
      SETTING_OPEN_REALM_CREATION = "True";
      ZULIP_AUTH_BACKENDS = "EmailAuthBackend,GenericOpenIdConnectBackend";
      # NOTE: ZULIP_CUSTOM_SETTINGS (carries the OIDC client secret) ships via
      # the zulip-oidc.env template below — sops placeholders are only
      # substituted in rendered template files, never in unit Environment.
      # The box has direct egress (no proxy); neutralize any inherited
      # proxy vars so outbound HTTPS (e.g. OIDC discovery) goes direct,
      # and keep internal traffic off proxies regardless.
      HTTP_PROXY = "";
      HTTPS_PROXY = "";
      ALL_PROXY = "";
      http_proxy = "";
      https_proxy = "";
      all_proxy = "";
      NO_PROXY = "localhost,127.0.0.1,10.0.0.0/8,192.168.0.0/16,.wagou.fr";
      no_proxy = "localhost,127.0.0.1,10.0.0.0/8,192.168.0.0/16,.wagou.fr";
      # Static proxy-network address of Traefik (last hop before Zulip).
      LOADBALANCER_IPS = host.traefikProxyIP;
      # Downsize from upstream defaults (16 uwsgi workers on 31G host).
      CONFIG_application_server__uwsgi_processes = "4";
      CONFIG_application_server__queue_workers_multiprocess = "False";
      CONFIG_application_server__nginx_worker_processes = "1";
    };
    environmentFiles = [
      config.sops.templates."zulip.env".path
      config.sops.templates."zulip-oidc.env".path
    ];
    volumes = [ "/var/lib/zulip:/data" ];
    extraNetworks = [ networks.zulip-internal.ref ];
    dataDirs = [ "/var/lib/zulip" ];
  };

  pg = ws.mkPostgres {
    name = "zulip-postgres";
    image = "docker.io/zulip/zulip-postgresql:14";
    db = "zulip";
    user = "zulip";
    passwordEnvFile = config.sops.templates."zulip-postgres.env".path;
    networks = [ networks.zulip-internal.ref ];
    dataDir = "/var/lib/zulip-postgres";
  };
in
{
  sops = {
    secrets = {
      zulip-postgres-password = {
        sopsFile = ./secrets.yaml;
        mode = "0400";
      };

      zulip-memcached-password = {
        sopsFile = ./secrets.yaml;
        mode = "0400";
      };

      zulip-rabbitmq-password = {
        sopsFile = ./secrets.yaml;
        mode = "0400";
      };

      zulip-redis-password = {
        sopsFile = ./secrets.yaml;
        mode = "0400";
      };

      zulip-secret-key = {
        sopsFile = ./secrets.yaml;
        mode = "0400";
      };

      zulip-smtp-password = {
        sopsFile = ./secrets.yaml;
        mode = "0400";
      };

      zulip-oidc-client-secret = {
        sopsFile = ./secrets.yaml;
        mode = "0400";
      };
    };

    templates = {
      "zulip.env" = {
        content = ''
          SECRETS_postgres_password=${config.sops.placeholder.zulip-postgres-password}
          SECRETS_memcached_password=${config.sops.placeholder.zulip-memcached-password}
          SECRETS_rabbitmq_password=${config.sops.placeholder.zulip-rabbitmq-password}
          SECRETS_redis_password=${config.sops.placeholder.zulip-redis-password}
          SECRETS_secret_key=${config.sops.placeholder.zulip-secret-key}
          SECRETS_email_password=${config.sops.placeholder.zulip-smtp-password}
        '';
      };

      "zulip-postgres.env" = {
        content = "POSTGRES_PASSWORD=${config.sops.placeholder.zulip-postgres-password}\n";
      };

      "zulip-memcached.env" = {
        content = "MEMCACHED_PASSWORD=${config.sops.placeholder.zulip-memcached-password}\n";
      };

      "zulip-rabbitmq.env" = {
        content = "RABBITMQ_DEFAULT_PASS=${config.sops.placeholder.zulip-rabbitmq-password}\n";
      };

      "zulip-redis.env" = {
        content = "REDIS_PASSWORD=${config.sops.placeholder.zulip-redis-password}\n";
      };

      # Single-line Python: systemd EnvironmentFile values cannot span lines.
      "zulip-oidc.env" = {
        content = ''ZULIP_CUSTOM_SETTINGS=SOCIAL_AUTH_OIDC_ENABLED_IDPS = {"authentik": {"oidc_url": "https://auth.${host.domain}/application/o/zulip/", "display_name": "SSO", "client_id": "zulip", "secret": "${config.sops.placeholder.zulip-oidc-client-secret}", "auto_signup": True}}'';
      };
    };
  };

  virtualisation.quadlet = {
    networks.zulip-internal = { };

    containers = {
      zulip.containerConfig = svc.containerConfig;

      zulip-postgres.containerConfig = pg.containerConfig;

      zulip-memcached.containerConfig = {
        image = "docker.io/library/memcached:1.6.47-alpine";
        noNewPrivileges = true;
        networks = [ networks.zulip-internal.ref ];
        environmentFiles = [ config.sops.templates."zulip-memcached.env".path ];
        environments = {
          SASL_CONF_PATH = "/home/memcache/memcached.conf";
          MEMCACHED_SASL_PWDB = "/home/memcache/memcached-sasl-db";
        };
        exec = [
          "sh"
          "-euc"
          ''
            echo 'mech_list: plain' > "$SASL_CONF_PATH"
            echo "zulip@$HOSTNAME:$MEMCACHED_PASSWORD" > "$MEMCACHED_SASL_PWDB"
            echo "zulip@localhost:$MEMCACHED_PASSWORD" >> "$MEMCACHED_SASL_PWDB"
            exec memcached -S
          ''
        ];
      };

      zulip-rabbitmq.containerConfig = {
        image = "docker.io/library/rabbitmq:4.4";
        noNewPrivileges = true;
        networks = [ networks.zulip-internal.ref ];
        volumes = [ "/var/lib/zulip-rabbitmq:/var/lib/rabbitmq" ];
        environmentFiles = [ config.sops.templates."zulip-rabbitmq.env".path ];
        environments.RABBITMQ_DEFAULT_USER = "zulip";
      };

      zulip-redis.containerConfig = {
        image = "docker.io/library/redis:8.12.2-alpine";
        noNewPrivileges = true;
        networks = [ networks.zulip-internal.ref ];
        volumes = [ "/var/lib/zulip-redis:/data" ];
        environmentFiles = [ config.sops.templates."zulip-redis.env".path ];
        exec = [
          "sh"
          "-euc"
          ''chown redis:redis /data && exec /usr/local/bin/docker-entrypoint.sh redis-server --requirepass "$REDIS_PASSWORD"''
        ];
      };
    };
  };

  systemd.tmpfiles.rules =
    svc.tmpfilesRules
    ++ pg.tmpfilesRules
    ++ [
      "d /var/lib/zulip-rabbitmq 0755 root root -"
      "d /var/lib/zulip-redis 0755 999 1000 -"
    ];
}
