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
    XMPP_HIDDEN_DOMAIN = "hidden.meet.jitsi";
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
      ENABLE_RECORDING = "1";
      ENABLE_TRANSCRIPTIONS = "0";
      ENABLE_LOBBY = "1";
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

      jitsi-jibri-password = {
        sopsFile = ./secrets.yaml;
        mode = "0400";
      };

      jitsi-recorder-password = {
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

      "jitsi-jibri.env" = {
        content = ''
          JIBRI_XMPP_PASSWORD=${config.sops.placeholder.jitsi-jibri-password}
          JIBRI_RECORDER_PASSWORD=${config.sops.placeholder.jitsi-recorder-password}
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
          "/run:size=16M,mode=1777,exec"
          "/tmp:size=16M,mode=1777,noexec"
        ];
        volumes = web.containerConfig.volumes ++ [ "/var/lib/jitsi-storage-web:/storage" ];
      };

      jitsi-prosody.containerConfig = {
        image = "ghcr.io/jitsi/prosody:${jitsiVersion}";
        noNewPrivileges = true;
        readOnly = true;
        tmpfses = [
          "/run:size=16M,mode=1777,exec"
          "/tmp:size=16M,mode=1777,noexec"
        ];
        networks = [ networks.jitsi-internal.ref ];
        networkAliases = [ "xmpp.meet.jitsi" ];
        volumes = [
          "/var/lib/jitsi-prosody-config:/config"
          "/var/lib/jitsi-prosody-plugins:/prosody-plugins-custom"
          "/var/lib/jitsi-storage-prosody:/var/lib/prosody"
        ];
        environmentFiles = [
          config.sops.templates."jitsi.env".path
          config.sops.templates."jitsi-jibri.env".path
        ];
        environments = xmppEnv // {
          XMPP_MODULES = "";
          XMPP_MUC_MODULES = "";
          XMPP_INTERNAL_MUC_MODULES = "";
          JICOFO_AUTH_USER = "focus";
          JVB_AUTH_USER = "jvb";
          ENABLE_AUTH = "1";
          ENABLE_GUESTS = "1";
          ENABLE_RECORDING = "1";
          ENABLE_LOBBY = "1";
          JIBRI_XMPP_USER = "jibri";
          JIBRI_RECORDER_USER = "recorder";
          GLOBAL_MODULES = "statistics,vcard,muc_lobby_rooms";
        };
      };

      jitsi-jicofo.containerConfig = {
        image = "ghcr.io/jitsi/jicofo:${jitsiVersion}";
        noNewPrivileges = true;
        readOnly = true;
        tmpfses = [
          "/run:size=32M,mode=1777,exec"
          "/tmp:size=16M,mode=1777,noexec"
        ];
        networks = [ networks.jitsi-internal.ref ];
        volumes = [ "/var/lib/jitsi-jicofo-config:/config" ];
        environmentFiles = [ config.sops.templates."jitsi.env".path ];
        environments = {
          XMPP_DOMAIN = "meet.jitsi";
          XMPP_AUTH_DOMAIN = "auth.meet.jitsi";
          XMPP_INTERNAL_MUC_DOMAIN = "internal-muc.meet.jitsi";
          XMPP_HIDDEN_DOMAIN = "hidden.meet.jitsi";
          XMPP_SERVER = "jitsi-prosody";
          JICOFO_AUTH_USER = "focus";
          JICOFO_ENABLE_HEALTH_CHECKS = "true";
          ENABLE_RECORDING = "1";
          JIBRI_BREWERY_MUC = "jibribrewery";
          TZ = "Europe/Paris";
        };
      };

      jitsi-jvb.containerConfig = {
        image = "ghcr.io/jitsi/jvb:${jitsiVersion}";
        noNewPrivileges = true;
        readOnly = true;
        tmpfses = [
          "/run:size=32M,mode=1777,exec"
          "/tmp:size=16M,mode=1777,noexec"
        ];
        networks = [ networks.jitsi-internal.ref ];
        volumes = [ "/var/lib/jitsi-jvb-config:/config" ];
        environmentFiles = [ config.sops.templates."jitsi.env".path ];
        environments = {
          XMPP_SERVER = "jitsi-prosody";
          XMPP_DOMAIN = "meet.jitsi";
          XMPP_AUTH_DOMAIN = "auth.meet.jitsi";
          XMPP_INTERNAL_MUC_DOMAIN = "internal-muc.meet.jitsi";
          XMPP_HIDDEN_DOMAIN = "hidden.meet.jitsi";
          JVB_AUTH_USER = "jvb";
          # Media bypasses the HTTP tunnel; advertise both the LAN address
          # (direct ICE for local clients) and the router-forwarded public
          # endpoint (this image release has no TCP harvester — UDP only).
          JVB_ADVERTISE_IPS = host.jitsiAdvertiseEndpoint;
          JVB_STUN_SERVERS = "stun.l.google.com:19302,stun1.l.google.com:19302";
          TZ = "Europe/Paris";
        };
        publishPorts = [
          "10000:10000/udp"
        ];
      };

      jitsi-jibri.containerConfig = {
        image = "ghcr.io/jitsi/jibri:${jitsiVersion}";
        noNewPrivileges = true;
        readOnly = true;
        tmpfses = [
          "/run:size=256M,mode=1777,exec"
          "/tmp:size=256M,mode=1777,noexec"
        ];
        shmSize = "2gb";
        networks = [ networks.jitsi-internal.ref ];
        volumes = [
          "/var/lib/jitsi-jibri-config:/config"
          "/var/lib/jitsi-storage-jibri:/storage"
        ];
        environmentFiles = [ config.sops.templates."jitsi-jibri.env".path ];
        environments = {
          DISPLAY = ":0";
          PUBLIC_URL = "https://nightcall.${host.domain}";
          XMPP_SERVER = "jitsi-prosody";
          XMPP_DOMAIN = "meet.jitsi";
          XMPP_AUTH_DOMAIN = "auth.meet.jitsi";
          XMPP_INTERNAL_MUC_DOMAIN = "internal-muc.meet.jitsi";
          XMPP_HIDDEN_DOMAIN = "hidden.meet.jitsi";
          XMPP_MUC_DOMAIN = "muc.meet.jitsi";
          XMPP_RECORDER_DOMAIN = "recorder.meet.jitsi";
          JIBRI_XMPP_USER = "jibri";
          JIBRI_RECORDER_USER = "recorder";
          JIBRI_BREWERY_MUC = "jibribrewery";
          JIBRI_RECORDING_DIR = "/storage/recordings";
          XMPP_ENV_NAME = "nightcall";
          TZ = "Europe/Paris";
        };
      };
    };
  };

  systemd.tmpfiles.rules = web.tmpfilesRules ++ [
    "d /var/lib/jitsi-prosody-config 0755 root root -"
    "d /var/lib/jitsi-prosody-plugins 0755 root root -"
    "d /var/lib/jitsi-jicofo-config 0755 root root -"
    "d /var/lib/jitsi-jvb-config 0755 root root -"
    "d /var/lib/jitsi-jibri-config 0755 1000 1000 -"
    "d /var/lib/jitsi-storage-web 0755 1000 1000 -"
    "d /var/lib/jitsi-storage-prosody 0755 1000 1000 -"
    "d /var/lib/jitsi-storage-jibri 0755 1000 1000 -"
  ];
}
