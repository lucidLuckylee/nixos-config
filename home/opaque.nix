# Windows are translucent in two layers: Sway composites every window at
# `opacity`, and Ghostty draws its background at the same. This switches both
# to opaque and back. The state is the file Ghostty reads its override from
# (`state`), so it lasts across restarts and the Quickshell bar can follow it;
# `apply` brings Sway in line with it. Mod+g and the bar's pill run this.
{ pkgs, opacity, state }:

pkgs.writeShellScript "sway-opaque" ''
  # Usage: sway-opaque toggle|apply
  file=${state}
  [ -e "$file" ] || : > "$file"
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
''
