#!/bin/sh
# Fails if shell.json doesn't select benjy.bar.
id=$(jq -r '.bar.id // "omarchy.bar"' "$HOME/.config/omarchy/shell.json")
echo "bar.id: $id"
[ -e "$HOME/.local/state/omarchy/toggles/bar-off" ] && echo "bar-off: on (auto-hide)" || echo "bar-off: off"
[ "$id" = benjy.bar ] && echo OK || { echo "FAIL (want benjy.bar; run ../restore.sh)"; exit 1; }
