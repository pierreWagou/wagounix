{ config, host, ... }:

let
  ws = import ../lib/web-service.nix { inherit config host; };
  svc = ws.mkWebService {
    name = "vaultwarden";
    subdomain = "vault";
    image = "docker.io/vaultwarden/server:1.37.5";
    port = 80;
    env = {
      DOMAIN = "https://vault.${host.domain}";
      SIGNUPS_ALLOWED = "false";
      IP_HEADER = "X-Real-IP";
      # Outbound mail (invites) via self-hosted Stalwart, relayed by Stalwart.
      SMTP_HOST = "mail.${host.domain}";
      SMTP_PORT = "465";
      SMTP_SECURITY = "force_tls";
      SMTP_FROM = "vaultwarden@${host.domain}";
      HELO_NAME = "mail.${host.domain}";
    };
    volumes = [
      "/var/lib/vaultwarden:/data"
    ];
    environmentFiles = [ config.sops.templates."vaultwarden.env".path ];
    dataDirs = [ "/var/lib/vaultwarden" ];
  };
in
{
  sops = {
    secrets = {
      vaultwarden-admin-token = {
        sopsFile = ./secrets.yaml;
        mode = "0400";
      };

      vaultwarden-smtp-password = {
        sopsFile = ./secrets.yaml;
        mode = "0400";
      };
    };

    templates = {
      "vaultwarden.env" = {
        content = ''
          ADMIN_TOKEN=${config.sops.placeholder.vaultwarden-admin-token}
          SMTP_USERNAME=vaultwarden@${host.domain}
          SMTP_PASSWORD=${config.sops.placeholder.vaultwarden-smtp-password}
        '';
      };
    };
  };

  virtualisation.quadlet.containers.vaultwarden.containerConfig = svc.containerConfig;

  systemd.tmpfiles.rules = svc.tmpfilesRules ++ [
    "d /var/backup/vaultwarden 0755 root root -"
  ];
}
