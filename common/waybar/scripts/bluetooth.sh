#!/usr/bin/env bash
# Bluetooth menu for Waybar: fuzzel over bluetoothctl, result via notify-send.
#   bluetooth.sh          open the menu: known devices at once and a Scanning…
#                         row; the menu reopens with what the scan found
#   bluetooth.sh --list   print the menu entries and exit (no fuzzel, no changes)
#   bluetooth.sh --scan   scan for WAYBAR_BT_SCAN s (8), then print the entries
#                         with their keys (for menu.sh --refresh)
#   bluetooth.sh panel [--scan]   everything the popup (popup/shell.qml) shows, as JSON
#   bluetooth.sh power|connect|disconnect|pair|forget [MAC]   popup actions; on
#                         failure they print the reason and exit 1
# Without Quickshell the menu is fuzzel; with it, the popup (menu.sh --popup).
# Entries are "text<TAB>key" (key: power, dev:<MAC>, scanning); fuzzel shows
# the text and prints the key, so a choice still holds after the list changed.
set -uo pipefail

notify() { notify-send -a Bluetooth -i bluetooth "Bluetooth" "$1"; }

menu() { "$(dirname -- "$0")/menu.sh" --id bluetooth --header "$(header)" "$@" --with-nth=1 --match-nth=1 --accept-nth=2; }

# The menu's title row: power and connected devices.
header() {
  local n
  if ! powered; then
    echo "󰂲  Bluetooth  ·  off"
    return
  fi
  n=$(macs Connected | wc -l)
  echo "󰂯  Bluetooth  ·  $( ((n)) && echo "$n connected" || echo on)"
}

powered() { bluetoothctl show 2>/dev/null | grep -q 'Powered: yes'; }

# MACs of devices matching a bluetoothctl filter (Paired, Connected, …), one per line.
macs() { bluetoothctl devices "$@" 2>/dev/null | awk '$1 == "Device" { print $2 }'; }

# Fills MACS/STATE/LINES. STATE: connected | paired | new. Connected first, then paired, then new.
MACS=() STATE=() LINES=() NAMES=()
load_devices() {
  local mac name rank kind
  declare -A paired=() connected=()
  while read -r mac; do paired[$mac]=1; done < <(macs Paired)
  while read -r mac; do connected[$mac]=1; done < <(macs Connected)
  while IFS=$'\t' read -r rank name mac; do
    case $rank in
      0) kind=connected LINES+=("󰂱  $name  ✓") ;;
      1) kind=paired LINES+=("󰂯  $name") ;;
      *) kind=new LINES+=("󰐕  $name  ($mac)") ;;
    esac
    MACS+=("$mac")
    NAMES+=("$name")
    STATE+=("$kind")
  done < <(
    bluetoothctl devices 2>/dev/null | while read -r word mac name; do
      [[ $word == Device ]] || continue
      if [[ -n ${connected[$mac]:-} ]]; then
        rank=0
      elif [[ -n ${paired[$mac]:-} ]]; then
        rank=1
      else
        rank=2
      fi
      printf '%s\t%s\t%s\n' "$rank" "${name:-$mac}" "$mac"
    done | sort -t$'\t' -k1,1n -k2,2f
  )
}

run() {
  # run <success message> <failure message> <bluetoothctl args…>
  local ok=$1 fail=$2 out
  shift 2
  if out=$(bluetoothctl "$@" 2>&1) && ! grep -qiE 'failed|not available' <<<"$out"; then
    notify "$ok"
    return 0
  fi
  notify "$fail: $(tail -n1 <<<"$out")"
  return 1
}

entries() { # [scanning]
  local i
  if powered; then
    printf '%s\t%s\n' '󰂲  Power off' power
    for i in "${!MACS[@]}"; do printf '%s\tdev:%s\n' "${LINES[i]}" "${MACS[i]}"; done
    [[ ${1:-} == scanning ]] && printf '%s\t%s\n' '󰑐  Scanning…' scanning
  else
    printf '%s\t%s\n' '󰂯  Power on' power
  fi
  return 0
}

# The popup's data: adapter, power, scanning, and every device BlueZ knows
# (connected, paired, or seen by a scan) with its type icon and battery.
panel() {
  [[ ${1:-} == --scan ]] && bluetoothctl --timeout "${WAYBAR_BT_SCAN:-8}" scan on >/dev/null 2>&1
  local show mac
  show=$(bluetoothctl show 2>/dev/null)
  {
    printf 'adapter\t%s\n' "$([[ $show == *Controller* ]] && echo true || echo false)"
    printf 'powered\t%s\n' "$(grep -q 'Powered: yes' <<<"$show" && echo true || echo false)"
    for mac in $(macs); do
      bluetoothctl info "$mac" 2>/dev/null | awk -v mac="$mac" '
        /^\tName:/ { sub(/^\tName: /, ""); name = $0 }
        /^\tIcon:/ { icon = $2 }
        /^\tPaired:/ { paired = $2 }
        /^\tConnected:/ { connected = $2 }
        /^\tBattery Percentage:/ { gsub(/[()]/, "", $4); battery = $4 }
        END { printf "device\t%s\t%s\t%s\t%s\t%s\t%s\n", mac, name, icon, paired, connected, battery }'
    done
  } | jq -R -s -c '
    split("\n") | map(select(. != "") | split("\t")) as $l
    | {adapter: ([$l[] | select(.[0] == "adapter")][0][1] == "true"),
       powered: ([$l[] | select(.[0] == "powered")][0][1] == "true"),
       devices: ([$l[] | select(.[0] == "device")
         | {mac: .[1], name: (if .[2] == "" then .[1] else .[2] end), named: (.[2] != "" and .[2] != (.[1] | gsub(":"; "-"))), icon: .[3],
            paired: (.[4] == "yes"), connected: (.[5] == "yes"),
            battery: (.[6] | tonumber? // null)}]
         | sort_by((.connected | not), (.paired | not), (.named | not), (.name | ascii_downcase)))}'
}

# act <bluetoothctl args…>: quiet on success; the reason and exit 1 on failure.
act() {
  local out
  if out=$(bluetoothctl "$@" 2>&1) && ! grep -qiE 'failed|not available|error' <<<"$out"; then
    return 0
  fi
  tail -n1 <<<"$out"
  return 1
}

main() {
  case ${1:-} in
    panel) panel "${2:-}"; return ;;
    power)
      if powered; then act power off; else act power on; fi
      return
      ;;
    connect | disconnect) act "$1" "$2"; return ;;
    pair) act pair "$2" && bluetoothctl trust "$2" >/dev/null 2>&1 && act connect "$2"; return ;;
    forget) act remove "$2"; return ;;
    --list | --scan)
      [[ $1 == --scan ]] && bluetoothctl --timeout "${WAYBAR_BT_SCAN:-8}" scan on >/dev/null 2>&1
      powered && load_devices
      if [[ $1 == --list ]]; then entries | cut -f1; else entries; fi
      return 0
      ;;
  esac
  command -v qs >/dev/null && exec "$(dirname -- "$0")/menu.sh" --popup bluetooth
  "$(dirname -- "$0")/menu.sh" --claim bluetooth || return 0
  local key n
  if powered; then
    load_devices
    key=$(entries scanning | menu --refresh "'$0' --scan") || return 0
  else
    key=$(entries | menu) || return 0
  fi
  case $key in
    power)
      if powered; then
        run "Powered off" "Could not power off" power off
      else
        run "Powered on" "Could not power on" power on
      fi
      ;;
    dev:*)
      MACS=() STATE=() LINES=()
      load_devices # the scan may have changed the list since it opened
      for n in "${!MACS[@]}"; do [[ ${MACS[n]} == "${key#dev:}" ]] && break; done
      [[ ${MACS[n]:-} == "${key#dev:}" ]] || return 0
      local mac=${MACS[n]} name=${NAMES[n]}
      case ${STATE[n]} in
        connected) run "Disconnected $name" "Could not disconnect $name" disconnect "$mac" ;;
        paired) run "Connected $name" "Could not connect $name" connect "$mac" ;;
        new)
          run "Paired $name" "Could not pair $name" pair "$mac" &&
            bluetoothctl trust "$mac" >/dev/null 2>&1 &&
            run "Connected $name" "Could not connect $name" connect "$mac"
          ;;
      esac
      ;;
  esac
}

main "$@"
