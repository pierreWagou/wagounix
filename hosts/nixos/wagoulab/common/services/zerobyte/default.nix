{ config, host, ... }:

let
  ws = import ../lib/web-service.nix { inherit config host; };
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
      # Pre-backup dump webhooks (Phase E) can exceed the 60s default.
      WEBHOOK_TIMEOUT = "600";
    };
    # /var/lib is the backup-source tree (identical host/container paths so
    # snapshot paths match the host); own state stays writable via the
    # nested mount, plus the DB-dump staging dir.
    volumes = [
      "/var/lib:/var/lib:ro"
      "/var/lib/zerobyte:/var/lib/zerobyte"
      "/var/backup/staging:/var/backup/staging"
    ];
    environmentFiles = [ config.sops.templates."zerobyte.env".path ];
    dataDirs = [ "/var/lib/zerobyte" ];
  };
in
{
  sops = {
    secrets.zerobyte-app-secret = {
      sopsFile = ./secrets.yaml;
      mode = "0400";
    };

    templates."zerobyte.env" = {
      content = ''
        APP_SECRET=${config.sops.placeholder.zerobyte-app-secret}
      '';
    };
  };

  virtualisation.quadlet.containers.zerobyte.containerConfig = svc.containerConfig;

  systemd.tmpfiles.rules = svc.tmpfilesRules ++ [
    "d /var/backup/staging 0700 root root -"
  ];
}
