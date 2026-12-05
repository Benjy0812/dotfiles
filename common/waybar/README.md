# Waybar

A standalone top bar for Hyprland: workspaces, clock, system tray, Tailscale,
Bluetooth and Wi-Fi. It needs no desktop shell; Omarchy is optional. It hides
itself and shows only while Super is held, so nothing stays lit on an OLED
screen.

## Dependencies

- `waybar`
- `fuzzel` (Wi-Fi and Bluetooth menus)
- `socat`, `jq` (workspace events, JSON)
- `networkmanager` (`nmcli`)
- `bluez-utils` (`bluetoothctl`)
- `libnotify` (`notify-send`)
- `tailscale` (optional; the module shows offline without it)
- a Nerd Font (the style uses JetBrainsMono Nerd Font)

## Files

| File                    | Purpose                                                  |
| ----------------------- | -------------------------------------------------------- |
| `config.jsonc`          | Modules and layout                                       |
| `style.css`             | Black background, dimmed offline modules                 |
| `hypr.lua`              | Hyprland side: Super peek bindings and autostart         |
| `scripts/peek.sh`       | `show` / `hide`, tracks state so toggles never invert    |
| `scripts/workspaces.sh` | Workspace text from the Hyprland socket; `cycle N`       |
| `scripts/tailscale.sh`  | Tailscale status as JSON                                 |
| `scripts/wifi.sh`       | fuzzel menu over `nmcli`                                 |
| `scripts/bluetooth.sh`  | fuzzel menu over `bluetoothctl`: power, scan, pair, join |

The dotfiles link this directory to `~/.config/waybar/` on every profile.

## Loading it from Hyprland

Add one line to any Hyprland Lua config:

```lua
dofile(os.getenv("HOME") .. "/.config/waybar/hypr.lua")
```

It starts Waybar if it isn't running (safe on every `hyprctl reload`) and binds
Super press and release to `peek.sh`.

## Auto-hide

Waybar starts hidden (`start_hidden`) as an overlay that reserves no space.
Holding Super shows it; releasing hides it. Waybar's only control is SIGUSR1
(toggle), so `peek.sh` records the state in
`$XDG_RUNTIME_DIR/waybar-peek` and signals only on a real change. If a key
release is lost, the bar hides itself after 5 s. It never shows over a
fullscreen window.

## Workspaces

Plain Hyprland shows the occupied workspace numbers with the active one in bold.
With workspace groups (names `g<group>-b<block>-<slot>`), the text gets a
`G<n>` prefix and shows the active group's slots. Click or scroll down for the
next group (or workspace), scroll up for the previous one.

## On Omarchy

Omarchy has its own bar. The omarchy profile setup (`dotfiles.bash`) hides it so
the two bars don't stack. Nothing in this directory calls Omarchy.
