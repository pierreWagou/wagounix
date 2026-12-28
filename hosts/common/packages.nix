{ pkgs, ... }:

{
  nixpkgs.config.allowUnfree = true;

  environment.systemPackages = with pkgs; [
    age
    ansible
    bat
    bottom
    chezmoi
    eza
    fd
    fzf
    gcc
    gh
    git
    git-spice
    gnupg
    go
    gws
    mise
    mprocs
    neovim
    opencode
    openldap
    openssl
    pinentry-curses
    process-compose
    rbw
    ripgrep
    sheldon
    sops
    speedtest-cli
    sshfs
    sshpass
    stalwart-cli
    starship
    swaks
    unzip
    wget
    zip
    zoxide
    zsh
  ];
}
