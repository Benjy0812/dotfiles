// VolumeSlider keys: ./tests.bash runs this with qmltestrunner (offscreen).
import QtQuick
import QtTest
import ".."

Item {
  id: root
  width: 400
  height: 200

  VolumeSlider { id: plain; width: 360 }

  // A held key: PipeWire reports each write back late (80 ms), so the slider
  // keeps receiving older values while new presses arrive.
  property var writes: []
  VolumeSlider {
    id: held
    y: 100
    width: 360
    onMoved: function(v) {
      root.writes = root.writes.concat([Math.round(v * 100)])
      late.createObject(root, { v: v })
    }
  }
  Component {
    id: late
    Timer {
      property real v
      interval: 80; running: true
      onTriggered: { held.value = v; destroy() }
    }
  }

  // As in the popup: every change brings fresh data that replaces the model,
  // so the Repeater rebuilds the slider under the keyboard.
  property var streams: [{ id: 9, v: 0.57 }]
  property var sent: []
  property string focusKey: ""
  Column {
    y: 40
    width: 360
    Repeater {
      id: rep
      model: root.streams
      VolumeSlider {
        required property var modelData
        width: 360
        maximum: 1.5
        key: "stream:" + modelData.id
        value: modelData.v
        focusKey: root.focusKey
        onFocused: function(k) { root.focusKey = k }
        onMoved: function(v) { root.sent = root.sent.concat([Math.round(v * 100)]); refresh.restart() }
      }
    }
  }
  Timer {
    id: refresh
    interval: 20
    onTriggered: root.streams = [{ id: 9, v: root.sent[root.sent.length - 1] / 100 }]
  }

  TestCase {
    name: "VolumeSlider"
    when: windowShown

    function press(value, maximum, key) {
      plain.maximum = maximum
      plain.value = value
      plain.live = value
      plain.forceActiveFocus()
      keyClick(key)
      return Math.round(plain.live * 100)
    }

    function test_steps_snap_to_multiples_of_5_data() {
      return [
        { tag: "46 right", value: 0.46, max: 1, key: Qt.Key_Right, want: 50 },
        { tag: "57 left", value: 0.57, max: 1, key: Qt.Key_Left, want: 55 },
        { tag: "50 right", value: 0.50, max: 1, key: Qt.Key_Right, want: 55 },
        { tag: "55 left", value: 0.55, max: 1, key: Qt.Key_Left, want: 50 },
        { tag: "98 right stops at 100", value: 0.98, max: 1, key: Qt.Key_Right, want: 100 },
        { tag: "148 right stops at 150", value: 1.48, max: 1.5, key: Qt.Key_Right, want: 150 },
        { tag: "2 left stops at 0", value: 0.02, max: 1, key: Qt.Key_Left, want: 0 }
      ]
    }
    function test_steps_snap_to_multiples_of_5(d) {
      compare(press(d.value, d.max, d.key), d.want)
    }

    function test_holding_a_key_moves_smoothly() {
      held.value = 0.10
      held.live = 0.10
      held.forceActiveFocus()
      wait(20)
      root.writes = []
      var seen = []
      for (var i = 0; i < 10; i++) { // auto-repeat: a press every 30 ms
        keyClick(Qt.Key_Right)
        seen.push(Math.round(held.live * 100))
        wait(30)
      }
      wait(600) // released: the last value goes out, late reports settle
      compare(seen, [15, 20, 25, 30, 35, 40, 45, 50, 55, 60], "the slider follows every press")
      compare(Math.round(held.live * 100), 60, "and stays there")
      compare(root.writes[root.writes.length - 1], 60, "the last write is the final value")
      verify(root.writes.length <= 8, "at most one write per 50 ms, not one per press: " + JSON.stringify(root.writes))
    }

    function test_keys_keep_working_when_the_slider_is_rebuilt() {
      mouseClick(rep.itemAt(0), 137, 9) // 57% of 1.5 on 360 px
      wait(60)
      root.sent = []
      keyClick(Qt.Key_Right); wait(60)
      keyClick(Qt.Key_Right); wait(60)
      keyClick(Qt.Key_Left); wait(60)
      compare(root.sent, [60, 65, 60])
      verify(rep.itemAt(0).activeFocus)
    }
  }
}
