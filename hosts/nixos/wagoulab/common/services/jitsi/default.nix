{ config, host, ... }:

let
  inherit (config.virtualisation.quadlet) networks;
  ws = import ../lib/web-service.nix { inherit config host; };
  jitsiVersion = "stable-11509-2";

  xmppEnv = {
    XMPP_DOMAIN = "meet.jitsi";
    XMPP_AUTH_DOMAIN = "auth.meet.jitsi";
    XMPP_GUEST_DOMAIN = "guest.meet.jitsi";
    XMPP_MUC_DOMAIN = "muc.meet.jitsi";
    XMPP_INTERNAL_MUC_DOMAIN = "internal-muc.meet.jitsi";
    XMPP_RECORDER_DOMAIN = "recorder.meet.jitsi";
    TZ = "Europe/Paris";
  };

  web = ws.mkWebService {
    name = "jitsi-web";
    subdomain = "nightcall";
    image = "ghcr.io/jitsi/web:${jitsiVersion}";
    port = 8000;
    env = xmppEnv // {
      PUBLIC_URL = "https://nightcall.${host.domain}";
      JICOFO_AUTH_USER = "focus";
      JVB_AUTH_USER = "jvb";
      ENABLE_AUTH = "1";
      ENABLE_GUESTS = "1";
      ENABLE_LETSENCRYPT = "0";
      DISABLE_HTTPS = "1";
      ENABLE_HTTP_REDIRECT = "0";
      ENABLE_TRANSCRIPTIONS = "0";
    };
    environmentFiles = [ config.sops.templates."jitsi.env".path ];
    volumes = [ "/var/lib/jitsi-web-config:/config" ];
    extraNetworks = [ networks.jitsi-internal.ref ];
    dataDirs = [ "/var/lib/jitsi-web-config" ];
  };
in
{
  sops = {
    secrets = {
      jitsi-jicofo-password = {
        sopsFile = ./secrets.yaml;
        mode = "0400";
      };

      jitsi-jvb-password = {
        sopsFile = ./secrets.yaml;
        mode = "0400";
      };
    };

    templates = {
      "jitsi.env" = {
        content = ''
          JICOFO_AUTH_PASSWORD=${config.sops.placeholder.jitsi-jicofo-password}
          JVB_AUTH_PASSWORD=${config.sops.placeholder.jitsi-jvb-password}
        '';
      };
    };
  };

  virtualisation.quadlet = {
    networks.jitsi-internal = { };

    containers = {
      jitsi-web.containerConfig = web.containerConfig // {
        readOnly = true;
        tmpfses = [
          "/run:size=16M,uid=1000,gid=1000,mode=1750,exec"
          "/tmp:size=16M,uid=1000,gid=1000,mode=1777,noexec"
        ];
        volumes = web.containerConfig.volumes ++ [ "/var/lib/jitsi-storage-web:/storage" ];
      };

      jitsi-prosody.containerConfig = {
        image = "ghcr.io/jitsi/prosody:${jitsiVersion}";
        noNewPrivileges = true;
        readOnly = true;
        tmpfses = [
          "/run:size=16M,uid=1000,gid=1000,mode=1750,exec"
          "/tmp:size=16M,uid=1000,gid=1000,mode=1777,noexec"
        ];
        networks = [ networks.jitsi-internal.ref ];
        volumes = [
          "/var/lib/jitsi-prosody-config:/config"
          "/var/lib/jitsi-prosody-plugins:/prosody-plugins-custom"
          "/var/lib/jitsi-storage-prosody:/var/lib/prosody"
        ];
        environmentFiles = [ config.sops.templates."jitsi.env".path ];
        environments = xmppEnv // {
          XMPP_MODULES = "";
          XMPP_MUC_MODULES = "";
          XMPP_INTERNAL_MUC_MODULES = "";
          JICOFO_AUTH_USER = "focus";
          JVB_AUTH_USER = "jvb";
          ENABLE_AUTH = "1";
          ENABLE_GUESTS = "1";
          ENABLE_LOBBY = "0";
          GLOBAL_MODULES = "statistics,vcard,muc_lobby_rooms";
        };
      };

      jitsi-jicofo.containerConfig = {
        image = "ghcr.io/jitsi/jicofo:${jitsiVersion}";
        noNewPrivileges = true;
        readOnly = true;
        tmpfses = [
          "/run:size=32M,uid=1000,gid=1000,mode=1750,exec"
          "/tmp:size=16M,uid=1000,gid=1000,mode=1777,noexec"
        ];
        networks = [ networks.jitsi-internal.ref ];
        volumes = [ "/var/lib/jitsi-jicofo-config:/config" ];
        environmentFiles = [ config.sops.templates."jitsi.env".path ];
        environments = {
          XMPP_DOMAIN = "meet.jitsi";
          XMPP_AUTH_DOMAIN = "auth.meet.jitsi";
          XMPP_INTERNAL_MUC_DOMAIN = "internal-muc.meet.jitsi";
          XMPP_SERVER = "jitsi-prosody";
          JICOFO_AUTH_USER = "focus";
          JICOFO_ENABLE_HEALTH_CHECKS = "true";
          TZ = "Europe/Paris";
        };
      };

      jitsi-jvb.containerConfig = {
        image = "ghcr.io/jitsi/jvb:${jitsiVersion}";
        noNewPrivileges = true;
        readOnly = true;
        tmpfses = [
          "/run:size=32M,uid=1000,gid=1000,mode=1750,exec"
          "/tmp:size=16M,uid=1000,gid=1000,mode=1777,noexec"
        ];
        networks = [ networks.jitsi-internal.ref ];
        volumes = [ "/var/lib/jitsi-jvb-config:/config" ];
        environmentFiles = [ config.sops.templates."jitsi.env".path ];
        environments = {
          XMPP_SERVER = "jitsi-prosody";
          XMPP_DOMAIN = "meet.jitsi";
          XMPP_AUTH_DOMAIN = "auth.meet.jitsi";
          XMPP_INTERNAL_MUC_DOMAIN = "internal-muc.meet.jitsi";
          JVB_AUTH_USER = "jvb";
          # JVB auto-detects its public IP via STUN. Pin DOCKER_HOST_ADDRESS
          # to the router's public IP here if media fails behind NAT.
          JVB_STUN_SERVERS = "stun.l.google.com:19302,stun1.l.google.com:19302";
          JVB_TCP_HARVESTER_PORT = "4443";
          JVB_TCP_MAPPED_PORT = "4443";
          TZ = "Europe/Paris";
        };
        publishPorts = [
          "10000:10000/udp"
          "4443:4443"
        ];
      };
    };
  };

  systemd.tmpfiles.rules = web.tmpfilesRules ++ [
    "d /var/lib/jitsi-prosody-config 0755 root root -"
    "d /var/lib/jitsi-prosody-plugins 0755 root root -"
    "d /var/lib/jitsi-jicofo-config 0755 root root -"
    "d /var/lib/jitsi-jvb-config 0755 root root -"
    "d /var/lib/jitsi-storage-web 0755 1000 1000 -"
    "d /var/lib/jitsi-storage-prosody 0755 1000 1000 -"
  ];
}
