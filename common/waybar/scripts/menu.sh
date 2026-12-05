#!/usr/bin/env bash
# Bar menus (Wi-Fi, Bluetooth, Tailscale): fuzzel --dmenu styled like the bar and
# opened right under the module that was clicked.
#   ... | menu.sh [fuzzel args]   entries on stdin, choice on stdout (as fuzzel)
# The clicked module is where the cursor is at click time: the menu is centred
# on it, just below the bar, on that monitor, and kept on screen. While the menu
# is open the bar stays shown (peek.sh sees $XDG_RUNTIME_DIR/waybar-peek.menu).
# Test hooks: WAYBAR_MENU_CURSOR and WAYBAR_MENU_MONITORS (hyprctl -j cursorpos /
# monitors JSON), WAYBAR_MENU_FUZZEL (command run instead of fuzzel).
set -uo pipefail
dir=$(dirname -- "$(readlink -f -- "$0")")
state=${XDG_RUNTIME_DIR:-/tmp}/waybar-peek
bar=26     # "height" in config.jsonc
char=8     # width of one character of the font below, in pixels
pad=14     # horizontal padding
lines=14   # most entries shown before the list scrolls

input=$(cat)
# Width: the longest entry (or the prompt), within reason.
cols=0
while IFS= read -r l; do ((${#l} > cols)) && cols=${#l}; done <<<"$input"
((cols = cols + 4, cols < 24 ? (cols = 24) : 0, cols > 60 ? (cols = 60) : 0))
width=$((cols * char + 2 * pad + 2))

# Placement: the monitor under the cursor, the menu centred on the cursor.
place=$(jq -nr --argjson c "${WAYBAR_MENU_CURSOR:-$(hyprctl -j cursorpos 2>/dev/null || echo null)}" \
  --argjson m "${WAYBAR_MENU_MONITORS:-$(hyprctl -j monitors 2>/dev/null || echo '[]')}" --argjson w "$width" '
  [$m[] | .scale as $s
    | (if .transform % 2 == 1 then [.height, .width] else [.width, .height] end | map(. / $s)) as [$mw, $mh]
    | select($c != null and .x <= $c.x and $c.x < .x + $mw and .y <= $c.y and $c.y < .y + $mh)
    | {name, x: ([($c.x - .x - $w / 2) | floor, $mw - $w - 4] | min | [., 4] | max)}][0]
  | if . == null then "" else "\(.name) \(.x)" end' 2>/dev/null)
args=()
if [[ -n $place ]]; then
  read -r output x <<<"$place"
  args=(--output "$output" --anchor top-left --x-margin "$x" --y-margin "$((bar + 2))")
fi

# Colours follow the background toggle in style.css: see-through (blurred by the
# layer rule in hypr.lua) or solid black.
bg=000000ff
grep -qE '^\s*background: rgba' "$dir/../style.css" 2>/dev/null && bg=000000b3

echo $$ >"$state.menu"
[[ $(cat "$state" 2>/dev/null) == hide ]] || echo hover >"$state" # hide when the cursor leaves after
trap 'rm -f "$state.menu"' EXIT

printf '%s\n' "$input" | ${WAYBAR_MENU_FUZZEL:-fuzzel} --dmenu --config /dev/null --namespace waybar-menu \
  --font 'JetBrainsMono Nerd Font:pixelsize=13' --line-height 22 --width "$cols" \
  --lines "$lines" --minimal-lines --horizontal-pad "$pad" --vertical-pad 8 --inner-pad 6 \
  --background-color "$bg" --text-color e0e0e0ff --prompt-color 888888ff --input-color e0e0e0ff \
  --placeholder-color 666666ff --match-color ffffffff --selection-color 333333ff \
  --selection-text-color ffffffff --selection-match-color ffffffff --counter-color 666666ff \
  --border-width 1 --border-radius 0 --border-color 333333ff "${args[@]}" "$@"
