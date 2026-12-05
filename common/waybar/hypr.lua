-- Hyprland side of common/waybar: start Waybar and show it while either Super
-- key is held (and, through peek.sh watch, on hover and at the top edge).
-- Plain Hyprland Lua (no Omarchy helpers), so any Lua Hyprland config can
-- load it:
--   dofile(os.getenv("HOME") .. "/.config/waybar/hypr.lua")

-- Autostart, first so nothing below can keep the bar from starting. This file
-- re-runs on every `hyprctl reload`, so only start Waybar when it isn't
-- running. Waybar exits with 1 when style.css doesn't parse (a half-done edit
-- of the background toggle); then it restarts without the style, so the bar
-- still works, and says so.
hl.exec_cmd("command -v waybar >/dev/null && ! pgrep -x waybar >/dev/null && { waybar; [ $? -eq 1 ] || exit;"
  .. " notify-send -u critical Waybar 'style.css has an error; running without it. Run waybar in a terminal to see it.';"
  .. " exec waybar -s /dev/null; }")

local peek = os.getenv("HOME") .. "/.config/waybar/scripts/peek.sh"

-- Cursor watcher: keeps a peeked bar shown while the cursor is on it, and shows
-- the bar when the cursor rests on the top screen edge. A new one replaces the
-- one the previous reload started.
hl.exec_cmd(peek .. " watch >/dev/null 2>&1")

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

-- Super + left click drags windows (Omarchy binds it; this takes it over).
-- peek.sh watch turns it off while the cursor is on the shown bar, which only
-- shows while Super is held: otherwise Super + click on the bar drags the
-- window under it instead of reaching the bar. Global, so `hyprctl dispatch`
-- can reach it.
if hl.unbind then hl.unbind("SUPER + mouse:272") end
waybar_drag = hl.bind("SUPER + mouse:272", hl.dsp.window.drag(), { mouse = true, description = "Move window" })

-- Clicks close an open bar menu when they land outside it (scripts/menu.sh
-- decides). Non-consuming, so the click still reaches what is under it, and
-- only a click with a menu open starts a process.
local menu_open = (os.getenv("XDG_RUNTIME_DIR") or "/tmp") .. "/waybar-peek.menu"
local menu = os.getenv("HOME") .. "/.config/waybar/scripts/menu.sh"
for _, button in ipairs({ "mouse:272", "mouse:273" }) do
  hl.bind(button, function()
    local f = io.open(menu_open)
    if f then
      f:close()
      hl.exec_cmd(menu .. " --click")
    end
  end, { non_consuming = true, description = "Close a bar menu clicked outside" })
end

-- Blur behind the bar, seen only with the see-through background in
-- style.css. ignore_alpha 0 skips fully transparent pixels, so a hidden bar
-- (opacity 0) leaves no blurred strip behind.
hl.layer_rule({ match = { namespace = "^waybar$" }, blur = true, ignore_alpha = 0 })
-- The same behind the bar's menus (scripts/menu.sh opens fuzzel with this namespace).
hl.layer_rule({ match = { namespace = "^waybar-menu$" }, blur = true, ignore_alpha = 0 })
