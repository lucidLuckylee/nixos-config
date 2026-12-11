{ ... }:

{
  imports = [
    ./hardware-configuration.nix
    ../../modules/common.nix
    ../../modules/users.nix
    ../../modules/sway.nix
    ../../modules/power.nix
    ../../modules/overlays.nix
  ];

  networking.hostName = "nixos";

  # Lets this machine build the Raspberry Pi's system (machines/pi).
  boot.binfmt.emulatedSystems = [ "aarch64-linux" ];

  # Laptop-specific hardware
  home-manager.users.lucy.imports = [ ../../home/laptop.nix ];
}
