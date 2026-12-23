{ config, pkgs, lib, ... }:

# Linux home configuration: Sway, user services and platform-specific packages.

let
  theme = import ./colors.nix;
  inherit (theme) colors accent opacity;
  workspaces = import ./workspaces.nix;
  alwaysOn = import ./always-on.nix { inherit pkgs; };
  mod = "Mod4";

  # Pause swayidle while manually blanked, then restore its previous state.
  # This prevents mouse motion from undoing blanking or cancelling always-on.
  # The .dpms fallback supports older Sway versions.
  blankToggle = pkgs.writeShellScript "sway-blank-toggle" ''
    set -eu
    flag="''${XDG_RUNTIME_DIR:-/tmp}/sway-blank.swayidle-was-active"

    on=$(${pkgs.sway}/bin/swaymsg -t get_outputs -r \
      | ${pkgs.jq}/bin/jq -r 'any(.[]; (.power // .dpms) == true)')

    if [ "$on" = "true" ]; then
      if ${pkgs.systemd}/bin/systemctl --user is-active --quiet swayidle.service; then
        : > "$flag"
        ${pkgs.systemd}/bin/systemctl --user stop swayidle.service
      else
        rm -f "$flag"
      fi
      ${pkgs.sway}/bin/swaymsg "output * power off"
    else
      ${pkgs.sway}/bin/swaymsg "output * power on"
      if [ -e "$flag" ]; then
        rm -f "$flag"
        ${pkgs.systemd}/bin/systemctl --user start swayidle.service
      fi
    fi
  '';

  # Sway's `urgent deny` only covers X11 hints; Wayland windows still turn
  # urgent by requesting activation, so clear urgency on quiet workspaces.
  quietWorkspaces = pkgs.writeShellScript "sway-quiet-workspaces" ''
    ${pkgs.sway}/bin/swaymsg -t subscribe -m '["window"]' \
      | ${pkgs.jq}/bin/jq --unbuffered 'select(.change == "urgent" and .container.urgent) | .container.id' \
      | while read -r id; do
          ${pkgs.sway}/bin/swaymsg -q "[con_id=$id workspace=\"^(${pkgs.lib.concatMapStringsSep "|" (ws: ws.name)
            (builtins.filter (ws: !(ws.urgent or true)) workspaces.named)})$\"] urgent disable" || true
        done
  '';

  # Windows are translucent in two layers: Sway composites every window at
  # `opacity`, and Ghostty draws its background at the same. This switches
  # both to opaque and back. The state is the file Ghostty reads its override
  # from, so it lasts across restarts; `apply` brings Sway in line with it.
  opacityOverride = "${config.xdg.stateHome}/ghostty-opacity";
  opaqueToggle = pkgs.writeShellScript "sway-opaque" ''
    # Usage: sway-opaque toggle|apply
    file=${opacityOverride}
    if [ "$1" = toggle ]; then
      if [ -s "$file" ]; then : > "$file"; else echo "background-opacity = 1" > "$file"; fi
    fi
    if [ -s "$file" ]; then level=1; else level=${toString opacity}; fi
    # The rule is for windows to come, the command for those there are.
    ${pkgs.sway}/bin/swaymsg -q "for_window [all] opacity $level"
    ${pkgs.sway}/bin/swaymsg -q "[all] opacity $level"
    # Ghostty reloads its config on SIGUSR2.
    ${pkgs.sway}/bin/swaymsg -t get_tree \
      | ${pkgs.jq}/bin/jq -r '.. | objects | select(.app_id? == "com.mitchellh.ghostty") | .pid' \
      | ${pkgs.coreutils}/bin/sort -u | while read -r pid; do kill -USR2 "$pid"; done
  '';
in {
  imports = [
    ./firefox.nix
    ./telegram-theme.nix
    ./gtk.nix
    ./quickshell.nix
    ./wallpaper.nix
  ];

  # Symlink ~/Usb to USB mount location
  home.file."Usb".source = config.lib.file.mkOutOfStoreSymlink "/run/media/lucy";

  home.packages = with pkgs; [
    gcc
    telegram-desktop
    discord
    remmina
    gowall              # Recolour images/wallpapers to a palette
    mpvpaper            # Animated wallpaper (see ./wallpaper.nix)
    vscode
    fzf
    chafa               # Inline images in the terminal
    imv
    mpv
    zathura

    # Large development packages used only on the Linux hosts.
    texliveFull
    python3
    devenv
  ];

  # Use the shared palette for fzf.
  home.sessionVariables.FZF_DEFAULT_OPTS = builtins.concatStringsSep " " [
    "--color=bg+:${accent.panel}"
    "--color=bg:-1"
    "--color=fg:${accent.textDim}"
    "--color=fg+:${accent.textBright}"
    "--color=hl:${accent.primary}"
    "--color=hl+:${accent.primary}"
    "--color=info:${accent.primary}"
    "--color=prompt:${accent.primary}"
    "--color=spinner:${accent.primary}"
    "--color=pointer:${accent.hot}"
    "--color=marker:${accent.hot}"
    "--color=header:${accent.line}"
    "--color=border:${accent.line}"
    "--color=gutter:${colors.background}"
    "--border=sharp"
  ];

  fonts.fontconfig.enable = true;

  programs.bash.shellAliases = {
    update = "sudo nixos-rebuild switch --flake /home/lucy/NixOS";
    cleanup = "sudo nix-collect-garbage -d; sudo nixos-rebuild boot --flake /home/lucy/NixOS";
    wake-mac = "wakeonlan 1c:f6:4c:45:3a:91";
    clone = "( { output=$(ghostty 2>&1) || echo \"$output\"; } & disown)";
  };

  # The GPG key keeps its own passphrase. The pinentry asks for it in the
  # Quickshell bar (see pinentry.nix), and every use restarts the hour, so the
  # key stays unlocked while the bar polls; a week bounds it.
  services.gpg-agent = {
    enable = true;
    defaultCacheTtl = 3600;
    maxCacheTtl = 604800;
    pinentry.package = import ./pinentry.nix { inherit pkgs; };
  };

  # Keep the pass store current; the activation hook in pass.nix clones it.
  systemd.user.services.pass-store-sync = {
    Unit.Description = "Pull the pass store";
    Service = {
      Type = "oneshot";
      ExecStart = "%h/.local/bin/pass-store-sync";
    };
  };
  systemd.user.services.sway-quiet-workspaces = {
    Unit = {
      Description = "Keep quiet Sway workspaces from turning urgent";
      PartOf = [ "graphical-session.target" ];
      After = [ "graphical-session.target" ];
    };
    Service = {
      ExecStart = quietWorkspaces;
      Restart = "on-failure";
    };
    Install.WantedBy = [ "graphical-session.target" ];
  };

  systemd.user.timers.pass-store-sync = {
    Unit.Description = "Pull the pass store hourly";
    Timer = {
      OnStartupSec = "2min";
      OnUnitActiveSec = "1h";
    };
    Install.WantedBy = [ "timers.target" ];
  };


  services.swayidle = {
    enable = true;
    timeouts = [
      {
        timeout = 600;
        command = ''${pkgs.sway}/bin/swaymsg "output * power off"'';
        resumeCommand = ''${pkgs.sway}/bin/swaymsg "output * power on"'';
      }
    ];
  };

  # The animated wallpaper and its mpvpaper service live in ./wallpaper.nix.

  # USB auto-mounting
  services.udiskie = {
    enable = true;
    automount = true;
    notify = true;
    tray = "never";  # No tray icon in Sway bar
  };

  # Refuse a Sway config with errors before anything is linked. Only what
  # Sway reports about the config counts: where it cannot start at all, the
  # check says nothing. Unwrapped, because the wrapper starts a D-Bus session
  # with tools the activation's PATH does not have.
  home.activation.checkSwayConfig = lib.hm.dag.entryBefore [ "writeBoundary" ] ''
    runtime=$(mktemp -d)
    if ! report=$(XDG_RUNTIME_DIR=$runtime WLR_BACKENDS=headless WLR_LIBINPUT_NO_DEVICES=1 \
          ${pkgs.swayfx-unwrapped}/bin/sway --validate \
          -c ${config.xdg.configFile."sway/config".source} 2>&1) \
        && echo "$report" | grep -q "Error on line"; then
      echo "$report" | grep "Error on line" >&2
      rm -rf "$runtime"
      exit 1
    fi
    rm -rf "$runtime"
  '';

  # Home Manager reloads Sway through a socket it names after `pgrep -x sway`,
  # which fails as soon as a second Sway runs. Reload the session's own, when
  # what it runs with is not the new config.
  home.activation.reloadSway = lib.hm.dag.entryAfter [ "onFilesChange" ] ''
    socket=$(${pkgs.systemd}/bin/systemctl --user show-environment 2>/dev/null \
      | ${pkgs.gnused}/bin/sed -n 's/^SWAYSOCK=//p')
    if [ -S "$socket" ] && ! ${pkgs.sway}/bin/swaymsg -s "$socket" -t get_config \
        | ${pkgs.jq}/bin/jq -j .config \
        | ${pkgs.diffutils}/bin/cmp -s - ${config.xdg.configFile."sway/config".source}; then
      run ${pkgs.sway}/bin/swaymsg -s "$socket" reload
    fi
  '';

  # Where sway-opaque puts Ghostty's opaque background; missing or empty otherwise.
  programs.ghostty.settings.config-file = "?${opacityOverride}";
  # sway-opaque reloads Ghostty's config, which would show a toast in every window.
  programs.ghostty.settings.app-notifications = "no-config-reload";

  # Sway configuration
  wayland.windowManager.sway = {
    enable = true;
    # SwayFX: Sway with rounded window corners, which the bar's stage uses.
    package = pkgs.swayfx;
    # Its renderer needs a GPU, which the build sandbox has not: the check
    # could only fail there. checkSwayConfig, below, runs it at activation.
    checkConfig = false;
    config = {
      modifier = mod;
      terminal = "ghostty";
      input = {
        "*" = {
          dwt = "enabled";
          tap = "enabled";

          xkb_layout = "de";
          xkb_variant = "nodeadkeys";
          xkb_options = "caps:escape";
          repeat_delay = "200";
          repeat_rate = "60";
          xkb_model = "pc104";
        };
      };
      # Default background for every output. Machines with a screen of a
      # different shape override it per output — see home/desktop.nix.
      output."*".bg = "${./wallpaper.jpg} fill";
      workspaceAutoBackAndForth = true;
      focus = {
        wrapping = "yes";
      };
      assigns = builtins.listToAttrs (map (ws: { name = ws.name; value = ws.assigns; })
        (builtins.filter (ws: ws ? assigns) workspaces.named));
      keybindings = pkgs.lib.mkOptionDefault (
        builtins.listToAttrs (map (i: {
          name = "${mod}+Shift+${toString i}";
          value = "move container to workspace number ${toString i}; workspace number ${toString i}";
        }) [1 2 3 4 5 6 7 8 9] )
        # The named workspaces — Firefox and Telegram — come from
        # ./workspaces.nix, so their glyphs are written down once instead of
        # four times here and once more in the bar's ordering.
        // builtins.listToAttrs (builtins.concatMap (ws: [
          { name = "${mod}+${ws.key}"; value = "workspace ${ws.name}"; }
          { name = "${mod}+Shift+${ws.key}";
            value = "move container to workspace ${ws.name}; workspace ${ws.name}"; }
        ]) workspaces.named)
        // {
          "${mod}+Shift+o" = "floating toggle";
          "${mod}+o" = "focus mode_toggle";

          "${mod}+Shift+tab" = "move scratchpad";
          "${mod}+tab" = "scratchpad show";

          "--locked XF86AudioMute" = "exec pactl set-sink-mute \@DEFAULT_SINK@ toggle";
          "--locked XF86AudioLowerVolume" = "exec pactl set-sink-volume \@DEFAULT_SINK@ -5%";
          "--locked XF86AudioRaiseVolume" = "exec pactl set-sink-volume \@DEFAULT_SINK@ +5%";
          "--locked XF86AudioMicMute" = "exec pactl set-source-mute \@DEFAULT_SOURCE@ toggle";

          # Screenshot: Print = select region, Shift+Print = focused window (also copies to clipboard)
          "Print" = ''exec sh -c 'mkdir -p ~/Screenshots && f=~/Screenshots/region_$(date +%Y-%m-%d_%H-%M-%S).png && grim -g "$(slurp)" "$f" && wl-copy < "$f"' '';
          "Shift+Print" = ''exec sh -c 'mkdir -p ~/Screenshots && win=$(swaymsg -t get_tree | jq -r ".. | select(.focused?) | .app_id // .name // \"window\"" | tr -cs "[:alnum:]-_" "_" | head -c 30) && geo=$(swaymsg -t get_tree | jq -r ".. | select(.focused?) | .rect | \"\(.x),\(.y) \(.width)x\(.height)\"") && f=~/Screenshots/''${win}_$(date +%Y-%m-%d_%H-%M-%S).png && grim -g "$geo" "$f" && wl-copy < "$f"' '';

          # Move entire workspace to the other monitor (cycles through outputs)
          "${mod}+Shift+w" = ''exec swaymsg -t get_outputs | jq '[.[] | select(.active == true)] | .[(map(.focused) | index(true) + 1) % length].name' | xargs swaymsg move workspace to'';

          # Turn the screens off until the same chord is pressed again.
          # --locked so the second press gets through a lock screen, and
          # --no-repeat so holding the key does not blank-unblank in a loop.
          "--locked --no-repeat ${mod}+XF86MonBrightnessDown" = "exec ${blankToggle}";

          # Opaque windows, or translucent ones again ("glass").
          "${mod}+g" = "exec ${opaqueToggle} toggle";

          # Toggle always-on; the bar's coffee pill runs the same script.
          "${mod}+Shift+m" = "exec ${alwaysOn} toggle";

          # Sway names an output's first workspace after the earliest
          # `workspace` binding in the config whenever no output assignment
          # applies. Home Manager sorts bindings, so mod+0 (workspace 10) came
          # first and a fresh screen opened on 10. Rebound in extraConfig, below
          # mod+1..9.
          "${mod}+0" = null;
        }
      );
      # Only the focused window gets the neon; everything else recedes into the
      # dim slate so a single cyan edge marks focus across both monitors.
      colors = {
        background = colors.background;
        focused = {
          border      = accent.primary;
          background  = accent.surface;
          text        = colors.bright.white;
          indicator   = accent.primary;
          childBorder = accent.primary;
        };
        focusedInactive = {
          border      = accent.dim;
          background  = accent.surface;
          text        = accent.muted;
          indicator   = accent.dim;
          childBorder = accent.dim;
        };
        unfocused = {
          border      = accent.dim;
          background  = colors.background;
          text        = accent.muted;
          indicator   = accent.dim;
          childBorder = accent.dim;
        };
        urgent = {
          border      = accent.warm;
          background  = accent.warm;
          text        = colors.background;
          indicator   = accent.warm;
          childBorder = accent.warm;
        };
        placeholder = {
          border      = accent.dim;
          background  = accent.surface;
          text        = accent.muted;
          indicator   = accent.dim;
          childBorder = accent.dim;
        };
      };
      # Quickshell supplies the bar.
      bars = [];
      window.titlebar = false;
      window.border = 1;
      window.hideEdgeBorders = "none";
      window.commands = [
        {
          command = "opacity ${toString opacity}";
          criteria = {
            all = "";
          };
        }
      ];
    };
    extraConfig = ''
      bindsym ${mod}+0 workspace number 10
      # A new Firefox window opened while already on its workspace stays in
      # the background too; elsewhere the assign above already keeps focus put.
      no_focus [app_id="^firefox$"]
      # A reload puts the opacity rule above back; keep the toggle's state.
      exec_always ${opaqueToggle} apply
      # Windows are rounded only while they have gaps, and the bar gives them
      # gaps on its stage: the frame's rounding less that gap (Chrome.qml).
      corner_radius 12
      smart_corner_radius on
    '';
  };
}
