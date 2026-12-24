{ config, pkgs, lib, ... }:

# Quickshell bar and menus. QML components live in ./quickshell; Nix generates
# the palette, helper paths and workspace order.

let
  theme = import ./colors.nix;
  inherit (theme) colors accent;
  workspaces = import ./workspaces.nix;
  alwaysOn = import ./always-on.nix { inherit pkgs; };
  agenda = import ./agenda.nix { inherit pkgs; };
  mail = import ./mail.nix { inherit pkgs; };
  opaque = import ./opaque.nix {
    inherit pkgs;
    inherit (theme) opacity;
    state = "${config.xdg.stateHome}/ghostty-opacity";
  };

  # df is the only polled readout; expose a store-backed helper to the service.
  diskFree = pkgs.writeShellScript "disk-free" ''
    ${pkgs.coreutils}/bin/df -h --output=avail / | ${pkgs.coreutils}/bin/tail -n1
  '';

  # CPU load, memory, CPU temperature and the root disk as one JSON line every
  # two seconds, for as long as the system menu is open.
  stats = pkgs.writeShellScript "system-stats" ''
    export PATH=${lib.makeBinPath [ pkgs.coreutils pkgs.gawk ]}
    for hwmon in /sys/class/hwmon/hwmon*; do
      case "$(cat "$hwmon/name" 2>/dev/null)" in
        k10temp|coretemp|zenpower) sensor=$hwmon/temp1_input ;;
      esac
    done

    last_total=0
    # A killed Quickshell leaves this script running: end when it is gone.
    while kill -0 "$PPID" 2>/dev/null; do
      read -r _ user nice system idle iowait irq softirq steal _ < /proc/stat
      total=$((user + nice + system + idle + iowait + irq + softirq + steal))
      busy=$((total - idle - iowait))
      # The load is what happened between two readings: the first only waits.
      if [ "$last_total" -gt 0 ] && [ "$total" -gt "$last_total" ]; then
        cpu=$((100 * (busy - last_busy) / (total - last_total)))
        memory=$(awk '/^MemTotal:/ { total = $2 } /^MemAvailable:/ { free = $2 }
          END { printf "\"memTotal\": %d, \"memUsed\": %d", total * 1024, (total - free) * 1024 }' /proc/meminfo)
        disk=$(df -B1 --output=size,used,avail / | awk 'NR == 2 {
          printf "\"diskTotal\": %s, \"diskUsed\": %s, \"diskFree\": %s", $1, $2, $3 }')
        temp=$(cat "''${sensor:-/nonexistent}" 2>/dev/null || echo -1000)
        echo "{\"cpu\": $cpu, $memory, $disk, \"temp\": $((temp / 1000))}"
        sleep 2
      else
        sleep 0.3
      fi
      last_total=$total
      last_busy=$busy
    done
  '';

  # Executables on PATH for the launcher, as wmenu-run lists them.
  commands = pkgs.writeShellScript "list-commands" ''
    IFS=:
    ${pkgs.findutils}/bin/find -L $PATH -maxdepth 1 -type f -executable -printf '%f\n' 2>/dev/null \
      | ${pkgs.coreutils}/bin/sort -u
  '';

  # Pi sessions publish their state as one file each (agents/pi/presence.ts).
  # Print them all as one JSON line whenever a file changes, leaving out the
  # files of processes that are gone: a killed Pi cannot remove its own.
  agentSessions = pkgs.writeShellScript "agent-sessions" ''
    dir="$XDG_RUNTIME_DIR/pi-sessions"
    ${pkgs.coreutils}/bin/mkdir -p "$dir"

    list() {
      for file in "$dir"/*.json; do
        pid=''${file##*/}
        [ -d "/proc/''${pid%.json}" ] && ${pkgs.coreutils}/bin/cat "$file"
      done | ${pkgs.jq}/bin/jq -cs 'sort_by(.pid)'
    }

    # The watcher ends with this script, even when Quickshell kills it.
    coproc watch {
      exec ${pkgs.util-linux}/bin/setpriv --pdeathsig TERM \
        ${pkgs.inotify-tools}/bin/inotifywait -qm -e moved_to -e delete "$dir"
    }

    last=
    # A killed Quickshell leaves this script running: end when it is gone.
    while kill -0 "$PPID" 2>/dev/null; do
      if now=$(list) && [ "$now" != "$last" ]; then
        echo "$now"
        last=$now
      fi
      # Wake on a change, and every few seconds to notice a killed session.
      # Without the watcher there is nothing to wait for.
      read -r -t 5 -u "''${watch[0]}" _ || [ $? -gt 128 ] || break
    done
  '';

  # Generate the QML palette from the shared theme.
  themeQml = pkgs.writeText "Theme.qml" ''
    pragma Singleton

    import Quickshell
    // `color` is a QtQuick type, not a QML language primitive: without this
    // import every property below fails with "color is not a type".
    import QtQuick

    Singleton {
        readonly property color background: "${colors.background}"
        readonly property color foreground: "${colors.foreground}"

        readonly property color primary:    "${accent.primary}"
        readonly property color panel:      "${accent.panel}"
        readonly property color line:       "${accent.line}"
        readonly property color textDim:    "${accent.textDim}"
        readonly property color textBright: "${accent.textBright}"
        readonly property color warm:       "${accent.warm}"
        readonly property color hot:        "${accent.hot}"
        // The line along the pane's edge; Sway draws the focused window's border in it too.
        readonly property color rim:        "${accent.rim}"

        // How opaque the windows are while they are translucent; the bar's pane follows.
        readonly property real windowOpacity: ${toString theme.opacity}

        // The raster dot, at the same pitch the terminal and Firefox use. Only
        // the flyout draws it — the bar is a flat field (see Bar.qml).
        readonly property color rasterDot: "${accent.rasterDot}"
        readonly property int dotGap: ${toString theme.dotGap}


        readonly property string fontFamily: "DejaVu Sans Mono"

        // Device class icons come out of the Nerd Font private use area, so
        // they need the patched family by its own name — fontconfig's fuzzy
        // match on "DejaVu Sans Mono" resolves to the unpatched font, which
        // has none of those codepoints and draws every one as a box.
        readonly property string iconFont: "DejaVuSansM Nerd Font Mono"
    }
  '';

  # Pass helper store paths into QML.
  pathsQml = pkgs.writeText "Paths.qml" ''
    pragma Singleton

    import Quickshell

    Singleton {
        readonly property string diskFree: "${diskFree}"
        readonly property string alwaysOn: "${alwaysOn}"
        readonly property string agenda: "${agenda}"
        readonly property string mail: "${mail}"
        readonly property string opaque: "${opaque}"
        readonly property string stats: "${stats}"
        readonly property string commands: "${commands}"
        readonly property string agentSessions: "${agentSessions}"
    }
  '';

  # Share named workspace order with the Sway keybindings.
  sessionQml = pkgs.writeText "Session.qml" ''
    pragma Singleton

    import Quickshell

    Singleton {
        readonly property var namedWorkspaces: [${
          lib.concatMapStringsSep ", " (ws: ''"${ws.name}"'') workspaces.named
        }]
    }
  '';

  sources = suffix: lib.filterAttrs (file: type: type == "regular" && lib.hasSuffix suffix file)
    (builtins.readDir ./quickshell);

  # Qt loads fragment shaders in its own compiled form.
  shader = file: pkgs.runCommand "${file}.qsb" { } ''
    ${pkgs.qt6.qtshadertools}/bin/qsb --glsl "100 es,120,150" -o $out ${./quickshell + "/${file}"}
  '';

  # Assemble all QML components, shaders and generated singletons in one directory.
  configDir = pkgs.linkFarm "quickshell-config" ([
    { name = "Theme.qml"; path = themeQml; }
    { name = "Paths.qml"; path = pathsQml; }
    { name = "Session.qml"; path = sessionQml; }
  ] ++ lib.mapAttrsToList (file: _: {
    name = file;
    path = ./quickshell + "/${file}";
  }) (sources ".qml")
  ++ lib.mapAttrsToList (file: _: {
    name = "${file}.qsb";
    path = shader file;
  }) (sources ".frag"));
in {
  # Quickshell talks to BlueZ over D-Bus through its Quickshell.Bluetooth
  # module; nothing else is needed on the Quickshell side. The daemon itself is
  # enabled in the system config (hardware.bluetooth), not here.
  home.packages = [ pkgs.quickshell ];

  # Mod+d opens the launcher in the bar. The running bar is addressed by its
  # process, not by its config's store path: that changes with every rebuild,
  # and a Sway that missed the reload kept a binding to a bar that was gone.
  wayland.windowManager.sway.config.menu = "${pkgs.writeShellScript "launcher-toggle" ''
    exec ${pkgs.quickshell}/bin/quickshell ipc \
      --pid "$(${pkgs.systemd}/bin/systemctl --user show -p MainPID --value quickshell)" \
      call launcher toggle
  ''}";

  # Mod+m opens the mail menu, addressed like the launcher.
  wayland.windowManager.sway.config.keybindings = lib.mkOptionDefault {
    "${config.wayland.windowManager.sway.config.modifier}+m" = "exec ${pkgs.writeShellScript "mail-toggle" ''
      exec ${pkgs.quickshell}/bin/quickshell ipc \
        --pid "$(${pkgs.systemd}/bin/systemctl --user show -p MainPID --value quickshell)" \
        call mail toggle
    ''}";
  };

  # What fills the disk, for the bar's storage readout. Scanning takes a few
  # minutes, so it runs in the background at idle priority and the bar reads
  # the stored result (disk-usage.py).
  systemd.user.services.disk-usage = {
    Unit.Description = "Measure what fills the disk";
    Service = {
      Type = "oneshot";
      Environment = "PATH=${lib.makeBinPath [ pkgs.coreutils pkgs.nix ]}";
      ExecStart = "${pkgs.python3}/bin/python3 ${./disk-usage.py} %C/quickshell/disk.json";
      Nice = 19;
      IOSchedulingClass = "idle";
    };
  };
  systemd.user.timers.disk-usage = {
    Unit.Description = "Measure what fills the disk a few times a day";
    Timer = {
      OnStartupSec = "5min";
      OnUnitActiveSec = "6h";
    };
    Install.WantedBy = [ "timers.target" ];
  };

  # Include the config store path in ExecStart so Home Manager restarts the
  # service whenever a QML component changes.
  systemd.user.services.quickshell = {
    Unit = {
      Description = "Quickshell session shell";
      PartOf = [ "graphical-session.target" ];
      After = [ "graphical-session.target" ];
    };
    Service = {
      ExecStart = "${pkgs.quickshell}/bin/quickshell --path ${configDir}/shell.qml";
      Restart = "on-failure";
      RestartSec = 3;
    };
    Install.WantedBy = [ "graphical-session.target" ];
  };
}
