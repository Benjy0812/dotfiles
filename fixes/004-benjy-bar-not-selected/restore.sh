#!/bin/sh
# Apply fix 004: make benjy.bar the active bar (shell.json bar.id).
set -e
[ -f "$HOME/.config/omarchy/plugins/benjy.bar/Bar.qml" ] \
    || { echo "benjy.bar not built; run: ./dotfiles.bash setup" >&2; exit 1; }
omarchy bar use benjy.bar
