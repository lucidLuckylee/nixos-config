{ pkgs, lib, ... }:

# WireGuard "home VPN" server on the Raspberry Pi (moved here from the Mac,
# keys and all, so existing clients keep working unchanged).
#
# Why here and not on the router: the o2 HomeBox 3 has no VPN server. It does
# have a public IPv4 (no carrier-grade NAT), port forwarding and DynDNS, which
# is all a self-hosted server needs. Clients get a 10.8.0.0/24 address, reach
# the home LAN (192.168.1.0/24) and, by default, route all traffic through
# home.
#
# State outside this file, copied from the Mac and never in the Nix store:
#   /etc/wireguard/server.key   server private key (clients pin its public key)
#   /etc/wireguard/clients/     generated client configs and QR codes
#   /etc/wireguard-clients.pub  public index of those clients
#   /etc/njalla-ddns.key        key for the Njalla "Dynamic" record
# The o2 box (http://o2.box) reserves 192.168.1.190 for the Pi and forwards
# UDP 51820 to it.
#
# New device: `sudo wg-add-client <name>` prints a client config (and a QR
# code for the WireGuard mobile app) plus the `peers` entry to paste below;
# then redeploy. Peers are declarative on purpose: whatever is listed here is
# exactly what can connect.
#
# Debugging: `sudo wg show`, `journalctl -u wireguard-wg0`.

let
  # ── Site settings ──────────────────────────────────────────────────
  # Hostname clients connect to. o2 rotates the public IP on reconnect, so
  # this is a Njalla "Dynamic" record kept current by the updater timer
  # below (the o2 box's own DynDNS client only speaks to paid/expiring
  # providers).
  endpoint = "home.munchy.gay";
  listenPort = 51820;
  # Interface that carries the LAN/internet uplink; VPN traffic is NATed out
  # of it. The Ethernet port is taken by the desktop's wake cable.
  lanInterface = "wlan0";
  vpnNet = "10.8.0.0/24";
  serverAddr = "10.8.0.1/24";
  lanNet = "192.168.1.0/24";
  # DNS handed to clients: the o2 box, so o2.box and LAN names resolve.
  clientDns = "192.168.1.1";

  # ── Peers ──────────────────────────────────────────────────────────
  # One entry per device, produced by `sudo wg-add-client <name>...`.
  # guestNN entries are a pre-generated pool: hand out
  # /etc/wireguard/clients/guestNN.{conf,png} and record who got it in
  # `note`, so the next unused one is easy to find. Delete the line to revoke.
  peers = [
    # { name = "phone";  publicKey = "..."; ip = "10.8.0.3"; }
    { name = "laptop"; publicKey = "qwtpyijimpj8uQ0sRW3MNzNmyJtjuJKXg4DtCWpHMCI="; ip = "10.8.0.2"; note = "lucy laptop"; }
    { name = "guest01"; publicKey = "RTYdmdJFYairZgW6RnmtOFglA9/Mt8alMVk6V0ZCADw="; ip = "10.8.0.3"; note = "lukas phone"; }
    { name = "guest02"; publicKey = "8w8pZtVjpBreasrFNSrhYWplaFDOsOrLXWQCtEtGqAo="; ip = "10.8.0.4"; note = "tinka"; }
    { name = "guest03"; publicKey = "XSshvj7BMKiQ2+d3/DMSopfEns/NtXKVeitRADhOB2g="; ip = "10.8.0.5"; note = "unassigned"; }
    { name = "guest04"; publicKey = "6x+sIEFC0ou0X9We6wdDX1DzecbMCf5nL44H99j4YQ0="; ip = "10.8.0.6"; note = "unassigned"; }
    { name = "guest05"; publicKey = "3Toc/qDSms7L5xvqlCzIFMJRyc02UAnBapXwN8HOMxQ="; ip = "10.8.0.7"; note = "unassigned"; }
    { name = "guest06"; publicKey = "ZPqZz0HCUNzf+pw7SWGIqriGXwDdzKK5TvclJ7yWQBM="; ip = "10.8.0.8"; note = "unassigned"; }
    { name = "guest07"; publicKey = "lz5F6ayX4M61qRq4auIdrwALO/S669bEsHMLt9bl/CM="; ip = "10.8.0.9"; note = "unassigned"; }
    { name = "guest08"; publicKey = "IOSKFxhy7ex7NcEtJlSzjpI3UvvjVmGMtkxJVj2p50s="; ip = "10.8.0.10"; note = "unassigned"; }
    { name = "guest09"; publicKey = "2NhyKUUvnQ6vCiBS64DEe8zQ1BjOgZTDjv8xPseR7k4="; ip = "10.8.0.11"; note = "unassigned"; }
    { name = "guest10"; publicKey = "TmlRC0mNaH95KeeXQiCp7HVm+EErkTF9gB8li1sp4Aw="; ip = "10.8.0.12"; note = "unassigned"; }
  ];

  keyDir = "/etc/wireguard";
  # Public index of generated clients, written by wg-add-client.
  clientIndex = "/etc/wireguard-clients.pub";

  addClient = pkgs.writeShellScriptBin "wg-add-client" ''
    set -euo pipefail
    # sudo resets PATH, so reference the tools by store path.
    export PATH=${lib.makeBinPath [ pkgs.wireguard-tools pkgs.qrencode pkgs.coreutils pkgs.gnugrep pkgs.gawk ]}:$PATH
    if [ "$(id -u)" -ne 0 ]; then echo "run with sudo" >&2; exit 1; fi
    if [ $# -eq 0 ]; then echo "usage: sudo wg-add-client <name> [<name>...]   e.g. guest{01..10}" >&2; exit 1; fi
    dir=${keyDir}/clients
    index=${clientIndex}
    mkdir -p "$dir"; chmod 700 "$dir"
    touch "$index"; chmod 644 "$index"
    for name in "$@"; do
      if [ -e "$dir/$name.key" ]; then
        echo "client '$name' already exists — see $dir/$name.conf" >&2; continue
      fi
      # next free host address: 10.8.0.2 upwards, skipping ones already handed out
      used=$(cat "$dir"/*.ip 2>/dev/null || true)
      n=2
      while echo "$used" | grep -qx "10.8.0.$n"; do n=$((n+1)); done
      ip="10.8.0.$n"
      key=$(umask 077; wg genkey)
      pub=$(echo "$key" | wg pubkey)
      (umask 077; echo "$key" > "$dir/$name.key"; echo "$ip" > "$dir/$name.ip")
      (umask 077; cat > "$dir/$name.conf" <<CONF
    [Interface]
    PrivateKey = $key
    Address = $ip/32
    DNS = ${clientDns}

    [Peer]
    PublicKey = $(cat ${keyDir}/server.pub)
    Endpoint = ${endpoint}:${toString listenPort}
    # Full tunnel. For LAN-only access use: AllowedIPs = ${vpnNet}, ${lanNet}
    AllowedIPs = 0.0.0.0/0
    PersistentKeepalive = 25
    CONF
      )
      qrencode -t ansiutf8 < "$dir/$name.conf" > "$dir/$name.qr"
      qrencode -t png -o "$dir/$name.png" < "$dir/$name.conf"
      # Public index (name, public key, IP) — nothing secret, readable by all.
      echo "$name $pub $ip" >> "$index"
      echo "created $name -> $ip"
    done
    echo
    echo "peers entries for machines/pi/wireguard.nix (then redeploy):"
    awk '{ printf "    { name = \"%s\"; publicKey = \"%s\"; ip = \"%s\"; }\n", $1, $2, $3 }' "$index"
    echo
    echo "hand-out files per client in $dir: <name>.conf (text), <name>.png (QR), <name>.qr (terminal QR)"
  '';
in
{
  environment.systemPackages = with pkgs; [
    wireguard-tools
    qrencode
    addClient
  ];

  networking.wireguard.interfaces.wg0 = {
    ips = [ serverAddr ];
    inherit listenPort;
    privateKeyFile = "${keyDir}/server.key";
    peers = map (p: {
      inherit (p) name publicKey;
      allowedIPs = [ "${p.ip}/32" ];
    }) peers;
  };

  # NAT VPN clients out of the uplink (also turns on IP forwarding).
  networking.nat = {
    enable = true;
    externalInterface = lanInterface;
    internalInterfaces = [ "wg0" ];
  };
  networking.firewall.allowedUDPPorts = [ listenPort ];

  # DynDNS updater: every 5 minutes, point the Njalla record at our current
  # public IPv4. "auto" makes Njalla use the request's source address, and
  # curl -4 guarantees that is the IPv4 one. Does nothing until the key
  # file exists. Log: journalctl -u njalla-ddns
  systemd.services.njalla-ddns = {
    after = [ "network-online.target" ];
    wants = [ "network-online.target" ];
    serviceConfig.Type = "oneshot";
    script = ''
      [ -s /etc/njalla-ddns.key ] || exit 0
      # Retries cover the first run after boot, before Wi-Fi has an address.
      ${pkgs.curl}/bin/curl -4 -sS -m 20 --retry 6 --retry-all-errors --retry-delay 10 \
        "https://njal.la/update/?h=${endpoint}&k=$(cat /etc/njalla-ddns.key)&auto"
    '';
  };
  systemd.timers.njalla-ddns = {
    wantedBy = [ "timers.target" ];
    timerConfig = {
      OnBootSec = "1min";
      OnUnitActiveSec = "5min";
    };
  };
}
