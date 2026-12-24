#!/usr/bin/env bash
# Bar menus (Wi-Fi, Bluetooth, Tailscale): fuzzel --dmenu in the look of
# Omarchy's bar popups, opened right under the module that was clicked.
#   ... | menu.sh [--id ID] [--header TEXT] [--refresh CMD] [fuzzel args]
#           entries on stdin, choice on stdout (as fuzzel). Closes any other
#           open menu first. --header is the panel's title row. --refresh runs
#           CMD (a scan) once the menu is open; when it prints a different list
#           the menu reopens with it in the same place (fuzzel can't update its
#           list in place, so search text typed meanwhile is lost).
#   menu.sh --claim ID   a module script starts: close the open menu; fails when
#           that was ID's own menu, so a second click on a module only closes it.
#   menu.sh --click      any click (hypr.lua bind): close the open menu when the
#           click is outside it. MangoWM has no such bind: there the popup itself
#           catches the click, and a fuzzel menu closes on Esc or its module. On the bar, only when no module claimed it.
# The menu is centred on the cursor at click time, below the bar, on that
# monitor and kept on screen. While it is open the bar stays shown (peek.sh
# reads the pid in $XDG_RUNTIME_DIR/waybar-peek.menu).
# Test hooks: WAYBAR_MENU_CURSOR, WAYBAR_MENU_MONITORS, WAYBAR_MENU_LAYERS
# (hyprctl -j cursorpos / monitors / layers JSON), WAYBAR_MENU_FUZZEL (command
# run instead of fuzzel).
set -uo pipefail
dir=$(dirname -- "$(readlink -f -- "$0")")
# shellcheck source-path=SCRIPTDIR source=wm.sh
. "$dir/wm.sh"
state=${XDG_RUNTIME_DIR:-/tmp}/waybar-peek
open=$state.menu        # "pid id" of the open menu
claim=$state.menu.claim # time of the latest --claim
bar=26                  # "height" in config.jsonc

now() {
  local t=$EPOCHREALTIME
  echo "${t/[.,]/}" # microseconds; the separator follows the locale
}
hypr() { # cursorpos|monitors|layers, or its test hook
  local hook=WAYBAR_MENU_${1^^}
  [[ $1 == cursorpos ]] && hook=WAYBAR_MENU_CURSOR
  if [[ -n ${!hook:-} ]]; then echo "${!hook}"; else wm "$1" 2>/dev/null; fi
}
current() { # "pid id" of the open menu, if one is open
  local pid id
  read -r pid id 2>/dev/null <"$open" || return 1
  kill -0 "$pid" 2>/dev/null || return 1
  echo "$pid $id"
}
tree() { # pid: its descendants, deepest first
  local c
  for c in $(pgrep -P "$1"); do
    tree "$c"
    echo "$c"
  done
}
close() { # pid: stop its fuzzel (a reopened one too) and its scan, and wait for the menu to end
  for _ in {1..50}; do
    # shellcheck disable=SC2046 # one pid per word
    kill $(tree "$1") 2>/dev/null
    kill -0 "$1" 2>/dev/null || return 0
    sleep 0.02
  done
}

case ${1:-} in
  --claim)
    now >"$claim"
    cur=$(current) || exit 0
    close "${cur%% *}"
    [[ ${cur#* } != "${2:-}" ]]
    exit
    ;;
  --popup)
    # popup/shell.qml (Quickshell) for ID, in the place a fuzzel menu would
    # open; the same open file, so --claim, --click and peek.sh treat it alike.
    "$0" --claim "$2" || exit 0
    width=360
    place=$(jq -nr --argjson c "$(hypr cursorpos || echo null)" --argjson m "$(hypr monitors || echo '[]')" --argjson w "$width" '
      [$m[] | .scale as $s
        | (if .transform % 2 == 1 then [.height, .width] else [.width, .height] end | map(. / $s)) as [$mw, $mh]
        | select($c != null and .x <= $c.x and $c.x < .x + $mw and .y <= $c.y and $c.y < .y + $mh)
        | {name, x: ([($c.x - .x - $w / 2) | floor, $mw - $w - 4] | min | [., 4] | max)}][0]
      | if . == null then "" else "\(.name) \(.x)" end' 2>/dev/null)
    read -r output x <<<"$place"
    alpha=1
    grep -qE '^\s*background: rgba' "$dir/../style.css" 2>/dev/null && alpha=0.4 # as fuzzel below
    echo "$$ $2" >"$open"
    [[ $(cat "$state" 2>/dev/null) == hide ]] || echo hover >"$state"
    trap '[[ $(cut -d" " -f1 "$open" 2>/dev/null) == $$ ]] && rm -f "$open"' EXIT
    # In braces, so bash's "Terminated" when a click closes it goes nowhere too.
    { WAYBAR_POPUP=$2 WAYBAR_POPUP_OUTPUT=${output:-} WAYBAR_POPUP_X=${x:-4} WAYBAR_POPUP_Y=$((bar + 4)) \
      WAYBAR_POPUP_CATCH=$(is_mango && echo "$bar") WAYBAR_POPUP_SCRIPTS=$dir WAYBAR_POPUP_ALPHA=$alpha \
      ${WAYBAR_MENU_QS:-qs} -p "$dir/../popup" >/dev/null 2>&1; } 2>/dev/null
    exit 0
    ;;
  --click)
    cur=$(current) || exit 0
    t=$(now)
    inside=$(jq -nr --argjson c "$(hypr cursorpos)" --argjson l "$(hypr layers)" '
      [$l | .. | objects | select(.namespace? == "waybar-menu")][0] as $m
      | $m != null and $m.x <= $c.x and $c.x < $m.x + $m.w and $m.y <= $c.y and $c.y < $m.y + $m.h' 2>/dev/null)
    [[ $inside == true ]] && exit 0
    case $("$dir/peek.sh" zone 2>/dev/null) in
      edge | bar)
        # Maybe a module: its script claims within a moment of the click.
        sleep "${WAYBAR_MENU_CLAIM_WAIT:-0.4}"
        (($(cat "$claim" 2>/dev/null || echo 0) > t)) && exit 0
        ;;
    esac
    [[ $(current) == "$cur" ]] && close "${cur%% *}"
    exit 0
    ;;
esac

id=menu header="" refresh=""
while :; do
  case ${1:-} in
    --id) id=$2 ;;
    --header) header=$2 ;;
    --refresh) refresh=$2 ;;
    *) break ;;
  esac
  shift 2
done
input=$(cat)
cur=$(current) && close "${cur%% *}"

# Look: the bar's own colours (black, #e0e0e0 text, greys, white for what is
# selected or typed) in the layout of Omarchy's popups: a header row, a search
# field, 28 px rows, 14 px padding, the selected row tinted. See-through
# (blurred by the waybar-menu layer rule in hypr.lua) when the bar is,
# following the background toggle in style.css.
alpha=ff
# 40% black (0x66): a little lighter than the bar's 50%, so the blur shows
# clearly behind the larger menus; layer rules can't make the blur itself
# stronger (its size is Hyprland's global decoration:blur).
grep -qE '^\s*background: rgba' "$dir/../style.css" 2>/dev/null && alpha=66
radius=$(wm getoption decoration:rounding 2>/dev/null | jq -r '.int // 0' 2>/dev/null)

# Width: the longest entry or header, within reason. JetBrains Mono is 0.6 em
# wide, so 7.2 px a character at 12 px. Placement: the monitor under the cursor
# at the click, the menu centred on it. Worked out again when a scan reopens
# the menu, from the same cursor, so it stays centred in the same place.
pad=14
cursor=$(hypr cursorpos || echo null) monitors=$(hypr monitors || echo '[]')
layout() { # fills cols and args from $input
  local l width place output x
  cols=${#header}
  while IFS= read -r l; do
    l=${l%%$'\t'*} # hidden key columns (--with-nth) don't count
    ((${#l} > cols)) && cols=${#l}
  done <<<"$input"
  ((cols = cols + 4, cols < 28 ? (cols = 28) : 0, cols > 64 ? (cols = 64) : 0))
  width=$((cols * 72 / 10 + 2 * pad + 2))
  place=$(jq -nr --argjson c "$cursor" --argjson m "$monitors" --argjson w "$width" '
    [$m[] | .scale as $s
      | (if .transform % 2 == 1 then [.height, .width] else [.width, .height] end | map(. / $s)) as [$mw, $mh]
      | select($c != null and .x <= $c.x and $c.x < .x + $mw and .y <= $c.y and $c.y < .y + $mh)
      | {name, x: ([($c.x - .x - $w / 2) | floor, $mw - $w - 4] | min | [., 4] | max)}][0]
    | if . == null then "" else "\(.name) \(.x)" end' 2>/dev/null)
  args=()
  if [[ -n $place ]]; then
    read -r output x <<<"$place"
    args=(--output "$output" --anchor top-left --x-margin "$x" --y-margin "$((bar + 4))")
  fi
  [[ -n $header ]] && args+=(--mesg "$header" --mesg-mode expand)
}

echo "$$ $id" >"$open"
[[ $(cat "$state" 2>/dev/null) == hide ]] || echo hover >"$state" # hide when the cursor leaves after
tmp=$(mktemp -d)
trap '[[ $(cut -d" " -f1 "$open" 2>/dev/null) == $$ ]] && rm -f "$open"; rm -rf "$tmp"' EXIT

if [[ -n $refresh ]]; then
  (
    new=$(sh -c "$refresh" 2>/dev/null) || exit 0
    [[ -n $new && $new != "$input" && $(cut -d" " -f1 "$open" 2>/dev/null) == "$$" ]] || exit 0
    printf '%s\n' "$new" >"$tmp/new.part" && mv "$tmp/new.part" "$tmp/new"
    for c in $(pgrep -P $$); do # fuzzel: reopen with the new list
      [[ $c == "$BASHPID" ]] || kill "$c" 2>/dev/null
    done
  ) &
fi

while :; do
  layout
  # fuzzel's errors go to stderr (fd 3); bash's "Terminated" when another menu
  # closes this one doesn't. --no-exit-on-keyboard-focus-loss: with Hyprland's
  # focus-follows-mouse, moving the mouse over a window took focus and closed
  # the menu; clicks outside close it instead (--click).
  { printf '%s\n' "$input" | ${WAYBAR_MENU_FUZZEL:-fuzzel} --dmenu --config /dev/null --namespace waybar-menu \
    --font 'JetBrainsMono Nerd Font:pixelsize=12' --line-height 28 --width "$cols" \
    --lines 14 --minimal-lines --horizontal-pad "$pad" --vertical-pad "$pad" --inner-pad 8 \
    --prompt '  ' --placeholder Search \
    --no-exit-on-keyboard-focus-loss \
    --background-color "000000$alpha" --text-color e0e0e0ff --message-color ffffffff \
    --prompt-color 888888ff --input-color ffffffff --placeholder-color 666666ff \
    --match-color ffffffff --selection-color ffffff1f --selection-text-color ffffffff \
    --selection-match-color ffffffff --counter-color 666666ff \
    --border-width 1 --border-radius "${radius:-0}" --selection-radius "${radius:-0}" \
    --border-color 333333ff "${args[@]}" "$@" >"$tmp/out" 2>&3; } 3>&2 2>/dev/null
  rc=$?
  if [[ -s $tmp/new ]]; then # the scan finished: same place, new list
    input=$(<"$tmp/new")
    rm -f "$tmp/new"
    continue
  fi
  cat "$tmp/out"
  exit "$rc"
done
