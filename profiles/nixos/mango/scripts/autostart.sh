#!/usr/bin/env bash
# Autostart applications for MangoWM

# Start the noctalia-shell application in the background, suppressing output
# Noctalia also handles the wallpaper.
noctalia >/dev/null 2>&1 &

# Waybar (common/waybar) is the bar, so hide Noctalia's once it answers.
for _ in {1..50}; do
  noctalia msg bar-hide >/dev/null 2>&1 && break
  sleep 0.2
done &

# It starts hidden: Super (conf.d/bind.conf), or the cursor on the top edge
# (peek.sh watch), shows it.
waybar >/dev/null 2>&1 &
~/.config/waybar/scripts/peek.sh watch >/dev/null 2>&1 &
