# Waybar

A standalone top bar for Hyprland and MangoWM: workspaces, clock, system tray, Tailscale,
Bluetooth and Wi-Fi. It needs no desktop shell; Omarchy is optional. It hides
itself and shows only while Super is held, while the cursor rests on the top
screen edge, and while the cursor is on it, so nothing stays lit on an OLED
screen.

## Dependencies

- `waybar`
- `hyprctl` (Hyprland) or `mmsg` (MangoWM), which come with the compositor
- `fuzzel` (Wi-Fi, Bluetooth and Tailscale menus)
- `socat`, `jq` (workspace events, JSON)
- `networkmanager` (`nmcli`)
- `bluez-utils` (`bluetoothctl`)
- `libpulse` (`pactl`) and `wireplumber` (`wpctl`) on PipeWire (volume)
- `libnotify` (`notify-send`)
- `tailscale` (optional; the module shows offline without it), `wl-copy` for its copy actions
- a Nerd Font (the style uses JetBrainsMono Nerd Font)

## Files

| File                    | Purpose                                                      |
| ----------------------- | ------------------------------------------------------------ |
| `config.jsonc`          | Modules and layout                                           |
| `style.css`             | Background toggle (black or blur), dimmed offline modules    |
| `hypr.lua`              | Hyprland side: Super peek binds, blur rule and autostart     |
| `scripts/wm.sh`         | The compositor: `hyprctl`, or `mmsg` in the same shape       |
| `scripts/peek.sh`       | `show` / `hide` on Super; `watch` for hover and top edge     |
| `scripts/workspaces.sh` | Group label and workspace numbers; groups popup              |
| `scripts/tailscale.sh`  | Tailscale status and bar icon; `menu` and `toggle` on click  |
| `scripts/volume.sh`     | Output volume; `menu`, `toggle`, `up` / `down`; audio popup  |
| `scripts/menu.sh`       | Omarchy-style fuzzel menus under the clicked module; closing |
| `icons/tailscale-*`     | The Tailscale mark (3x3 dots), on and off; SVG source + PNG  |
| `popup/shell.qml`       | Quickshell Tailscale, Wi-Fi, Bluetooth, audio, groups popups |
| `scripts/wifi.sh`       | fuzzel menu over `nmcli`                                     |
| `scripts/bluetooth.sh`  | fuzzel menu over `bluetoothctl`: power, pair, join           |

The dotfiles link this directory to `~/.config/waybar/` on every profile.

## Loading it from Hyprland

Add one line to any Hyprland Lua config:

```lua
dofile(os.getenv("HOME") .. "/.config/waybar/hypr.lua")
```

It starts Waybar if it isn't running (safe on every `hyprctl reload`), binds
Super press and release to `peek.sh`, and starts `peek.sh watch` (each reload
replaces the previous one).

## On MangoWM

`profiles/nixos/mango/` starts it (`scripts/autostart.sh`) and binds Super
(`conf.d/bind.conf`). `scripts/wm.sh` turns `mmsg` answers into `hyprctl`'s JSON,
so the other scripts work on both. What differs:

- The numbers are the monitor's tags 1-9; there are no groups, so no `G1` label.
- MangoWM reports the release of Super only when nothing else was pressed or
  clicked meanwhile. After `Super+F`, say, the bar hides itself within 3 s.
- A click outside a popup closes it but does not reach the window below: a clear
  window catches it. A fuzzel menu closes on Esc or its own module.

## Auto-hide

Waybar starts hidden (`start_hidden`) as an overlay that reserves no space.
Holding Super shows it; releasing hides it. `config.jsonc` maps SIGUSR1 to
`show` and SIGUSR2 to `hide` (instead of Waybar's default toggle and reload),
so a lost or repeated signal can't leave the bar stuck visible. `peek.sh`
keeps the latest request in `$XDG_RUNTIME_DIR/waybar-peek`, so a quick tap
whose release arrives before the show doesn't leave the bar up. If a key
release is lost, the bar hides itself after 5 s. It never shows over a
fullscreen window or a game (a window with the `game` tag), since many games
run borderless and pin a hidden cursor to the top edge when looking up.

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

## Popups (Tailscale, Wi-Fi, Bluetooth, audio)

With Quickshell installed (`qs`, as on Omarchy), the Tailscale, Wi-Fi and Bluetooth
icons open `popup/shell.qml` instead of a fuzzel menu: Omarchy's Tailscale, network and
Bluetooth panels rebuilt in the bar's colours. fuzzel can't draw what those
panels need (section headers, switches, rows that aren't choices, buttons
inside a row), so it stays as the fallback without Quickshell.

- **Tailscale:** this machine with its IP and tailnet and an on/off switch;
  Connections (accounts, click to switch); Exit nodes (None, tailnet nodes,
  Mullvad regions); Machines with a count and, past 6, a search field. Click a
  machine to copy its IP; its buttons copy the MagicDNS name or send files.
- **Wi-Fi:** the connection in use (Wi-Fi or Ethernet) with an on/off switch
  for the radio, IP address, gateway and signal and band; then the networks
  in range, marked Connected or Saved. Click to connect or disconnect; a
  secured new network asks for its password in the row; saved ones can be
  forgotten. It shows what is known at once and scans in the background,
  updating in place.
- **Bluetooth:** power switch and the number connected; then Connected,
  Paired and Available devices, each with a type icon and battery when the
  device reports one. Click to connect, disconnect, or pair (and trust and
  connect) a new device; paired ones can be forgotten. It shows known devices
  at once and scans in the background, updating in place. Unnamed devices go
  last.
- **Audio** (the volume icon; Omarchy's audio panel): the output icon, a
  level name (Murmur, Steady groove, ...) and a switch that mutes everything
  (output and input) or unmutes it; Output with its slider and the output
  devices (click one to make it the default); Input the same for
  microphones; Apps, a slider per playing stream (to 150%) and a mute button.
  Drag a slider, or click it and use Left / Right: 5% steps, snapping to the
  next multiple of 5 (46 → 50, 57 → 55); the slider keeps focus when the
  list refreshes. Holding a key or dragging moves the knob at once and
  writes the volume at most every 50 ms; rows update in place. Right click mutes. `popup/tests/tst_volume_slider.qml`
  tests the keys (`./tests.bash`, when `qmltestrunner` is installed).
  The scroll wheel never moves a slider, it only scrolls the popup. It
  updates as soon as PipeWire changes (`pactl subscribe`). Left out from
  Omarchy's panel: the level meters, EasyEffects and speaker-tuning
  handling (the slider sets the default output itself), naming streams after
  their media player, and its j/k keyboard cursor (Tab moves between
  sliders instead).
- Data and actions come from `tailscale.sh panel`, `wifi.sh panel`,
  `bluetooth.sh panel` and `volume.sh panel` (JSON),
  so the QML holds no logic of its own. Placement, one menu at a time, closing
  on an outside click and keeping the bar shown work as for the menus below
  (`menu.sh --popup`).

## Menus

The Wi-Fi, Bluetooth and Tailscale menus all go through `scripts/menu.sh`:
fuzzel in dmenu mode, in the look of Omarchy's bar popups.

- **Look:** the bar's own colours: black (40% see-through with blur when
  `style.css` uses the blur background; layer rule for the `waybar-menu`
  namespace in `hypr.lua`), `#e0e0e0` text, grey for the prompt, placeholder
  and the 1 px border, white for the selected row (tinted) and typed text. The
  layout follows Omarchy's popups: 28 px rows, 14 px padding, a 12 px font, a
  header row (icon, title and state, such as `Wi-Fi · <network>`) and a search
  field. Corners follow Hyprland's `decoration:rounding`. It ignores
  `~/.config/fuzzel`.
- **Opening at once:** Wi-Fi and Bluetooth show what is already known (the
  last scan's networks, paired devices) with a `Scanning…` row, and scan in
  the background (`--scan`, through `menu.sh --refresh`). When the scan finds
  something new, the menu reopens with it in the same place; fuzzel can't
  update its list in place, so search text typed during the scan is lost.
  Entries carry a hidden key (`--with-nth`/`--accept-nth`), so a choice means
  the same network or device whichever list it came from.
- **Placement:** just below the bar, centred on where the cursor was at the
  click (`hyprctl cursorpos`), on that monitor and kept on screen, as wide as
  its longest entry (28 to 64 characters).
- **Closing:** a click outside the menu closes it (a non-consuming click bind
  in `hypr.lua` runs `menu.sh --click`, only while a menu is open). Clicking
  another module closes the open menu and opens that module's; clicking the
  same module again only closes it (`menu.sh --claim`), also during a scan,
  which then stops. Esc closes it too.
- **The bar** stays shown while a menu is open, and hides once the menu
  closes with the cursor off the bar.

## Tailscale

Left click opens a fuzzel menu, like the Omarchy Tailscale widget the old bar
used: turn Tailscale on or off, pick or stop an exit node, or pick a machine
(online first) to copy its IP or MagicDNS name, or to send it files with
`omarchy-tailscale-send` when Omarchy is installed. Right click turns Tailscale
on or off. `tailscale up` needs the user as operator (`sudo tailscale set
--operator=$USER`); when the node needs a login, the browser opens the login
page. After a change the script refreshes the module with signal 8.

## Workspaces

On the left: the bar's monitor's current group (`G1`-`G3`), then that group's
workspaces 1-10. The active workspace is white and underlined, ones with
windows are light grey, empty ones dark grey. Click a number to go there.

- Left click or scroll down on the group label: next group (same slot); scroll
  up: previous group. Without groups, plain next / previous workspace.
- Right click on the label: a popup listing the groups with their workspaces
  and window counts; click one to switch. Same behaviour as the other menus
  (fuzzel without Quickshell).

Groups come from the `benjy.workspaces` Omarchy plugin (`o.groups`): workspaces
named `g<group>-b<block>-<slot>` are groups 2 and 3, numbered ones group 1.
Each number is its own module (`custom/ws1`-`ws10`), because Waybar can't
click parts of one module: the label's script writes the slots to
`$XDG_RUNTIME_DIR/waybar-ws.<output>` and refreshes them with signal 9.

## On Omarchy

Omarchy has its own bar. The omarchy profile setup (`dotfiles.bash`) hides it so
the two bars don't stack. Nothing in this directory calls Omarchy.
