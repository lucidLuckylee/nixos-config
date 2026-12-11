{ lib, pkgs, modulesPath, ... }:

# Raspberry Pi 3 (1 GB): the always-on box. It is the WireGuard server
# (./wireguard.nix) and the SSH gateway that wakes the desktop.
#
# Wi-Fi carries the LAN; the Ethernet port is the direct cable to the desktop.
# The o2 box reserves 192.168.1.190 for it and forwards UDP 51820 and
# TCP 2223 -> 22 there.
#
# Built on the laptop (aarch64 emulation), never on the Pi itself:
#   image:  nix build .#nixosConfigurations.pi.config.system.build.sdImage
#   deploy: nixos-rebuild switch --flake .#pi --target-host Pi --sudo
# Secrets (/etc/wireguard, /etc/njalla-ddns.key, /etc/wifi-secrets, the SSH
# host key) are written into the image after the build, so none are in the
# store; see ~/Plans/NixOS.

let
  # Returns once the desktop's SSH port answers, waking it first if needed.
  desktopAwake = pkgs.writeShellScript "desktop-awake" ''
    set -eu
    nc=${pkgs.netcat-openbsd}/bin/nc
    if ! $nc -z -w 2 10.42.0.2 22; then
      echo "Waking desktop…" >&2
      ${pkgs.wakeonlan}/bin/wakeonlan -i 10.42.0.255 a8:a1:59:19:d8:53 >&2
      deadline=$((SECONDS + 90))
      until $nc -z -w 2 10.42.0.2 22; do
        if (( SECONDS >= deadline )); then
          echo "Desktop did not become reachable within 90 seconds." >&2
          exit 1
        fi
        sleep 2
      done
    fi
  '';
  desktopSshProxy = pkgs.writeShellScript "desktop-ssh-proxy" ''
    ${desktopAwake}
    # stdout is exclusively the desktop's SSH stream, including its host key.
    exec ${pkgs.netcat-openbsd}/bin/nc 10.42.0.2 22
  '';
in
{
  imports = [
    "${modulesPath}/installer/sd-card/sd-image-aarch64.nix"
    ./wireguard.nix
  ];

  nixpkgs.hostPlatform = "aarch64-linux";

  sdImage.compressImage = false;
  # The SD image profile pulls in ZFS, which is dead weight here.
  boot.supportedFilesystems.zfs = lib.mkForce false;

  # Wi-Fi firmware for the onboard Broadcom chip.
  hardware.enableRedistributableFirmware = true;

  zramSwap.enable = true;

  networking.hostName = "pi";
  # eth0/wlan0: the onboard Ethernet is USB and would otherwise be named
  # after its MAC address.
  networking.usePredictableInterfaceNames = false;
  networking.useDHCP = false;
  networking.interfaces.wlan0.useDHCP = true;
  # Direct cable to the desktop, no router in between.
  networking.interfaces.eth0.ipv4.addresses = [
    { address = "10.42.0.1"; prefixLength = 24; }
  ];

  networking.wireless = {
    enable = true;
    interfaces = [ "wlan0" ];
    # Contains `psk_home=<Wi-Fi password>`.
    secretsFile = "/etc/wifi-secrets";
    networks."o2-WLAN78" = {
      pskRaw = "ext:psk_home";
      # Plain WPA2 only: the Pi 3's Broadcom chip does not do WPA3 or fast
      # roaming, and offering them got it kicked off and stuck (2026-12-11).
      authProtocols = [ "WPA-PSK" ];
    };
    # One access point, one fixed box: background scanning for a "better"
    # one only risks dropping the link.
    scanOnLowSignal = false;
  };
  boot.extraModprobeConfig = "options brcmfmac roamoff=1";
  # wpa_supplicant runs unprivileged and reads the secrets file itself.
  systemd.tmpfiles.rules = [ "z /etc/wifi-secrets 0640 root wpa_supplicant -" ];

  # After the link dropped once, wpa_supplicant made a single attempt to
  # rejoin and then sat idle for good. Check the router every minute and
  # escalate: restart the Wi-Fi client, then reload the driver, then reboot.
  systemd.services.wifi-watchdog = {
    serviceConfig.Type = "oneshot";
    path = [ pkgs.iputils pkgs.kmod ];
    script = ''
      count=/run/wifi-watchdog.fails
      if ping -c 3 -W 3 -q 192.168.1.1 >/dev/null; then
        rm -f $count
        exit 0
      fi
      n=$(( $(cat $count 2>/dev/null || echo 0) + 1 ))
      echo $n > $count
      echo "router unreachable, check $n"
      case $n in
        2) systemctl restart wpa_supplicant-wlan0 ;;
        4) modprobe -r brcmfmac_wcc brcmfmac || true
           modprobe brcmfmac
           systemctl restart wpa_supplicant-wlan0 ;;
        10) systemctl reboot ;;
      esac
    '';
  };
  systemd.timers.wifi-watchdog = {
    wantedBy = [ "timers.target" ];
    timerConfig = {
      OnBootSec = "3min";
      OnUnitActiveSec = "1min";
    };
  };

  # The Broadcom driver's power saving makes the box sluggish to answer,
  # which is the opposite of what a gateway is for.
  systemd.services.wifi-powersave-off = {
    wantedBy = [ "multi-user.target" ];
    after = [ "sys-subsystem-net-devices-wlan0.device" ];
    bindsTo = [ "sys-subsystem-net-devices-wlan0.device" ];
    serviceConfig = {
      Type = "oneshot";
      ExecStart = "${pkgs.iw}/bin/iw dev wlan0 set power_save off";
    };
  };

  # Router: external TCP 2223 -> 192.168.1.190:22.
  services.openssh = {
    enable = true;
    settings = {
      PermitRootLogin = "no";
      PasswordAuthentication = false;
      KbdInteractiveAuthentication = false;
    };
  };

  # One-tap desktop for clients that cannot run a ProxyCommand (the phone):
  # SSH to 127.0.0.1:2222 with the Pi as jump host. The first connection
  # wakes the desktop and is held until it answers; the relay exits when
  # idle so the next connection checks again.
  systemd.sockets.desktop-relay = {
    wantedBy = [ "sockets.target" ];
    listenStreams = [ "127.0.0.1:2222" ];
  };
  systemd.services.desktop-relay = {
    serviceConfig = {
      ExecStartPre = desktopAwake;
      ExecStart = "${pkgs.systemd}/lib/systemd/systemd-socket-proxyd --exit-idle-time=30s 10.42.0.2:22";
      TimeoutStartSec = 120;
    };
  };

  users.users.lucy = {
    isNormalUser = true;
    extraGroups = [ "wheel" ];
    openssh.authorizedKeys.keys = [
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIIQ/uYPWOBro+fTurA1097zH5rbx7YH9cyP3H3oUCciX github"
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAID09P/g+UWzZYrhFoWwx9QwK1wwJc6oYTHbD9C9D7Xm5 lee@mac"
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAILem+0m13jvAxhNTDUsv7XGxWcjYic68CSoLwEYSIVjL phone (Termius)"
      ''restrict,command="${desktopSshProxy}" ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAICWue8yfSQOLcpmyp/M3+0xGdB4ci7xnhA6ZUXeGFW1/ desktop-wake-proxy''
    ];
  };
  # Key-only logins and no password set, so sudo cannot ask for one. Remote
  # deploys also need wheel to be allowed to copy store paths in.
  security.sudo.wheelNeedsPassword = false;
  nix.settings.trusted-users = [ "@wheel" ];

  environment.systemPackages = [
    (pkgs.writeShellScriptBin "wake-desktop" ''
      exec ${pkgs.wakeonlan}/bin/wakeonlan -i 10.42.0.255 a8:a1:59:19:d8:53
    '')
  ];

  system.stateVersion = "26.11";
}
