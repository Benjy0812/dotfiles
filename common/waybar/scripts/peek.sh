#!/usr/bin/env bash
# Show or hide Waybar while Super is held: peek.sh show|hide.
# config.jsonc maps SIGUSR1 to show and SIGUSR2 to hide, so every signal sets the
# bar's state outright and a lost or repeated one can't leave it inverted.
# The state file holds the latest request (a show id, or hide): a show whose
# fullscreen check is overtaken by the key release doesn't signal, and a shown bar
# hides itself after WAYBAR_PEEK_MAX seconds unless a newer peek started.
# Test hooks: WAYBAR_PEEK_SIGNAL (command; the signal name is appended),
# WAYBAR_PEEK_FULLSCREEN (shell command), WAYBAR_PEEK_MAX.
set -uo pipefail
state=${XDG_RUNTIME_DIR:-/tmp}/waybar-peek
signal=${WAYBAR_PEEK_SIGNAL:-pkill -x waybar --signal}
fullscreen=${WAYBAR_PEEK_FULLSCREEN:-hyprctl activeworkspace -j | jq -e .hasfullscreen}
max=${WAYBAR_PEEK_MAX:-5}

current() { cat "$state" 2>/dev/null; }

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
    echo hide >"$state"
    sh -c "$signal USR2"
    ;;
  *)
    echo "usage: ${0##*/} show|hide" >&2
    exit 2
    ;;
esac
