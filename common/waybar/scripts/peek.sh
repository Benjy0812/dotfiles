#!/usr/bin/env bash
# Show or hide Waybar: peek.sh show|hide|watch|tick|zone.
#   show/hide  Super press/release (hypr.lua; MangoWM: mango/conf.d/bind.conf).
#   watch      runs for the session (hypr.lua or mango's autostart.sh starts it; a new one replaces the
#              old): a tick every WAYBAR_PEEK_TICK seconds.
#   tick       one look at the cursor: a bar it hovers stays shown until it
#              leaves, and resting on the top screen edge shows the bar.
# config.jsonc maps SIGUSR1 to show and SIGUSR2 to hide, so every signal sets the
# bar's state outright and a lost or repeated one can't leave it inverted.
# The state file holds the latest request: a show id (Super held), hover (shown
# while the cursor is on the bar) or hide. A show whose fullscreen check is
# overtaken by the key release doesn't signal. A peek ends after WAYBAR_PEEK_MAX
# seconds (in case the release was lost) unless a newer peek started. A release
# or that timeout with the cursor on the bar leaves it shown, as hover, and so
# does an open bar menu (menu.sh keeps its pid in $state.menu).
# Each tick also switches Super + left click (window drag, owned by hypr.lua)
# off while the cursor is on the shown bar, so a click there with Super held
# reaches the bar instead of dragging the window under it.
# Neither a show nor the top edge shows the bar over a fullscreen window or a
# game (the "game" tag): a game that hides the cursor pins it to the top edge
# when looking up, and many games run borderless rather than fullscreen.
# Test hooks: WAYBAR_PEEK_SIGNAL (command; the signal name is appended),
# WAYBAR_PEEK_WINDOW (shell command printing `hyprctl -j activewindow` JSON),
# WAYBAR_PEEK_FULLSCREEN (shell command), WAYBAR_PEEK_ZONE (shell command printing
# edge, bar or out), WAYBAR_PEEK_DRAG (command; on or off is appended),
# WAYBAR_PEEK_MAX, WAYBAR_PEEK_TICK.
set -uo pipefail
# shellcheck source-path=SCRIPTDIR source=wm.sh
. "$(dirname -- "$(readlink -f -- "$0")")/wm.sh"
state=${XDG_RUNTIME_DIR:-/tmp}/waybar-peek
signal=${WAYBAR_PEEK_SIGNAL:-"pkill -x '$waybar_proc' --signal"}
window="hyprctl -j activewindow"
if is_mango; then window="'$(dirname -- "$(readlink -f -- "$0")")/wm.sh' activewindow"; fi
# A tag set by a window rule ends in *.
fullscreen=${WAYBAR_PEEK_FULLSCREEN:-"${WAYBAR_PEEK_WINDOW:-$window} | jq -e '.fullscreen > 0 or any(.tags[]?; rtrimstr(\"*\") == \"game\")'"}
max=${WAYBAR_PEEK_MAX:-5}
height=26 # "height" in config.jsonc
monitors=""

current() { cat "$state" 2>/dev/null; }
menu_open() { local pid _; read -r pid _ 2>/dev/null <"$state.menu" && kill -0 "$pid" 2>/dev/null; }

# Where the cursor is on its monitor: edge (top 2 px), bar (the rest of the
# bar's height) or out. Fails when the compositor doesn't answer.
zone() {
  if [[ -n ${WAYBAR_PEEK_ZONE:-} ]]; then
    sh -c "$WAYBAR_PEEK_ZONE"
    return
  fi
  local pos
  [[ -n $monitors ]] || monitors=$(wm monitors) || return 1
  pos=$(wm cursorpos) || return 1
  jq -nr --argjson c "$pos" --argjson m "$monitors" --argjson h "$height" '
    [$m[] | .scale as $s
      | (if .transform % 2 == 1 then [.height, .width] else [.width, .height] end | map(. / $s)) as [$w, $mh]
      | select(.x <= $c.x and $c.x < .x + $w and .y <= $c.y and $c.y < .y + $mh)
      | $c.y - .y][0] as $dy
    | if $dy == null then "out" elif $dy < 2 then "edge" elif $dy < $h then "bar" else "out" end'
}

hide() {
  echo hide >"$state"
  sh -c "$signal USR2"
}

# drag on|off: Hyprland's Super + left click window drag; only on a change.
drag() {
  is_mango && return # it drags windows with Alt, so Super + click reaches the bar
  [[ $(cat "$state.drag" 2>/dev/null) == "$1" ]] && return
  echo "$1" >"$state.drag"
  if [[ -n ${WAYBAR_PEEK_DRAG:-} ]]; then
    sh -c "$WAYBAR_PEEK_DRAG $1"
  else
    hyprctl dispatch "function() if waybar_drag then waybar_drag:set_enabled($([[ $1 == on ]] && echo true || echo false)) end end" >/dev/null
  fi
}

tick() {
  local z prev
  z=$(zone) || return 1
  prev=$(cat "$state.zone" 2>/dev/null)
  echo "$z" >"$state.zone"
  tick_bar "$z" "$prev"
  # The bar is shown unless the state says hide; the edge is part of the bar.
  if [[ $(current) != hide && $z != out ]]; then drag off; else drag on; fi
}

tick_bar() { # zone previous-zone
  local z=$1 prev=$2
  case $(current),$z in
    hover,out) menu_open || hide ;;
    # Two ticks in a row on the edge, so passing over it (say, to a tab bar) doesn't.
    hide,edge | ,edge)
      [[ $prev == edge ]] || return 0
      sh -c "$fullscreen" >/dev/null 2>&1 && return 0
      echo hover >"$state"
      sh -c "$signal USR1"
      ;;
  esac
}

case ${1:-} in
  show)
    id=show-$$-$EPOCHREALTIME
    echo "$id" >"$state"
    sh -c "$fullscreen" >/dev/null 2>&1 && exit 0
    [[ $(current) == "$id" ]] || exit 0 # released (or re-pressed) meanwhile
    sh -c "$signal USR1"
    (sleep "$max"; [[ $(current) == "$id" ]] && "$0" hide) >/dev/null 2>&1 </dev/null &
    disown
    ;;
  hide)
    menu_open && z=bar || z=$(zone)
    case $z in
      edge | bar) echo hover >"$state" ;; # the watcher hides it once the cursor leaves
      *) hide ;;
    esac
    ;;
  tick) tick ;;
  zone) zone ;; # for menu.sh --click
  watch)
    # Replace the watcher a previous `hyprctl reload` started, so edits take effect.
    old=$(cat "$state.pid" 2>/dev/null)
    [[ -n $old && $(ps -o args= -p "$old" 2>/dev/null) == *"peek.sh watch"* ]] && kill "$old"
    exec 9>"$state.lock"
    flock -w 2 9 || exit 0
    echo $$ >"$state.pid"
    n=0
    while sleep "${WAYBAR_PEEK_TICK:-0.2}"; do
      ((n++ % 40 == 0)) && monitors="" # pick up monitor changes every few seconds
      tick || exit 0                    # the compositor is gone
    done
    ;;
  *)
    echo "usage: ${0##*/} show|hide|watch|tick|zone" >&2
    exit 2
    ;;
esac
