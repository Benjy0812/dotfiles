// Based on Omarchy (MIT, © David Heinemeier Hansson); see THIRD_PARTY_LICENSES.
import QtQuick
import Quickshell.Io

// benjy.bar settings from bar.json next to this file (tracked in the dotfiles
// repo). Its top-level keys (layout, position, background, autoHideMonitors...)
// replace the same keys in shell.json's `bar` section, which Omarchy rewrites
// (bar settings, `omarchy refresh shell`, upgrades). shell.json still picks the
// bar (`bar.id`). A missing or broken bar.json changes nothing.
Item {
  id: root
  required property var bar
  property var config: ({})

  onConfigChanged: bar.applyBarConfig()

  function merge(base) {
    var out = {}, k
    for (k in base) out[k] = base[k]
    for (k in config) out[k] = config[k]
    return out
  }

  function parse(text) {
    try {
      var c = JSON.parse(text)
      if (c && typeof c === "object" && !Array.isArray(c)) return c
    } catch (e) { }
    console.warn("benjy.bar: bar.json is not a JSON object, using shell.json")
    return {}
  }

  FileView {
    path: root.bar.omarchyConfigDir + "/plugins/benjy.bar/bar.json"
    blockLoading: true
    watchChanges: true
    printErrors: false
    onLoaded: root.config = root.parse(text())
    onLoadFailed: root.config = {}
    onFileChanged: reload()
  }
}
