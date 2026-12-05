# 004 — Custom bar (benjy.bar) gone after reboot

> **Superseded:** Waybar ([common/waybar](../../common/waybar/README.md))
> replaced `benjy.bar`. `./dotfiles.bash setup` no longer selects `benjy.bar`;
> it hides Omarchy's bar (`omarchy bar reset` + `omarchy toggle bar on`).
> `benjy.bar` is still built for rollback. The rest of this page is history.

**Status:** superseded (was: applied and verified)
**Date:** 2026-12-03
**Affects:** Omarchy 4.6.0rc3 shell (Quickshell), the `benjy.bar` plugin

## Symptom

After a reboot the custom bar was gone: no bar at all.

## Root cause

Two things together:

- `~/.config/omarchy/shell.json` had `"bar": { "id": "omarchy.bar" }`, so the
  shell loaded the stock bar. `./dotfiles.bash setup` builds the `benjy.bar`
  files but never selected it, and no `shell.json` backup had ever selected it.
  What last wrote `omarchy.bar` is unknown. Picking the stock bar in bar
  settings, or `omarchy bar reset`, does it.
- `~/.local/state/omarchy/toggles/bar-off` was set. On the stock bar that flag
  hides the bar completely. On `benjy.bar` it means auto-hide (peek with Super).

## Fix

- `./restore.sh` runs `omarchy bar use benjy.bar`, which writes
  `bar.id = "benjy.bar"` to `shell.json`. The setting survives
  `omarchy restart shell`, `hyprctl reload` and the post-boot hooks.
- `dotfiles.bash` `omarchy_setup` now runs the same command after `bar_update`,
  so a fresh `setup` selects the bar. `tests.bash` checks this:
  "setup makes benjy.bar the active bar".

`shell.json` is per machine and is not tracked here (see `CLAUDE.md`), so there
is no `files/` snapshot.

## Check / undo

- `verify/check.sh`: fails if `bar.id` isn't `benjy.bar`
- `revert.sh`: back to the stock bar (`omarchy bar reset`)
