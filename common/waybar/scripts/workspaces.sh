#!/usr/bin/env bash
# Waybar workspaces module (custom/workspaces, return-type json).
#   workspaces.sh          print one JSON line now and on every Hyprland workspace/window event
#   workspaces.sh render   stdin {"active":<hyprctl activeworkspace -j>,"all":<hyprctl workspaces -j>} -> JSON line
#   workspaces.sh cycle N  next (N>0) / previous (N<0) workspace group, else plain next/previous workspace
# Workspaces named g<group>-b<block>-<slot> belong to that group; numbered ones are group 1,
# slot (id-1)%10+1. The G<n> prefix shows only when some group-2+ workspace exists.
set -uo pipefail

render() {
  jq -c '
    def info:
      ([.name | capture("^g(?<g>[0-9]+)-b[0-9]+-(?<s>[0-9]+)$")] | first) as $m
      | if $m then {g: ($m.g | tonumber), s: ($m.s | tonumber)}
        elif .id > 0 then {g: 1, s: ((.id - 1) % 10 + 1)}
        else null end;
    .active.monitor as $mon
    | (.active | info // {g: 1, s: 0}) as $a
    | ([.all[] | info | select(. != null) | .g] | any(. >= 2)) as $groups
    | ([.all[] | select(.monitor == $mon and .windows > 0) | info | select(. != null and .g == $a.g) | .s]
       + [$a.s] | map(select(. > 0)) | unique) as $slots
    | {
        text: ((if $groups then "G\($a.g) " else "" end)
          + ($slots | map(if . == $a.s then "<b>\(.)</b>" else tostring end) | join(" "))),
        tooltip: "Workspace \(.active.name)\(if $groups then " · group \($a.g)" else "" end)",
        class: "g\($a.g)"
      }'
}

live() {
  printf '{"active":%s,"all":%s}' "$(hyprctl activeworkspace -j)" "$(hyprctl workspaces -j)" | render
}

case ${1:-} in
  render) render ;;
  cycle)
    n=${2:-1}
    if ! hyprctl dispatch "o.groups.cycle($n)" >/dev/null 2>&1; then
      if ((n < 0)); then rel="e$n"; else rel="e+$n"; fi
      hyprctl dispatch "hl.dsp.focus({ workspace = \"$rel\" })" >/dev/null
    fi
    ;;
  "")
    live
    sock=${XDG_RUNTIME_DIR:-/run/user/$UID}/hypr/${HYPRLAND_INSTANCE_SIGNATURE:-}/.socket2.sock
    while true; do
      socat -u "UNIX-CONNECT:$sock" - 2>/dev/null | while IFS= read -r line; do
        case ${line%%>>*} in
          workspace* | focusedmon* | *window* | createworkspace* | destroyworkspace* | renameworkspace* | moveworkspace*) live ;;
        esac
      done
      sleep 1
      live
    done
    ;;
  *)
    echo "usage: ${0##*/} [render | cycle N]" >&2
    exit 2
    ;;
esac
