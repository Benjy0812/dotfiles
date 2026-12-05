# Waybar

A standalone top bar for Hyprland: workspaces, clock, system tray, Tailscale,
Bluetooth and Wi-Fi. It needs no desktop shell; Omarchy is optional. It hides
itself and shows only while Super is held, while the cursor rests on the top
screen edge, and while the cursor is on it, so nothing stays lit on an OLED
screen.

## Dependencies

- `waybar`
- `fuzzel` (Wi-Fi, Bluetooth and Tailscale menus)
- `socat`, `jq` (workspace events, JSON)
- `networkmanager` (`nmcli`)
- `bluez-utils` (`bluetoothctl`)
- `libnotify` (`notify-send`)
- `tailscale` (optional; the module shows offline without it), `wl-copy` for its copy actions
- a Nerd Font (the style uses JetBrainsMono Nerd Font)

## Files

| File                    | Purpose                                                     |
| ----------------------- | ----------------------------------------------------------- |
| `config.jsonc`          | Modules and layout                                          |
| `style.css`             | Background toggle (black or blur), dimmed offline modules   |
| `hypr.lua`              | Hyprland side: Super peek binds, blur rule and autostart    |
| `scripts/peek.sh`       | `show` / `hide` on Super; `watch` for hover and top edge    |
| `scripts/workspaces.sh` | Workspace text from the Hyprland socket; `cycle N`          |
| `scripts/tailscale.sh`  | Tailscale status as JSON; `menu` and `toggle` on click      |
| `scripts/menu.sh`       | fuzzel styled like the bar, opened under the clicked module |
| `scripts/wifi.sh`       | fuzzel menu over `nmcli`                                    |
| `scripts/bluetooth.sh`  | fuzzel menu over `bluetoothctl`: power, scan, pair, join    |

The dotfiles link this directory to `~/.config/waybar/` on every profile.

## Loading it from Hyprland

Add one line to any Hyprland Lua config:

```lua
dofile(os.getenv("HOME") .. "/.config/waybar/hypr.lua")
```

It starts Waybar if it isn't running (safe on every `hyprctl reload`), binds
Super press and release to `peek.sh`, and starts `peek.sh watch` (each reload
replaces the previous one).

## Auto-hide

Waybar starts hidden (`start_hidden`) as an overlay that reserves no space.
Holding Super shows it; releasing hides it. `config.jsonc` maps SIGUSR1 to
`show` and SIGUSR2 to `hide` (instead of Waybar's default toggle and reload),
so a lost or repeated signal can't leave the bar stuck visible. `peek.sh`
keeps the latest request in `$XDG_RUNTIME_DIR/waybar-peek`, so a quick tap
whose release arrives before the show doesn't leave the bar up. If a key
release is lost, the bar hides itself after 5 s. It never shows over a
fullscreen window.

`peek.sh watch` looks at the cursor five times a second (`hyprctl cursorpos`):

- **Hover:** releasing Super (or the 5 s limit) with the cursor on the bar
  leaves it shown, so you can click its modules. It hides once the cursor
  leaves the bar.
- **Top edge:** resting the cursor on the top 2 px of a monitor for two checks
  in a row shows the bar; a cursor passing over the edge doesn't. It hides
  once the cursor leaves the bar.

## Background

The first rule in `style.css` is the toggle. Keep one `background` line active
and the other inside a comment:

```css
window#waybar {
  background: #000000; /* solid black */
  /* background: rgba(0, 0, 0, 0.5); */ /* blur */
```

For blur, comment out the black line and uncomment the blur line, then restart
Waybar: `pkill waybar; hyprctl reload` (SIGUSR2 hides the bar here instead of
reloading it). Both lines active is fine (the last one wins); neither leaves
the bar without a background. The blur itself is a Hyprland layer rule in
`hypr.lua`; it only shows through a see-through background, and
`ignore_alpha = 0` keeps a hidden bar from leaving a blurred strip.

The backgrounds live in `style.css` itself, not in imported files: the dotfiles
link one file at a time, so a new file only reaches `~/.config/waybar` after
`./dotfiles.bash link`, and Waybar exits when an `@import` is missing. Waybar
also exits on any CSS syntax error, such as a comment left half open. Then the
autostart in `hypr.lua` starts it again without `style.css` and sends a
notification, so the bar still shows (unstyled) until the error is fixed; run
`waybar` in a terminal to see the error.

## Menus

The Wi-Fi, Bluetooth and Tailscale menus all go through `scripts/menu.sh`:
fuzzel in dmenu mode, styled like the bar (JetBrainsMono, `#e0e0e0` on black,
a 1 px `#333333` border, square corners) and see-through with blur when
`style.css` uses the blur background (layer rule for the `waybar-menu`
namespace in `hypr.lua`). It ignores `~/.config/fuzzel`, so app launcher
themes don't change it. The menu opens just below the bar, centred on where
the cursor was at the click (`hyprctl cursorpos`), on that monitor and kept
on screen, and is as wide as its longest entry (24 to 60 characters). While a
menu is open the bar stays shown; it hides once the menu closes with the
cursor off the bar.

## Tailscale

Left click opens a fuzzel menu, like the Omarchy Tailscale widget the old bar
used: turn Tailscale on or off, pick or stop an exit node, or pick a machine
(online first) to copy its IP or MagicDNS name, or to send it files with
`omarchy-tailscale-send` when Omarchy is installed. Right click turns Tailscale
on or off. `tailscale up` needs the user as operator (`sudo tailscale set
--operator=$USER`); when the node needs a login, the browser opens the login
page. After a change the script refreshes the module with signal 8.

## Workspaces

Plain Hyprland shows the occupied workspace numbers with the active one in bold.
With workspace groups (names `g<group>-b<block>-<slot>`), the text gets a
`G<n>` prefix and shows the active group's slots. Click or scroll down for the
next group (or workspace), scroll up for the previous one.

## On Omarchy

Omarchy has its own bar. The omarchy profile setup (`dotfiles.bash`) hides it so
the two bars don't stack. Nothing in this directory calls Omarchy.
