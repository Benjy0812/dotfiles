#!/usr/bin/env bash
# Waybar workspace switcher: custom/workspaces (the group label) and custom/ws1-10
# (the current group's workspaces, one module each so each number is clickable).
#   workspaces.sh          label JSON now and on every Hyprland workspace/window event;
#                          also writes the slots to $XDG_RUNTIME_DIR/waybar-ws.<output>
#                          and refreshes custom/ws1-10 (signal 9) when they change
#   workspaces.sh slot N   slot N's JSON from that file (custom/wsN, on signal 9)
#   workspaces.sh focus N  go to workspace N of the bar's monitor's current group
#   workspaces.sh cycle N  next (N>0) / previous (N<0) group, else next/previous workspace
#   workspaces.sh group G  go to group G (same slot)
#   workspaces.sh menu     the groups popup (Quickshell), or a fuzzel menu without it
#   workspaces.sh panel    the groups popup's data as JSON (panel -: from render's stdin)
#   workspaces.sh render   stdin {"mon":NAME,"monitors":<hyprctl monitors -j>,"all":<hyprctl workspaces -j>}
#                          -> the label line, then slots 1-10, one JSON line each
# Workspaces named g<group>-b<block>-<slot> belong to that group (benjy.workspaces
# plugin, o.groups); numbered ones are group 1, slot (id-1)%10+1. Each bar shows its
# own monitor ($WAYBAR_OUTPUT_NAME, else the focused one).
set -uo pipefail
dir=$(dirname -- "$(readlink -f -- "$0")")
groups=3 # GROUPS in benjy.workspaces/workspaces.lua
mon=${WAYBAR_OUTPUT_NAME:-${WAYBAR_POPUP_OUTPUT:-}}
cache=${XDG_RUNTIME_DIR:-/tmp}/waybar-ws.

state() { # the render/panel input for $mon
  printf '{"mon":"%s","monitors":%s,"all":%s}' "$mon" "$(hyprctl monitors -j)" "$(hyprctl workspaces -j)"
}

# jq: $m the monitor (named, else focused), $a its active {g, s}, $ws its workspaces with {g, s}.
prelude='
  def info:
    ([.name | capture("^g(?<g>[0-9]+)-b[0-9]+-(?<s>[0-9]+)$")] | first) as $m
    | if $m then {g: ($m.g | tonumber), s: ($m.s | tonumber)}
      elif .id > 0 then {g: 1, s: ((.id - 1) % 10 + 1)}
      else null end;
  ([.monitors[] | select(.name == $in.mon)] + [.monitors[] | select(.focused)])[0] as $m
  | ($m.activeWorkspace | info // {g: 1, s: 1}) as $a
  | [.all[] | select(.monitor == $m.name) | (info // empty) + {windows}] as $ws
  | $groups as $n'

render() {
  jq -c --argjson groups "$groups" ". as \$in | $prelude"'
    | {text: "G\($a.g)", class: "g\($a.g)"},
      (range(1; 11) as $s
       | {text: "\($s)",
          class: ["ws", (if $s == $a.s then "active"
            elif any($ws[]; .g == $a.g and .s == $s and .windows > 0) then "occupied"
            else "empty" end)]})'
}

panel() {
  jq -c --argjson groups "$groups" ". as \$in | $prelude"'
    | {monitor: $m.name, active: $a.g,
       groups: [range(1; ([$n, ($ws | map(.g) | max // 1)] | max) + 1) as $g
         | {group: $g, active: ($g == $a.g),
            windows: ([$ws[] | select(.g == $g) | .windows] | add // 0),
            slots: ([$ws[] | select(.g == $g and .windows > 0) | .s] | unique)}]}'
}

dispatch() { hyprctl dispatch "$1" 2>/dev/null | grep -qx ok; }
arg() { [[ -n $mon ]] && printf ', "%s"' "$mon"; }

case ${1:-} in
  render) render ;;
  panel) if [[ ${2:-} == - ]]; then panel; else state | panel; fi ;;
  slot)
    lines=()
    mapfile -t lines <"$cache${mon:-}" 2>/dev/null
    echo "${lines[${2:-1} - 1]:-}"
    ;;
  focus)
    dispatch "o.groups.focus(${2:-1}$(arg))" || dispatch "hl.dsp.focus({ workspace = ${2:-1} })"
    ;;
  cycle)
    n=${2:-1}
    if ! dispatch "o.groups.cycle($n$(arg))"; then
      if ((n < 0)); then rel="e$n"; else rel="e+$n"; fi
      dispatch "hl.dsp.focus({ workspace = \"$rel\" })"
    fi
    ;;
  group)
    cur=$(state | panel | jq -r .active)
    ((${2:-1} == cur)) || dispatch "o.groups.cycle($((${2:-1} - cur))$(arg))"
    ;;
  menu)
    command -v qs >/dev/null && exec "$dir/menu.sh" --popup workspaces
    "$dir/menu.sh" --claim workspaces || exit 0
    g=$(state | panel | jq -r '.groups[] | "\(if .active then "󰄴" else "󰄰" end)  Group \(.group)  \(.windows) windows"' \
      | "$dir/menu.sh" --id workspaces --header "󰕰  Workspace groups" --index) || exit 0
    [[ -n $g ]] && "$0" group $((g + 1))
    ;;
  "")
    [[ -n $mon ]] || mon=$(hyprctl monitors -j | jq -r '.[] | select(.focused) | .name')
    parent=$PPID
    live() { # label to stdout, slots to the cache; fails once Waybar is gone
      local out
      kill -0 "$parent" 2>/dev/null || return 1
      out=$(state | render) || return 0
      echo "${out%%$'\n'*}" || return 1
      if [[ ${out#*$'\n'} != "$(cat "$cache$mon" 2>/dev/null)" ]]; then
        printf '%s\n' "${out#*$'\n'}" >"$cache$mon.part" && mv "$cache$mon.part" "$cache$mon"
        pkill -x -RTMIN+9 waybar 2>/dev/null
      fi
    }
    live || exit 0
    sock=${XDG_RUNTIME_DIR:-/run/user/$UID}/hypr/${HYPRLAND_INSTANCE_SIGNATURE:-}/.socket2.sock
    while true; do
      socat -u "UNIX-CONNECT:$sock" - 2>/dev/null | while IFS= read -r line; do
        case ${line%%>>*} in
          workspace* | focusedmon* | *window* | createworkspace* | destroyworkspace* | renameworkspace* | moveworkspace*)
            live || exit 1
            ;;
        esac
      done
      sleep 1
      live || exit 0
    done
    ;;
  *)
    echo "usage: ${0##*/} [slot N | focus N | cycle N | group G | menu | panel | render]" >&2
    exit 2
    ;;
esac
