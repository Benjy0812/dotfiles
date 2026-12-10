// A volume slider for the audio popup (shell.qml, Level). Drag it, or click it
// and use Left / Right: 5% steps, snapping to the next multiple of 5 in that
// direction (46 -> Right -> 50, 57 -> Left -> 55). Right click: rightClicked.
// The wheel never moves it: no onWheel, so scrolling reaches the Flickable.
//
// Keyboard focus survives a refresh: a PipeWire change rebuilds the app rows,
// so a new slider whose key is the focused one (focusKey) takes focus back.
// tests/tst_volume_slider.qml checks both (./tests.bash, needs qmltestrunner).
import QtQuick

Item {
  id: lv
  property real value: 0
  property real maximum: 1
  property bool muted: false
  property real live: value
  property string key: ""      // stable id, e.g. "stream:709"
  property string focusKey: "" // the key that had focus, kept by the popup
  property color line: "#333333"
  property color fg: "#e0e0e0"
  property color dim: "#888888"
  readonly property bool dragging: drag.pressed
  signal moved(real v)
  signal rightClicked()
  signal focused(string key)

  implicitHeight: 18
  activeFocusOnTab: true
  opacity: muted ? 0.5 : 1
  onValueChanged: if (!drag.pressed) live = value
  onActiveFocusChanged: if (activeFocus && key !== "") focused(key)
  Component.onCompleted: if (key !== "" && key === focusKey) Qt.callLater(forceActiveFocus)

  function put(v) {
    v = Math.max(0, Math.min(maximum, Math.round(v * 100) / 100))
    live = v
    moved(v)
  }
  function step(dir) { // the next multiple of 5% in that direction
    var p = Math.round(live * 100)
    put((dir > 0 ? Math.floor(p / 5) + 1 : Math.ceil(p / 5) - 1) * 5 / 100)
  }
  Keys.onLeftPressed: step(-1)
  Keys.onRightPressed: step(1)

  Rectangle { // track
    anchors.verticalCenter: parent.verticalCenter
    width: parent.width; height: 4
    color: lv.line
    Rectangle { width: parent.width * Math.min(1, lv.live / lv.maximum); height: parent.height; color: lv.activeFocus ? "#ffffff" : lv.fg }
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
    color: lv.activeFocus ? "#ffffff" : lv.fg
  }
  MouseArea {
    id: drag
    anchors.fill: parent
    acceptedButtons: Qt.LeftButton | Qt.RightButton
    preventStealing: true
    cursorShape: Qt.PointingHandCursor
    function at(x) { lv.put(Math.round(Math.max(0, Math.min(1, x / width)) * lv.maximum / 0.01) * 0.01) }
    onPressed: function(e) {
      lv.forceActiveFocus()
      if (e.button === Qt.RightButton) { lv.rightClicked(); return }
      at(e.x)
    }
    onPositionChanged: function(e) { if (pressed && e.buttons & Qt.LeftButton) at(e.x) }
  }
}
