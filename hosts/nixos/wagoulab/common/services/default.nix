_: {

  imports = [
    ./podman.nix
    ./secrets.nix
    ./traefik
    ./cloudflared
    ./vaultwarden
    ./jellyfin
    ./home-assistant
    ./mosquitto
    ./homepage
    ./adguardhome
    ./immich
    ./fail2ban.nix
    ./firewall.nix
    ./tailscale.nix
    ./ttyd.nix
    ./rbw.nix
    ./webhook
    ./renovate
    ./kitchenowl
    ./authentik
    ./seafile
    ./firecrawl
    ./penpot
    ./onlyoffice
    ./branding.nix
    ./dokploy
    ./stalwart
    ./omnigent
    ./zulip
    ./jitsi
    ./pelican
    ./zerobyte
  ];
}
