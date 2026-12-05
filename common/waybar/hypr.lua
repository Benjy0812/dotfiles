-- Hyprland side of common/waybar: start Waybar and show it only while either
-- Super key is held. Plain Hyprland Lua (no Omarchy helpers), so any Lua
-- Hyprland config can load it:
--   dofile(os.getenv("HOME") .. "/.config/waybar/hypr.lua")
local peek = os.getenv("HOME") .. "/.config/waybar/scripts/peek.sh"

-- Press: a bind that doesn't eat the key, so other Super binds still work.
for _, key in ipairs({ "Super_L", "Super_R" }) do
  hl.bind("SUPER + " .. key, hl.dsp.exec_cmd(peek .. " show"),
    { ignore_mods = true, non_consuming = true, description = "Show bar while held" })
end

-- Release: the raw key event fires before binds, so nothing can swallow it.
-- xkb keycodes 133/134 are Super_L/Super_R; state 0 is released.
hl.on("input.keyboard.key", function(keycode, _, state)
  if state == 0 and (keycode == 133 or keycode == 134) then
    hl.exec_cmd(peek .. " hide")
  end
end)

-- Blur behind the bar, seen only with the see-through background
-- (backgrounds/blur.css). ignore_alpha 0 skips fully transparent pixels, so a
-- hidden bar (opacity 0) leaves no blurred strip behind.
hl.layer_rule({ match = { namespace = "^waybar$" }, blur = true, ignore_alpha = 0 })

-- Autostart. This file re-runs on every `hyprctl reload`, so only start Waybar
-- when it isn't running.
hl.exec_cmd("command -v waybar >/dev/null && ! pgrep -x waybar >/dev/null && exec waybar")
