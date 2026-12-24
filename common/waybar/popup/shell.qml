// Based on Omarchy (MIT, © David Heinemeier Hansson); see THIRD_PARTY_LICENSES.
// Bar popups for Waybar: the Tailscale, Wi-Fi and Bluetooth panels of Omarchy's
// bar (plugins/panels/tailscale, network, bluetooth), rebuilt in plain QtQuick
// in the bar's own colours, Omarchy's audio panel (plugins/panels/audio) and the
// workspace groups list. scripts/menu.sh --popup starts one per click:
//   qs -p ~/.config/waybar/popup   with WAYBAR_POPUP=tailscale|wifi|bluetooth|volume|workspaces and
//   WAYBAR_POPUP_OUTPUT / _X / _Y (placement), _SCRIPTS (scripts dir), _ALPHA.
// Data and actions go through scripts/tailscale.sh, wifi.sh, bluetooth.sh, volume.sh and workspaces.sh
// (`panel` prints JSON). Esc or a click outside (menu.sh --click, or _CATCH) closes it.
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland

ShellRoot {
  id: shell

  readonly property string kind: Quickshell.env("WAYBAR_POPUP") || "tailscale"
  readonly property string scripts: Quickshell.env("WAYBAR_POPUP_SCRIPTS") || ""
  readonly property string script: scripts + "/" + (kind === "tailscale" ? "tailscale.sh" : kind + ".sh")

  // The bar's palette (style.css): black, #e0e0e0, greys, white.
  readonly property color bg: Qt.rgba(0, 0, 0, Number(Quickshell.env("WAYBAR_POPUP_ALPHA") || "1"))
  readonly property color fg: "#e0e0e0"
  readonly property color dim: "#888888"
  readonly property color faint: "#767676" // 4.5:1 on black
  readonly property color strong: "#ffffff"
  readonly property color inverse: "#000000"
  readonly property color line: Qt.rgba(1, 1, 1, 0.08)
  readonly property color hover: Qt.rgba(1, 1, 1, 0.08)
  readonly property color selected: Qt.rgba(1, 1, 1, 0.12) // the menus' selection (fuzzel ffffff1f)
  readonly property string font: "JetBrainsMono Nerd Font"
  readonly property int pad: 16 // popup side margin; vertical rhythm is 4, 8, 12, 16

  property var data: ({})
  property bool loaded: false
  property bool scanning: false
  property string busy: ""      // the row whose action is running
  property string failure: ""   // its error
  property string passwordFor: "" // Wi-Fi row asking for a password
  property string query: ""
  property bool adjusting: false  // a volume slider is being moved: no refresh under it
  property var pending: null      // the latest slider value, waiting for the writer
  property string focusKey: ""    // the slider with keyboard focus, kept across refreshes
  onAdjustingChanged: if (!adjusting) refresh.restart()

  // A slider value (VolumeSlider throttles them to one per 50 ms): one write at
  // a time, in order; one that comes in meanwhile waits, replaced by any newer.
  function set(args) {
    if (writer.running) { pending = args; return }
    writer.command = [script].concat(args)
    writer.running = true
  }

  function run(args) { // an action, then fresh data
    actionProc.command = [script].concat(args)
    actionProc.running = true
  }
  function copy(text) { Quickshell.execDetached(["sh", "-c", "printf %s \"$1\" | wl-copy", "sh", text]) }

  Process {
    id: dataProc
    command: [shell.script, "panel"]
    running: true
    stdout: StdioCollector {
      onStreamFinished: {
        try { shell.data = JSON.parse(text); shell.loaded = true } catch (e) {}
        // Wi-Fi and Bluetooth: show what is known at once, then scan once and
        // update in place.
        if ((shell.kind === "wifi" || shell.kind === "bluetooth") && !scanProc.ran) { scanProc.ran = true; scanProc.running = true }
      }
    }
  }
  Process {
    id: scanProc
    property bool ran: false
    command: [shell.script, "panel", "--scan"]
    onRunningChanged: shell.scanning = running
    stdout: StdioCollector {
      onStreamFinished: { try { shell.data = JSON.parse(text) } catch (e) {} }
    }
  }
  Process {
    id: actionProc
    stdout: StdioCollector { id: actionOut }
    onExited: function(code) {
      shell.failure = code === 0 ? "" : (actionOut.text.trim() || "Failed")
      if (code === 0) { shell.busy = ""; shell.passwordFor = "" }
      dataProc.running = true
    }
  }
  // Volume: slider writes, and a refresh on every PipeWire change (not while
  // a slider is being moved: what comes back then is older than the slider).
  Process {
    id: writer
    onExited: if (shell.pending) { var a = shell.pending; shell.pending = null; shell.set(a) }
  }
  Process {
    running: shell.kind === "volume"
    command: ["setpriv", "--pdeathsig", "TERM", "pactl", "subscribe"] // exits with the popup, however it ends
    stdout: SplitParser { onRead: if (!shell.adjusting) refresh.restart() }
  }
  Timer { id: refresh; interval: 30; onTriggered: if (!dataProc.running) dataProc.running = true }
  Timer { interval: 5000; repeat: true; running: true; onTriggered: if (!dataProc.running && !actionProc.running) dataProc.running = true }

  // MangoWM can't report a click outside the popup, so _CATCH (the bar's height)
  // puts a clear window over every screen, below the bar and the popup, that
  // closes it. The bar stays clickable: its modules close the popup themselves.
  Variants {
    model: Quickshell.env("WAYBAR_POPUP_CATCH") ? Quickshell.screens : []
    PanelWindow {
      required property var modelData
      screen: modelData
      anchors { top: true; bottom: true; left: true; right: true }
      margins { top: Number(Quickshell.env("WAYBAR_POPUP_CATCH")) }
      exclusionMode: ExclusionMode.Ignore
      WlrLayershell.layer: WlrLayer.Top
      WlrLayershell.namespace: "waybar-catch"
      color: "transparent"
      MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; onPressed: Qt.quit() }
    }
  }

  PanelWindow {
    id: win
    screen: {
      var want = Quickshell.env("WAYBAR_POPUP_OUTPUT")
      for (var i = 0; i < Quickshell.screens.length; i++)
        if (Quickshell.screens[i].name === want) return Quickshell.screens[i]
      return Quickshell.screens[0]
    }
    anchors { top: true; left: true }
    margins { left: Number(Quickshell.env("WAYBAR_POPUP_X") || "4"); top: Number(Quickshell.env("WAYBAR_POPUP_Y") || "30") }
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "waybar-menu"
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.OnDemand
    color: "transparent"
    implicitWidth: 360
    implicitHeight: Math.min(body.implicitHeight + 2, 720)

    Rectangle {
      anchors.fill: parent
      color: shell.bg
      border.color: shell.line
      border.width: 1

      Flickable {
        anchors.fill: parent
        anchors.margins: 1
        contentHeight: body.implicitHeight
        clip: true
        focus: true
        Keys.onEscapePressed: Qt.quit()

        ColumnLayout {
          id: body
          width: parent.width
          spacing: 0
          Loader {
            Layout.fillWidth: true
            sourceComponent: shell.kind === "wifi" ? wifiPanel : shell.kind === "bluetooth" ? bluetoothPanel
              : shell.kind === "workspaces" ? workspacesPanel : shell.kind === "volume" ? volumePanel : tailscalePanel
          }
        }
      }
    }
  }

  // ---------------------------------------------------------------- pieces

  component Label: Text {
    color: shell.fg
    font.family: shell.font
    font.pixelSize: 12
    textFormat: Text.PlainText
    elide: Text.ElideRight
  }

  // Omarchy's PanelSectionHeader: small grey sentence case.
  component Section: Label {
    Layout.fillWidth: true
    Layout.leftMargin: shell.pad
    Layout.topMargin: 12
    Layout.bottomMargin: 8
    color: shell.dim
    font.pixelSize: 11
  }

  component Separator: Rectangle {
    Layout.fillWidth: true
    Layout.topMargin: 4
    implicitHeight: 1
    color: shell.line
  }

  // Omarchy's ToggleSwitch, square like the bar.
  component Switch: Rectangle {
    id: sw
    property bool checked: false
    signal toggled()
    implicitWidth: 40
    implicitHeight: 20
    color: checked ? shell.fg : "transparent"
    border.color: checked ? shell.fg : shell.dim
    border.width: 1
    Rectangle {
      width: 14; height: 14
      y: 3
      x: sw.checked ? sw.width - width - 3 : 3
      color: sw.checked ? shell.inverse : shell.dim
      Behavior on x { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
    }
    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: sw.toggled() }
  }

  // Omarchy's PanelHero: big icon, title, grey meta line, controls on the right.
  component Hero: RowLayout {
    property string icon
    property bool mark: false // the Tailscale mark instead of icon
    property bool markOn: true
    property string title
    property string meta
    default property alias trailing: right.data
    Layout.fillWidth: true
    Layout.margins: shell.pad
    spacing: 12
    Label { visible: !parent.mark; text: parent.icon; font.pixelSize: 24 }
    TailscaleMark { visible: parent.mark; on: parent.markOn; size: 24 }
    ColumnLayout {
      Layout.fillWidth: true
      spacing: 2
      Label { Layout.fillWidth: true; text: parent.parent.title; font.pixelSize: 15; color: shell.strong }
      Label { Layout.fillWidth: true; text: parent.parent.meta; color: shell.dim; font.pixelSize: 11 }
    }
    RowLayout { id: right; spacing: 8 }
  }

  // The Tailscale mark as Omarchy draws it (TailscaleIcon.qml): a 3x3 dot grid,
  // the middle row and bottom middle full, the rest faded; grey when off.
  component TailscaleMark: Item {
    id: tm
    property real size: 24
    property bool on: true
    implicitWidth: size
    implicitHeight: size
    Repeater {
      model: 9
      Rectangle {
        required property int index
        readonly property int col: index % 3
        readonly property int row: Math.floor(index / 3)
        width: tm.size * 0.24; height: width; radius: width / 2
        x: col * (tm.size - width) / 2
        y: row * (tm.size - width) / 2
        color: tm.on ? shell.fg : shell.faint
        opacity: row === 1 || (row === 2 && col === 1) ? 1 : 0.24
      }
    }
  }

  // A volume slider (VolumeSlider.qml) in the popup's layout and colours.
  component Level: VolumeSlider {
    Layout.fillWidth: true
    Layout.leftMargin: shell.pad
    Layout.rightMargin: shell.pad
    line: shell.line
    fg: shell.fg
    dim: shell.dim
    strong: shell.strong
    focusKey: shell.focusKey
    onFocused: function(k) { shell.focusKey = k }
    onAdjustingChanged: shell.adjusting = adjusting
  }

  // A list row: icon, text, grey detail, optional trailing buttons.
  component Row: Rectangle {
    id: row
    property string icon
    property string text
    property string detail
    property bool active: false
    property bool dimmed: false
    property bool selected: false // tinted like a selected menu entry
    default property alias trailing: tail.data
    signal clicked()
    Layout.fillWidth: true
    Layout.leftMargin: 8
    Layout.rightMargin: 8
    implicitHeight: 32
    color: selected ? shell.selected : mouse.containsMouse ? shell.hover : "transparent"
    MouseArea { id: mouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: row.clicked() }
    RowLayout {
      anchors.fill: parent
      anchors.leftMargin: 10
      anchors.rightMargin: 6
      spacing: 10
      Label { text: row.icon; color: row.dimmed ? shell.faint : shell.fg; Layout.preferredWidth: 14 }
      Label {
        Layout.fillWidth: true
        text: row.text
        color: row.active ? shell.strong : (row.dimmed ? shell.faint : shell.fg)
      }
      Label { text: row.detail; color: shell.dim; font.pixelSize: 11 }
      RowLayout { id: tail; spacing: 2 }
    }
  }

  // A small glyph button inside a row (copy, send, forget).
  component Glyph: Label {
    id: g
    property string tip
    signal clicked()
    color: gm.containsMouse ? shell.strong : shell.dim
    leftPadding: 5; rightPadding: 5
    MouseArea { id: gm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: g.clicked() }
  }

  component Search: Rectangle {
    property alias placeholder: ph.text
    Layout.fillWidth: true
    Layout.leftMargin: shell.pad
    Layout.rightMargin: shell.pad
    Layout.bottomMargin: 8
    implicitHeight: 32
    color: "transparent"
    border.color: input.activeFocus ? shell.dim : shell.line
    border.width: 1
    Label { x: 10; anchors.verticalCenter: parent.verticalCenter; text: "\uf002"; color: shell.dim }
    TextInput {
      id: input
      x: 30; width: parent.width - 40
      anchors.verticalCenter: parent.verticalCenter
      color: shell.strong; font.family: shell.font; font.pixelSize: 12
      text: shell.query
      onTextChanged: shell.query = text
      Keys.onEscapePressed: Qt.quit()
    }
    Label { id: ph; x: 30; anchors.verticalCenter: parent.verticalCenter; color: shell.faint; visible: input.text === "" }
  }

  component Note: Label {
    Layout.fillWidth: true
    Layout.leftMargin: shell.pad
    Layout.rightMargin: shell.pad
    Layout.bottomMargin: 8
    color: shell.dim
    wrapMode: Text.WordWrap
  }

  // ------------------------------------------------------------- Tailscale

  Component {
    id: tailscalePanel
    ColumnLayout {
      spacing: 0
      readonly property var d: shell.data
      readonly property bool on: d.state === "Running"
      readonly property var peers: (d.peers || []).filter(function(p) {
        var q = shell.query.toLowerCase()
        return q === "" || p.name.toLowerCase().indexOf(q) >= 0 || p.ip.indexOf(q) >= 0 || p.os.toLowerCase().indexOf(q) >= 0
      })

      Hero {
        mark: true
        markOn: on
        title: d.self ? d.self.name : "Tailscale"
        meta: !shell.loaded ? "Loading"
          : on ? "Connected · " + (d.self.ip || "") + (d.tailnet ? " · " + d.tailnet : "")
          : d.state === "NeedsLogin" ? "Needs login" : "Off"
        Switch { checked: on; onToggled: shell.run(["toggle"]) }
      }
      Note {
        visible: shell.loaded && !d.operator
        text: "Turning Tailscale on and off needs you as its operator: sudo tailscale set --operator=$USER"
      }

      Separator { visible: (d.accounts || []).length > 0 }
      Section { visible: (d.accounts || []).length > 0; text: "Connections" }
      Repeater {
        model: d.accounts || []
        Row {
          required property var modelData
          icon: "\udb80\udc04"
          text: modelData.name
          detail: modelData.tailnet
          active: modelData.selected
          onClicked: if (!modelData.selected) shell.run(["switch", modelData.id])
        }
      }

      Separator { visible: on && (d.exitNodes || []).length > 0 }
      Section { visible: on && (d.exitNodes || []).length > 0; text: "Exit nodes" }
      Row {
        visible: on && (d.exitNodes || []).length > 0
        icon: "\udb80\udd56"
        text: "None"
        active: !(d.exitNodes || []).some(function(n) { return n.active })
        onClicked: shell.run(["exit", ""])
      }
      Repeater {
        model: on ? (d.exitNodes || []) : []
        Row {
          required property var modelData
          icon: modelData.mullvad ? "\udb82\udd8b" : "\udb80\udf27"
          text: modelData.mullvad ? (modelData.country + (modelData.city ? ", " + modelData.city : "")) : modelData.name
          detail: modelData.active ? "\u2713" : (modelData.online ? "" : "offline")
          active: modelData.active
          dimmed: !modelData.online
          onClicked: shell.run(["exit", modelData.active ? "" : modelData.ip])
        }
      }

      Separator { visible: on }
      Section {
        visible: on
        text: shell.query === "" ? "Machines (" + (d.peers || []).length + ")"
          : "Machines (" + peers.length + " of " + (d.peers || []).length + ")"
      }
      Search { visible: on && (d.peers || []).length > 6; placeholder: "Search machines" }
      Repeater {
        model: on ? peers : []
        Row {
          required property var modelData
          icon: modelData.online ? "\udb80\udf79" : "\udb83\udf50"
          text: modelData.name
          detail: modelData.ip + "  " + modelData.os
          dimmed: !modelData.online
          onClicked: shell.copy(modelData.ip)
          Glyph { text: "\udb80\udd8f"; tip: "Copy name"; onClicked: shell.copy(modelData.dns) }
          Glyph {
            visible: d.fileSharing && modelData.mine && modelData.online
            text: "\udb81\udc8d"; tip: "Send files"
            onClicked: { shell.run(["send", modelData.dns]); Qt.quit() }
          }
        }
      }
      Note { visible: on && shell.loaded && (d.peers || []).length === 0; text: "No machines" }
      Item { implicitHeight: 12 }
    }
  }

  // ----------------------------------------------------------------- Wi-Fi

  Component {
    id: wifiPanel
    ColumnLayout {
      spacing: 0
      readonly property var d: shell.data
      readonly property var link: d.link || {}
      readonly property var nets: d.networks || []
      readonly property var current: nets.filter(function(n) { return n.active })[0]

      function bars(s) { return s >= 75 ? "\udb82\udd28" : s >= 50 ? "\udb82\udd25" : s >= 25 ? "\udb82\udd22" : "\udb82\udd1f" }
      function band(f) { var m = parseInt(f); return m >= 5925 ? "6 GHz" : m >= 4900 ? "5 GHz" : m ? "2.4 GHz" : "" }

      Hero {
        icon: link.type === "ethernet" ? "\udb80\ude00" : (d.radio ? "\udb82\udd28" : "\udb82\udd2e")
        title: !shell.loaded ? "Network"
          : link.type === "ethernet" ? "Ethernet"
          : current ? current.ssid : (d.radio ? "Not connected" : "Wi-Fi off")
        meta: link.ip ? "Connected · " + link.dev : (shell.loaded ? "No connection" : "Loading")
        Switch { checked: !!d.radio; onToggled: shell.run(["radio"]) }
      }

      // Omarchy's stats grid, the rows this script can answer.
      GridLayout {
        visible: !!link.ip
        Layout.fillWidth: true
        Layout.leftMargin: shell.pad
        Layout.rightMargin: shell.pad
        Layout.bottomMargin: 8
        columns: 2
        columnSpacing: 16
        rowSpacing: 4
        Label { text: "IP address"; color: shell.dim }
        Glyph { text: (link.ip || "") + "/" + (link.prefix || ""); color: shell.fg; leftPadding: 0; onClicked: shell.copy(link.ip) }
        Label { text: "Gateway"; color: shell.dim }
        Glyph { text: link.gateway || "--"; color: shell.fg; leftPadding: 0; onClicked: shell.copy(link.gateway) }
        Label { text: "Wi-Fi"; color: shell.dim; visible: !!current }
        Label { visible: !!current; text: current ? current.signal + "% · " + band(current.freq) : "" }
      }

      Separator { visible: !!d.radio }
      Section { visible: !!d.radio; text: shell.scanning ? "Scanning for Wi-Fi networks" : "Wi-Fi networks" }
      Repeater {
        model: d.radio ? nets : []
        ColumnLayout {
          id: net
          required property var modelData
          Layout.fillWidth: true
          spacing: 0
          readonly property bool asking: shell.passwordFor === modelData.ssid
          Row {
            icon: bars(net.modelData.signal)
            text: net.modelData.ssid
            active: net.modelData.active
            detail: shell.busy === net.modelData.ssid ? (shell.failure || (net.modelData.active ? "Disconnecting" : "Connecting"))
              : net.modelData.active ? "Connected" : (net.modelData.known ? "Saved" : "")
            onClicked: {
              var n = net.modelData
              shell.failure = ""
              if (n.active) { shell.busy = n.ssid; shell.run(["disconnect"]) }
              else if (n.secure && !n.known) shell.passwordFor = net.asking ? "" : n.ssid
              else { shell.busy = n.ssid; shell.run(["connect", n.ssid]) }
            }
            Glyph { visible: net.modelData.secure; text: "\udb80\udf3e"; color: shell.dim }
            Glyph {
              visible: net.modelData.known && !net.modelData.active
              text: "\udb80\uddb4"; tip: "Forget"
              onClicked: shell.run(["forget", net.modelData.ssid])
            }
          }
          // Omarchy's inline passphrase entry.
          Rectangle {
            visible: net.asking
            Layout.fillWidth: true
            Layout.leftMargin: shell.pad
            Layout.rightMargin: shell.pad
            Layout.topMargin: 4
            Layout.bottomMargin: 8
            implicitHeight: 32
            color: "transparent"
            border.color: shell.dim
            border.width: 1
            TextInput {
              id: pass
              x: 10; width: parent.width - 20
              anchors.verticalCenter: parent.verticalCenter
              color: shell.strong; font.family: shell.font; font.pixelSize: 12
              echoMode: TextInput.Password
              focus: net.asking
              onVisibleChanged: if (visible) forceActiveFocus()
              Keys.onEscapePressed: shell.passwordFor = ""
              onAccepted: { shell.busy = net.modelData.ssid; shell.run(["connect", net.modelData.ssid, text]) }
            }
            Label {
              x: 10; anchors.verticalCenter: parent.verticalCenter
              visible: pass.text === ""
              text: shell.failure && shell.busy === net.modelData.ssid ? "Wrong password" : "Password"
              color: shell.faint
            }
          }
        }
      }
      Note { visible: !!d.radio && shell.loaded && nets.length === 0 && !shell.scanning; text: "No networks in range" }
      Item { implicitHeight: 12 }
    }
  }

  // ------------------------------------------------------------- Bluetooth

  Component {
    id: bluetoothPanel
    ColumnLayout {
      id: bt
      spacing: 0
      readonly property var d: shell.data
      readonly property var devs: d.devices || []
      readonly property var connected: devs.filter(function(x) { return x.connected })
      readonly property var paired: devs.filter(function(x) { return x.paired && !x.connected })
      readonly property var found: devs.filter(function(x) { return !x.paired && !x.connected })

      function icon(x) { // the device type from BlueZ's Icon
        var i = x.icon || ""
        if (i.indexOf("headset") >= 0 || i.indexOf("headphone") >= 0) return "\udb80\udecb"
        if (i.indexOf("audio") >= 0) return "\udb81\udcc3"
        if (i.indexOf("keyboard") >= 0) return "\udb80\udf0c"
        if (i.indexOf("mouse") >= 0) return "\udb80\udf7d"
        if (i.indexOf("gaming") >= 0) return "\udb80\udeb5"
        if (i.indexOf("phone") >= 0) return "\udb81\udcf2"
        if (i.indexOf("computer") >= 0) return "\udb80\udf22"
        return x.connected ? "\udb80\udcb1" : "\udb80\udcaf"
      }
      function act(x) {
        shell.failure = ""
        shell.busy = x.mac
        shell.run([x.connected ? "disconnect" : x.paired ? "connect" : "pair", x.mac])
      }

      Hero {
        icon: !d.powered ? "\udb80\udcb2" : bt.connected.length ? "\udb80\udcb1" : "\udb80\udcaf"
        title: "Bluetooth"
        meta: !shell.loaded ? "Loading" : !d.adapter ? "No adapter"
          : !d.powered ? "Off"
          : bt.connected.length ? bt.connected.length + " connected" : "On"
        Switch { visible: shell.loaded && !!d.adapter; checked: !!d.powered; onToggled: shell.run(["power"]) }
      }

      component Device: Row {
        required property var modelData
        icon: bt.icon(modelData)
        text: modelData.name
        active: modelData.connected
        detail: shell.busy === modelData.mac ? (shell.failure || (modelData.connected ? "Disconnecting" : modelData.paired ? "Connecting" : "Pairing"))
          : modelData.battery !== null ? modelData.battery + "%"
          : (modelData.connected || modelData.paired || !modelData.named) ? "" : modelData.mac
        onClicked: bt.act(modelData)
        Glyph {
          visible: modelData.paired
          text: "\udb80\udd59"; tip: "Forget"
          onClicked: shell.run(["forget", modelData.mac])
        }
      }

      Separator { visible: !!d.powered && bt.connected.length > 0 }
      Section { visible: !!d.powered && bt.connected.length > 0; text: "Connected" }
      Repeater { model: d.powered ? bt.connected : []; Device {} }

      Separator { visible: !!d.powered && bt.paired.length > 0 }
      Section { visible: !!d.powered && bt.paired.length > 0; text: "Paired" }
      Repeater { model: d.powered ? bt.paired : []; Device {} }

      Separator { visible: !!d.powered && bt.found.length > 0 }
      Section { visible: !!d.powered && bt.found.length > 0; text: "Available" }
      Repeater { model: d.powered ? bt.found : []; Device {} }

      Separator { visible: shell.loaded && (!d.powered || shell.scanning || devs.length === 0) }
      Note {
        Layout.topMargin: 12
        visible: shell.loaded && (!d.powered || shell.scanning || devs.length === 0)
        text: !d.adapter ? "No Bluetooth adapter"
          : !d.powered ? "Turn Bluetooth on to scan for devices"
          : shell.scanning ? "Scanning for devices" : "No devices found"
      }
      Item { implicitHeight: 12 }
    }
  }

  // ------------------------------------------------------------ Workspaces

  Component {
    id: workspacesPanel
    ColumnLayout {
      spacing: 0
      readonly property var d: shell.data

      Section { Layout.topMargin: 16; text: "Workspace groups" + (d.monitor ? " · " + d.monitor : "") }
      Repeater {
        model: d.groups || []
        Row {
          required property var modelData
          icon: modelData.active ? "\udb80\udd34" : "\udb80\udd30"
          text: "Group " + modelData.group
          detail: modelData.windows ? modelData.slots.join(" ") + " · " + modelData.windows
            + (modelData.windows === 1 ? " window" : " windows") : "empty"
          active: modelData.active
          dimmed: !modelData.active && modelData.windows === 0
          onClicked: {
            Quickshell.execDetached([shell.script, "group", String(modelData.group)])
            Qt.quit()
          }
        }
      }
      Item { implicitHeight: 12 }
    }
  }

  // ---------------------------------------------------------------- Volume

  Component {
    id: volumePanel
    ColumnLayout {
      id: vp
      spacing: 0
      readonly property var d: shell.data
      readonly property var out: d.output
      readonly property var inp: d.input
      // Omarchy's hero switch: on while something is audible.
      readonly property bool audible: (!!out && !out.muted) || (!!inp && !inp.muted)
      // The Repeaters' models: keys only, replaced only when the set of
      // devices or apps changes. Each row looks its values up by key, so a
      // volume change updates the rows in place instead of rebuilding them.
      property var sinkKeys: []
      property var sourceKeys: []
      property var streamKeys: []
      function keys(list, field) { return (list || []).map(function(x) { return String(x[field]) }) }
      function same(a, b) { return a.length === b.length && a.every(function(x, i) { return x === b[i] }) }
      function find(list, field, key) { return (list || []).filter(function(x) { return String(x[field]) === key })[0] || {} }
      onDChanged: {
        var k = keys(d.sinks, "name"); if (!same(k, sinkKeys)) sinkKeys = k
        k = keys(d.sources, "name"); if (!same(k, sourceKeys)) sourceKeys = k
        k = keys(d.streams, "index"); if (!same(k, streamKeys)) streamKeys = k
      }

      function pct(v) { return Math.round(v * 100) + "%" }
      function level(v, muted) { // "Muted" or the percent
        if (muted) return "Muted"
        return pct(v)
      }

      Hero {
        icon: out ? out.icon : "\udb81\udf5f"
        title: "Audio"
        meta: !shell.loaded ? "Loading" : out ? level(outLevel.live, out.muted) : "No output"
        Switch { visible: shell.loaded && (!!out || !!inp); checked: vp.audible; onToggled: shell.run(["mute-all"]) }
      }

      // ---- Output
      Separator { visible: !!out }
      RowLayout {
        visible: !!out
        Layout.fillWidth: true
        Layout.rightMargin: shell.pad
        Section { text: "Output" }
        Label { text: vp.pct(outLevel.live); color: shell.dim; font.pixelSize: 11; Layout.topMargin: 12 }
      }
      Level {
        id: outLevel
        key: "output"
        visible: !!out
        value: out ? out.volume : 0
        muted: !!out && out.muted
        onMoved: function(v) { shell.set(["volume", "sink", out.name, Math.round(v * 100)]) }
        onRightClicked: shell.run(["mute", "sink", out.name])
      }
      Item { implicitHeight: 8 }
      Repeater {
        model: vp.sinkKeys
        Row {
          required property string modelData
          readonly property var it: vp.find(vp.d.sinks, "name", modelData)
          icon: it.glyph || ""
          text: it.label || ""
          active: !!it.default
          selected: !!it.default
          detail: it.default ? "\u2713" : ""
          onClicked: if (!it.default) shell.run(["output", modelData])
        }
      }

      // ---- Input
      Separator { visible: !!inp }
      RowLayout {
        visible: !!inp
        Layout.fillWidth: true
        Layout.rightMargin: shell.pad
        Section { text: "Input" }
        Label { text: vp.pct(inLevel.live); color: shell.dim; font.pixelSize: 11; Layout.topMargin: 12 }
      }
      Level {
        id: inLevel
        key: "input"
        visible: !!inp
        value: inp ? inp.volume : 0
        muted: !!inp && inp.muted
        onMoved: function(v) { shell.set(["volume", "source", inp.name, Math.round(v * 100)]) }
        onRightClicked: shell.run(["mute", "source", inp.name])
      }
      Item { implicitHeight: 8 }
      Repeater {
        model: vp.sourceKeys
        Row {
          required property string modelData
          readonly property var it: vp.find(vp.d.sources, "name", modelData)
          icon: it.glyph || ""
          text: it.label || ""
          active: !!it.default
          selected: !!it.default
          detail: it.default ? "\u2713" : ""
          onClicked: if (!it.default) shell.run(["input", modelData])
        }
      }

      // ---- Per-app streams
      Separator { visible: (d.streams || []).length > 0 }
      Section { visible: (d.streams || []).length > 0; text: "Apps" }
      Repeater {
        model: vp.streamKeys
        ColumnLayout {
          id: st
          required property string modelData // the stream's index
          readonly property var it: vp.find(vp.d.streams, "index", modelData)
          Layout.fillWidth: true
          Layout.bottomMargin: 8
          spacing: 2
          Row {
            icon: st.it.muted ? "\udb81\udf5f" : "\udb81\udd7e"
            text: st.it.label || ""
            dimmed: !!st.it.muted
            detail: vp.pct(stLevel.live)
            onClicked: shell.run(["mute", "stream", st.modelData])
          }
          Level {
            id: stLevel
            key: "stream:" + st.modelData
            maximum: 1.5
            value: st.it.volume || 0
            muted: !!st.it.muted
            onMoved: function(v) { shell.set(["volume", "stream", st.modelData, Math.round(v * 100)]) }
            onRightClicked: shell.run(["mute", "stream", st.modelData])
          }
        }
      }
      Item { implicitHeight: 12 }
    }
  }
}
