#!/usr/bin/env bash
# The one place that knows the compositor: Hyprland (hyprctl) or MangoWM (mmsg).
#   wm monitors|cursorpos|activewindow|workspaces|layers
#     `hyprctl -j` JSON. On MangoWM, mmsg's answers in the same shape, with only
#     the fields the other scripts read; what it can't tell fails.
# The scripts source this; `wm.sh monitors` prints the same from a shell.
# Tested with MangoWM 0.18.2's mmsg.

# Waybar's process name, for pkill -x. NixOS wraps the binary.
# shellcheck disable=SC2034 # used by the scripts that source this
waybar_proc='waybar|\.waybar-wrapped'

is_mango() { [[ -n ${MANGO_INSTANCE_SIGNATURE:-} ]]; }

wm() {
  local json
  if ! is_mango; then
    hyprctl -j "$@"
    return
  fi
  case $1 in
    cursorpos) mmsg get cursorpos ;;
    monitors)
      # Sizes are already logical (scaled and rotated), so no scale to undo.
      json=$(mmsg get all-monitors) || return 1
      jq -c '[.monitors[] | {name, x, y, width, height, scale: 1, transform: 0, focused: .active,
        activeWorkspace: {id: (.active_tags[0] // 1), name: "\(.active_tags[0] // 1)"}}]' <<<"$json"
      ;;
    activewindow)
      # MangoWM has no window tags: Steam games get the "game" tag here.
      json=$(mmsg get focusing-client) || return 1
      jq -c '{fullscreen: (if .is_fullscreen then 2 else 0 end),
        tags: (if (.appid // "") | test("^steam_app_|^starcitizen\\.exe$") then ["game"] else [] end)}' <<<"$json"
      ;;
    workspaces) # its tags
      json=$(mmsg get all-tags) || return 1
      jq -c '[.all_tags[] | .monitor as $m | .tags[]
        | {id: .index, name: "\(.index)", monitor: $m, windows: .client_count}]' <<<"$json"
      ;;
    *) return 1 ;;
  esac
}

if [[ ${BASH_SOURCE[0]} == "$0" ]]; then wm "$@"; fi
