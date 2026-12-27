{ config, host, ... }:

# Pelican game server panel (https://pelican.dev) + Wings daemon.
#
# Architecture on wagoucorp:
# - Panel: Podman quadlet container behind Traefik (play.wagou.fr via tunnel).
#   SQLite quick-profile equivalent (no extra DB); APP_KEY auto-generates into
#   /var/lib/pelican/panel/.env on first boot — back it up with the volume.
# - Wings: Podman quadlet container (ghcr.io/pelican/wings) in the proxy
#   network. API served through Traefik as node.wagou.fr ("HTTPS with reverse
#   proxy" mode, ssl disabled in wings). Talks to the host Docker daemon
#   (Dokploy's) via /var/run/docker.sock; game servers spawn as Docker
#   siblings. SFTP published on host :2022.
# - Game traffic never touches Traefik/tunnel: allocations publish on the host
#   via Docker; clients use dnsOnly hostnames (satisfactory.wagou.fr, mc…)
#   with router port-forwards.
#
# Bootstrap (two phases, wings token comes from the panel UI):
# 1. Deploy this module with placeholder secrets, then visit
#    https://play.wagou.fr/installer and create the admin account.
#    (Requires Cloudflare CNAMEs for play/node → tunnel, like other services.)
# 2. In the panel admin area: install the "Generic OIDC Providers" Hub plugin
#    for Authentik SSO (provider slug pelican in Authentik), create a Node:
#    FQDN node.wagou.fr, "HTTPS with (reverse) proxy", connection port 443,
#    listening port 8080, SFTP 2022, daemon dir /var/lib/pelican/volumes.
#    Open the node's Configuration File tab, copy uuid/token_id/token into
#    secrets.yaml below (sops edit on a machine with the admin age key),
#    rebuild, then on the server:
#      sudo touch /var/lib/pelican/wings-configured
#      sudo systemctl start pelican-wings
#    The wings unit is gated on that marker file so it doesn't crash-loop on
#    the dummy token before step 2.
# 3. Allocations tab: add IPs/ports (allocation IP = server LAN IP when behind
#    the router NAT), import eggs (Satisfactory, Paper…), create servers.
#    Router forwards needed per game (see firewall rules below).

let
  ws = import ../lib/web-service.nix { inherit config host; };

  panel = ws.mkWebService {
    name = "pelican";
    subdomain = "play";
    image = "ghcr.io/pelican/panel:v1.0.0";
    port = 80;
    addCapabilities = [ "NET_BIND_SERVICE" ];
    environmentFiles = [ config.sops.templates."pelican-panel.env".path ];
    env = {
      APP_URL = "https://play.${host.domain}";
      BEHIND_PROXY = "true";
      AUTH_DISABLE_PASSWORD_LOGIN = "true";
      # Traefik proxy network; panel must trust X-Forwarded-* from it.
      TRUSTED_PROXIES = "10.89.0.0/16";
      XDG_DATA_HOME = "/pelican-data";
      TZ = host.timezone;
    };
    volumes = [
      "/var/lib/pelican/panel:/pelican-data"
      "/var/lib/pelican/panel-logs:/var/www/html/storage/logs"
      "/var/lib/pelican/panel-plugins:/var/www/html/plugins"
    ];
    dataDirs = [
      "/var/lib/pelican/panel"
      "/var/lib/pelican/panel-logs"
      "/var/lib/pelican/panel-plugins"
    ];
    # The image runs as www-data (UID/GID 82); tmpfiles corrects ownership
    # on existing directories as well as creating them on first boot.
    dataDirsMode = "0750 82 82";
    serviceConfig = {
      TimeoutStartSec = 300;
    };
  };

  wings = ws.mkWebService {
    name = "pelican-wings";
    subdomain = "node";
    image = "ghcr.io/pelican/wings:v1.0.0";
    port = 8080;
    healthCmd = "none"; # distroless image, no shell for healthchecks
    env = {
      TZ = host.timezone;
    };
    volumes = [
      "/var/run/docker.sock:/var/run/docker.sock"
      "${config.sops.templates."pelican-wings-config".path}:/etc/pelican/config.yml:ro"
      "/var/lib/pelican:/var/lib/pelican"
    ];
    publishPorts = [
      "2022:2022/tcp" # Wings SFTP (file manager bypass for big uploads)
    ];
    dataDirs = [
      "/var/lib/pelican"
      "/var/lib/pelican/volumes"
    ];
    unitConfig = {
      After = [ "docker.service" ];
      Requires = [ "docker.service" ];
    };
    serviceConfig = {
      TimeoutStartSec = 300;
    };
  };
in
{
  sops = {
    secrets = {
      pelican-wings-uuid = {
        sopsFile = ./secrets.yaml;
        mode = "0400";
      };

      pelican-wings-token-id = {
        sopsFile = ./secrets.yaml;
        mode = "0400";
      };

      pelican-wings-token = {
        sopsFile = ./secrets.yaml;
        mode = "0400";
      };

      pelican-smtp-password = {
        sopsFile = ./secrets.yaml;
        mode = "0400";
      };
    };

    templates = {
      # Outbound mail via self-hosted Stalwart (465 = implicit TLS, Laravel ssl).
      "pelican-panel.env" = {
        mode = "0400";
        content = ''
          MAIL_MAILER=smtp
          MAIL_HOST=mail.${host.domain}
          MAIL_PORT=465
          MAIL_USERNAME=play@${host.domain}
          MAIL_PASSWORD=${config.sops.placeholder.pelican-smtp-password}
          MAIL_ENCRYPTION=ssl
          MAIL_FROM_ADDRESS=play@${host.domain}
          MAIL_FROM_NAME=Wagou Play
        '';
      };

      "pelican-wings-config" = {
        mode = "0400";
        content = ''
          debug: false
          uuid: "${config.sops.placeholder.pelican-wings-uuid}"
          token_id: "${config.sops.placeholder.pelican-wings-token-id}"
          token: "${config.sops.placeholder.pelican-wings-token}"
          remote: "https://play.${host.domain}"
          api:
            host: 0.0.0.0
            port: 8080
            ssl:
              enabled: false
            upload_limit: 100
            # Panel reaches wings through Traefik; trust its forwarded headers.
            trusted_proxies:
              - 10.89.0.0/16
          system:
            data: /var/lib/pelican/volumes
            tmp_directory: /var/lib/pelican/tmp
            timezone: ${host.timezone}
            user:
              passwd:
                directory: /var/lib/pelican/passwd
            machine_id:
              directory: /var/lib/pelican/machine-id
            sftp:
              bind_address: 0.0.0.0
              bind_port: 2022
          docker:
            network:
              # docker_gwbridge already takes 172.18.0.0/16 on this host
              # (Dokploy Swarm defaults); keep wings' network clear of it.
              interface: 172.26.0.1
              interfaces:
                v4:
                  subnet: 172.26.0.0/16
                  gateway: 172.26.0.1
        '';
      };
    };
  };

  virtualisation.quadlet.containers = {
    pelican = {
      inherit (panel) containerConfig serviceConfig;
    };
    pelican-wings = {
      inherit (wings) containerConfig unitConfig serviceConfig;
    };
  };

  # Gate wings on an admin-created marker (see Bootstrap step 2): without real
  # node credentials it would crash-loop and spam the journal.
  systemd.services.pelican-wings.unitConfig.ConditionPathExists = "/var/lib/pelican/wings-configured";

  networking.firewall = {
    # Minecraft default port (tcp+udp); add per-game ports here as needed.
    # Satisfactory 7777/udp + 8888/tcp already open in firewall.nix.
    allowedTCPPorts = [
      2022 # Wings SFTP
      25565 # Minecraft
    ];
    allowedUDPPorts = [
      25565 # Minecraft
    ];
  };

  systemd.tmpfiles.rules = panel.tmpfilesRules ++ wings.tmpfilesRules;
}
