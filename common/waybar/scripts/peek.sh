#!/usr/bin/env bash
# Show or hide Waybar while Super is held: peek.sh show|hide.
# Waybar only has SIGUSR1 = toggle, so the state file remembers whether it is shown
# (missing = hidden) and a signal is sent only on a real change. A shown bar hides
# itself after WAYBAR_PEEK_MAX seconds in case the key release got lost.
# Test hooks: WAYBAR_PEEK_SIGNAL, WAYBAR_PEEK_FULLSCREEN (shell commands), WAYBAR_PEEK_MAX.
set -uo pipefail
state=${XDG_RUNTIME_DIR:-/tmp}/waybar-peek
signal=${WAYBAR_PEEK_SIGNAL:-pkill -USR1 -x waybar}
fullscreen=${WAYBAR_PEEK_FULLSCREEN:-hyprctl activeworkspace -j | jq -e .hasfullscreen}
max=${WAYBAR_PEEK_MAX:-5}

current() { cat "$state" 2>/dev/null || echo hide; }

case ${1:-} in
  show)
    sh -c "$fullscreen" >/dev/null 2>&1 && exit 0
    [[ $(current) == show ]] && exit 0
    sh -c "$signal"
    echo show >"$state"
    (sleep "$max"; [[ $(current) == show ]] && "$0" hide) >/dev/null 2>&1 </dev/null &
    disown
    ;;
  hide)
    [[ $(current) == hide ]] && exit 0
    sh -c "$signal"
    echo hide >"$state"
    ;;
  *)
    echo "usage: ${0##*/} show|hide" >&2
    exit 2
    ;;
esac
