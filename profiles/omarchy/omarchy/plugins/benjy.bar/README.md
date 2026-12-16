# benjy.bar

Clone of Omarchy's `omarchy.bar` that auto-hides for OLED care. The bar overlays
windows while it peeks, so nothing resizes.

Based on Omarchy (MIT, © David Heinemeier Hansson); see
[THIRD_PARTY_LICENSES](../../../../../THIRD_PARTY_LICENSES).

- **Auto-hide on/off:** `SUPER+SHIFT+SPACE` (`omarchy toggle bar`). The `bar-off`
  flag on means auto-hide; off means a normal, always-visible bar.
- **Peek:** hold Super, rest the cursor on the top edge, or switch workspace.
  It hides when Super is released (or 5 s into a hold, in case the release is
  lost), 1.5 s after the cursor leaves the bar, and never while a bar panel is
  open. Peeks are off over fullscreen windows.
- **Settings** in [`bar.json`](bar.json) (tracked; linked into
  `~/.config/omarchy/plugins/benjy.bar/`): layout, position, background and
  `autoHideMonitors`. Its keys win over the `bar` section of `shell.json`, which
  Omarchy rewrites, so the bar settings UI no longer changes those keys: edit
  `bar.json` instead (picked up live). `shell.json` still selects the bar
  (`bar.id`); the `post-boot` and `post-update` hooks in `omarchy/hooks/` select
  `benjy.bar` again if Omarchy reset it.

  `autoHideMonitors`: `"focused"` (default) peeks only the focused monitor (hover: the one under
  the cursor); `"all"` peeks every monitor.

The repo keeps only our files and the edits to Omarchy's `Bar.qml`
(`bar.patch`). `./dotfiles.bash setup` (or `bar-update`) builds the rest from
the stock bar into `~/.config/omarchy/plugins/benjy.bar/` as real files.

| File               | What                                                                  |
| ------------------ | --------------------------------------------------------------------- |
| `AutoHide.qml`     | Peek logic: Super shortcuts, cursor polling, workspace flash          |
| `BarFile.qml`      | Reads `bar.json` and lays it over the `shell.json` bar settings       |
| `bar.json`         | The bar's settings (layout, position, background, `autoHideMonitors`) |
| `AutoHideModel.js` | Pure show/hide decisions; `node test_autohide.js` tests them          |
| `bar.lua`          | Super hold bind, loaded from `hypr/custom.lua`                        |
| `bar.patch`        | The `benjy` edits to Omarchy's `Bar.qml` (auto-hide, `bar.json`)      |
| `manifest.json`    | Plugin id `benjy.bar`, cloned from `omarchy.bar`                      |

## After an Omarchy update

Run `./dotfiles.bash bar-update`. It copies the new stock bar and applies
`bar.patch`; if Omarchy changed the patched lines it stops and leaves the live
bar as it was. Then redo the lines marked `benjy` in the live `Bar.qml` on a
fresh copy of `/usr/share/omarchy/shell/plugins/bar/Bar.qml` and run
`./dotfiles.bash bar-save` to write the new `bar.patch`.

Editing the bar: change the live `Bar.qml`, then `bar-save`; `bar-update`
overwrites unsaved edits.
