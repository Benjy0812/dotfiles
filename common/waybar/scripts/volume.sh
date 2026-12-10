#!/usr/bin/env bash
# Waybar volume module (custom/volume), with Omarchy's audio panel as its popup.
#   volume.sh          bar JSON now and on every PipeWire change (pactl subscribe)
#   volume.sh bar      bar JSON once: output icon and %, class muted
#   volume.sh up|down  output volume 5% up (to 100%) or down (scroll on the icon)
#   volume.sh toggle   mute or unmute the output (right click)
#   volume.sh menu     the popup (Quickshell), or a fuzzel output picker without it
#   volume.sh panel    everything the popup shows, as JSON
#   volume.sh output|input NAME           make NAME the default output / input
#   volume.sh volume sink|source|stream ID PERCENT
#   volume.sh mute sink|source|stream ID  toggle its mute
#   volume.sh mute-all                    mute everything, or unmute when all is muted
# Data comes from pactl (PipeWire's Pulse server); a stub pactl on PATH tests it.
set -uo pipefail
dir=$(dirname -- "$(readlink -f -- "$0")")

data() {
  printf '{"info":%s,"sinks":%s,"sources":%s,"streams":%s}' \
    "$(pactl -f json info 2>/dev/null || echo '{}')" "$(pactl -f json list sinks 2>/dev/null || echo '[]')" \
    "$(pactl -f json list sources 2>/dev/null || echo '[]')" "$(pactl -f json list sink-inputs 2>/dev/null || echo '[]')"
}

# jq: device labels and glyphs as Omarchy's audio Model.js picks them.
defs='
  def vol: [.volume // {} | .[] | .value // 0] | if length > 0 then add / length / 65536 else 0 end;
  def devlabel: (.properties["node.nick"] // .description // .name // "Unknown")
    | sub("^sof-soundwire\\s+"; ""; "i") | sub("^built-?in audio\\s+"; ""; "i")
    | sub("\\s+(Output|Input)$"; ""; "i") | gsub("\\bMicrophones\\b"; "Microphone");
  def blob: [.name, .description, .properties["node.nick"], .properties["device.icon_name"],
    .properties["device.product.name"]] | map(. // "") | join(" ") | ascii_downcase;
  def phones: blob | test("headphone|headset|earbud|earphone|airpod");
  def sinkglyph: if phones then "\udb80\udecb" elif blob | test("bluetooth") then "\udb80\udcaf"
    elif blob | test("hdmi|display") then "\udb80\udf79" else "\udb81\udcc3" end;
  def sourceglyph: if blob | test("headset") then "\udb80\udecb" elif blob | test("bluetooth") then "\udb80\udcaf"
    elif blob | test("webcam|camera") then "\udb80\udd00" else "\udb80\udf6c" end;
  def icon($v; $muted): if phones then "\udb80\udecb" elif $muted or $v <= 0 then "\udb81\udf5f"
    elif $v >= 0.67 then "\udb81\udd7e" elif $v >= 0.34 then "\udb81\udd80" else "\udb81\udd7f" end;
  .info.default_sink_name as $sink | .info.default_source_name as $source
  | ([.sinks[] | select(.name == $sink)][0]) as $out
  | ([.sources[] | select(.name == $source)][0]) as $in'

bar() {
  data | jq -c "$defs"'
    | if $out == null then {text: "\udb81\udf5f", class: "muted"}
      else ($out | vol) as $v
      | {text: "\($out | icon($v; $out.mute)) \($v * 100 | round)%", class: (if $out.mute then "muted" else "on" end)}
      end'
}

panel() {
  jq -c "$defs"'
    | def dev: {name, index, label: devlabel, volume: vol, muted: .mute};
      {output: (if $out then $out | dev + {icon: icon(vol; .mute)} else null end),
       input: (if $in then $in | dev else null end),
       sinks: [.sinks[] | dev + {glyph: sinkglyph, default: (.name == $sink)}],
       sources: [.sources[] | select(.monitor_source == "" or .monitor_source == null)
         | dev + {glyph: sourceglyph, default: (.name == $source)}],
       streams: [.streams[] | select(.properties["media.class"] // "Stream/Output/Audio" | test("Output"))
         | {index, volume: vol, muted: .mute,
            label: (.properties["application.name"] // .properties["media.name"] // "Unknown"),
            media: (.properties["media.name"] // "")}]}'
}

kind() { # sink|source|stream -> pactl's word
  case $1 in
    sink | source) echo "$1" ;;
    stream) echo sink-input ;;
    *) exit 2 ;;
  esac
}

case ${1:-} in
  bar) bar ;;
  panel) if [[ ${2:-} == - ]]; then panel; else data | panel; fi ;;
  up) wpctl set-volume -l 1.0 @DEFAULT_AUDIO_SINK@ 5%+ ;;
  down) wpctl set-volume @DEFAULT_AUDIO_SINK@ 5%- ;;
  toggle) wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle ;;
  output) pactl set-default-sink "$2" ;;
  input) pactl set-default-source "$2" ;;
  volume) pactl "set-$(kind "$2")-volume" "$3" "$4%" ;;
  mute) pactl "set-$(kind "$2")-mute" "$3" toggle ;;
  mute-all)
    # As Omarchy's hero switch: on means something is still audible.
    read -r audible < <(data | panel | jq -r '[.output, .input | select(. != null) | .muted | not] | any')
    m=0
    [[ $audible == true ]] && m=1
    pactl set-sink-mute @DEFAULT_SINK@ "$m"
    pactl set-source-mute @DEFAULT_SOURCE@ "$m"
    ;;
  menu)
    command -v qs >/dev/null && exec "$dir/menu.sh" --popup volume
    "$dir/menu.sh" --claim volume || exit 0
    json=$(data | panel)
    i=$(jq -r '.sinks[] | "\(.glyph)  \(.label)\(if .default then "  ✓" else "" end)"' <<<"$json" \
      | "$dir/menu.sh" --id volume --header "$(jq -r '"\(.output.icon // "")  Output  ·  \((.output.volume // 0) * 100 | round)%"' <<<"$json")" --index) || exit 0
    [[ -n $i ]] && pactl set-default-sink "$(jq -r ".sinks[$i].name" <<<"$json")"
    ;;
  "")
    parent=$PPID
    bar
    # Changes come in bursts (a slider drag): read them all, then redraw once.
    while true; do
      pactl subscribe 2>/dev/null | while IFS= read -r line; do
        [[ $line == *" on sink "* || $line == *" on server "* ]] || continue
        while IFS= read -r -t 0.05 _; do :; done
        kill -0 "$parent" 2>/dev/null || exit 1
        bar || exit 1
      done
      kill -0 "$parent" 2>/dev/null || exit 0
      sleep 1
      bar || exit 0
    done
    ;;
  *)
    echo "usage: ${0##*/} [bar | up | down | toggle | menu | panel | output | input | volume | mute | mute-all]" >&2
    exit 2
    ;;
esac
