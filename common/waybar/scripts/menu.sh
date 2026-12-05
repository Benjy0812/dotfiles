#!/usr/bin/env bash
# Bar menus (Wi-Fi, Bluetooth, Tailscale): fuzzel --dmenu in the look of
# Omarchy's bar popups, opened right under the module that was clicked.
#   ... | menu.sh [--id ID] [--header TEXT] [fuzzel args]
#           entries on stdin, choice on stdout (as fuzzel). Closes any other
#           open menu first. --header is the panel's title row.
#   menu.sh --claim ID   a module script starts: close the open menu; fails when
#           that was ID's own menu, so a second click on a module only closes it.
#   menu.sh --click      any click (hypr.lua bind): close the open menu when the
#           click is outside it. On the bar, only when no module claimed it.
# The menu is centred on the cursor at click time, below the bar, on that
# monitor and kept on screen. While it is open the bar stays shown (peek.sh
# reads the pid in $XDG_RUNTIME_DIR/waybar-peek.menu).
# Test hooks: WAYBAR_MENU_CURSOR, WAYBAR_MENU_MONITORS, WAYBAR_MENU_LAYERS
# (hyprctl -j cursorpos / monitors / layers JSON), WAYBAR_MENU_FUZZEL (command
# run instead of fuzzel), WAYBAR_MENU_THEME (colors.toml).
set -uo pipefail
dir=$(dirname -- "$(readlink -f -- "$0")")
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
  if [[ -n ${!hook:-} ]]; then echo "${!hook}"; else hyprctl -j "$1" 2>/dev/null; fi
}
current() { # "pid id" of the open menu, if one is open
  local pid id
  read -r pid id 2>/dev/null <"$open" || return 1
  kill -0 "$pid" 2>/dev/null || return 1
  echo "$pid $id"
}
close() { # pid: stop its fuzzel and wait for the menu to end
  pkill -P "$1" 2>/dev/null
  for _ in {1..50}; do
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

id=menu header=""
[[ ${1:-} == --id ]] && { id=$2; shift 2; }
[[ ${1:-} == --header ]] && { header=$2; shift 2; }
input=$(cat)
cur=$(current) && close "${cur%% *}"

# Look: Omarchy's popups in the current Omarchy theme (falls back to the bar's
# black and grey): theme background, accent border and selected text, the
# selected row tinted with the foreground, 28 px rows, 14 px padding.
theme=${WAYBAR_MENU_THEME:-$HOME/.local/state/omarchy/current/theme/colors.toml}
color() { # key fallback
  local v
  v=$(sed -nE "s/^$1 *= *\"#([0-9a-fA-F]{6})\".*/\\1/p" "$theme" 2>/dev/null | head -n1)
  echo "${v:-$2}"
}
bg=$(color background 000000) fg=$(color foreground e0e0e0) accent=$(color accent ffffff)
dim=$(color dark_foreground 777777) bright=$(color bright_foreground ffffff)
# See-through (blurred by the waybar-menu layer rule in hypr.lua) when the bar
# is, following the background toggle in style.css.
alpha=ff
grep -qE '^\s*background: rgba' "$dir/../style.css" 2>/dev/null && alpha=d9
radius=$(hyprctl -j getoption decoration:rounding 2>/dev/null | jq -r '.int // 0' 2>/dev/null)

# Width: the longest entry or header, within reason. JetBrains Mono is 0.6 em
# wide, so 7.2 px a character at 12 px.
cols=${#header}
while IFS= read -r l; do ((${#l} > cols)) && cols=${#l}; done <<<"$input"
((cols = cols + 4, cols < 28 ? (cols = 28) : 0, cols > 64 ? (cols = 64) : 0))
pad=14
width=$((cols * 72 / 10 + 2 * pad + 2))

# Placement: the monitor under the cursor, the menu centred on the cursor.
place=$(jq -nr --argjson c "$(hypr cursorpos || echo null)" --argjson m "$(hypr monitors || echo '[]')" --argjson w "$width" '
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

echo "$$ $id" >"$open"
[[ $(cat "$state" 2>/dev/null) == hide ]] || echo hover >"$state" # hide when the cursor leaves after
trap '[[ $(cut -d" " -f1 "$open" 2>/dev/null) == $$ ]] && rm -f "$open"' EXIT

# fuzzel's errors go to stderr (fd 3); bash's "Terminated" when another menu
# closes this one doesn't.
{ printf '%s\n' "$input" | ${WAYBAR_MENU_FUZZEL:-fuzzel} --dmenu --config /dev/null --namespace waybar-menu \
  --font 'JetBrainsMono Nerd Font:pixelsize=12' --line-height 28 --width "$cols" \
  --lines 14 --minimal-lines --horizontal-pad "$pad" --vertical-pad "$pad" --inner-pad 8 \
  --prompt '  ' --placeholder Search \
  --background-color "$bg$alpha" --text-color "${fg}ff" --message-color "${bright}ff" \
  --prompt-color "${accent}ff" --input-color "${bright}ff" --placeholder-color "${dim}ff" \
  --match-color "${accent}ff" --selection-color "${fg}24" --selection-text-color "${accent}ff" \
  --selection-match-color "${accent}ff" --counter-color "${dim}ff" \
  --border-width 1 --border-radius "${radius:-0}" --selection-radius "${radius:-0}" \
  --border-color "${accent}ff" "${args[@]}" "$@" 2>&3; } 3>&2 2>/dev/null
