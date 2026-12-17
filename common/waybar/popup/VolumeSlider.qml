// Based on Omarchy (MIT, © David Heinemeier Hansson); see THIRD_PARTY_LICENSES.
// A volume slider for the audio popup (shell.qml, Level). Drag it, or click it
// and use Left / Right: 5% steps, snapping to the next multiple of 5 in that
// direction (46 -> Right -> 50, 57 -> Left -> 55). Right click: rightClicked.
// The wheel never moves it: no onWheel, so scrolling reaches the Flickable.
//
// A slider that goes past 100% (apps, up to 150%) is sticky there: a drag
// holds at 100% from 97 to 103%, and a key stepping across 100% stops on it.
// A held key (auto-repeat) stays at 100%; a fresh press goes on past it.
//
// Keyboard focus survives a rebuild: when the app list changes, a new slider
// whose key is the focused one (focusKey) takes focus back.
//
// Holding a key or dragging: the knob moves at once, but moved() (the volume
// write) goes out at most every 50 ms, always with the latest value and once
// more at the end. Values PipeWire reports meanwhile (adjusting) lag behind
// the knob, so they are ignored until the user lets go.
// tests/tst_volume_slider.qml checks all this (./tests.bash, needs qmltestrunner).
import QtQuick

Item {
  id: lv
  property real value: 0
  property real maximum: 1
  property bool muted: false
  property real live: value
  property string key: ""      // stable id, e.g. "stream:709"
  property string focusKey: "" // the key that had focus, kept by the popup
  property color line: Qt.rgba(1, 1, 1, 0.08)
  property color fg: "#e0e0e0"
  property color dim: "#888888"
  property color strong: "#ffffff" // focused
  // Held, a key pressed in the last 400 ms, or a write still due.
  readonly property bool adjusting: drag.pressed || hold.running || throttle.running
  property real sent: -1 // the last value moved() gave out
  signal moved(real v)
  signal rightClicked()
  signal focused(string key)

  implicitHeight: 18
  activeFocusOnTab: true
  opacity: muted ? 0.5 : 1
  onValueChanged: if (!adjusting) live = value
  onActiveFocusChanged: if (activeFocus && key !== "") focused(key)
  Component.onCompleted: if (key !== "" && key === focusKey) Qt.callLater(forceActiveFocus)

  function put(v) {
    v = Math.max(0, Math.min(maximum, Math.round(v * 100) / 100))
    live = v
    if (!throttle.running) send()
  }
  function send() {
    if (live === sent) return
    sent = live
    moved(live)
    throttle.restart()
  }
  function step(dir, repeat) { // the next multiple of 5% in that direction
    var p = Math.round(live * 100)
    if (repeat && p === 100 && maximum > 1) return // a held key stops at 100%
    put((dir > 0 ? Math.floor(p / 5) + 1 : Math.ceil(p / 5) - 1) * 5 / 100)
  }
  Keys.onLeftPressed: function(e) { hold.restart(); step(-1, e.isAutoRepeat) }
  Keys.onRightPressed: function(e) { hold.restart(); step(1, e.isAutoRepeat) }
  Timer { id: throttle; interval: 50; onTriggered: lv.send() }
  Timer { id: hold; interval: 400 }

  Rectangle { // track
    anchors.verticalCenter: parent.verticalCenter
    width: parent.width; height: 4
    color: lv.line
    Rectangle { width: parent.width * Math.min(1, lv.live / lv.maximum); height: parent.height; color: lv.activeFocus ? lv.strong : lv.fg }
    Rectangle { // 100% mark on a slider that goes past it
      visible: lv.maximum > 1
      x: parent.width / lv.maximum - 1; y: -3; width: 1; height: 10
      color: lv.dim
    }
  }
  Rectangle { // knob
    width: 12; height: 12
    anchors.verticalCenter: parent.verticalCenter
    x: (parent.width - width) * Math.min(1, lv.live / lv.maximum)
    color: lv.activeFocus ? lv.strong : lv.fg
  }
  MouseArea {
    id: drag
    anchors.fill: parent
    acceptedButtons: Qt.LeftButton | Qt.RightButton
    preventStealing: true
    cursorShape: Qt.PointingHandCursor
    function at(x) {
      var p = Math.round(Math.max(0, Math.min(1, x / width)) * lv.maximum * 100)
      lv.put((lv.maximum > 1 && Math.abs(p - 100) <= 3 ? 100 : p) / 100) // holds at 100% from 97 to 103
    }
    onPressed: function(e) {
      lv.forceActiveFocus()
      if (e.button === Qt.RightButton) { lv.rightClicked(); return }
      at(e.x)
    }
    onPositionChanged: function(e) { if (pressed && e.buttons & Qt.LeftButton) at(e.x) }
  }
}
