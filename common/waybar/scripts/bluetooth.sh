#!/usr/bin/env bash
# Bluetooth menu for Waybar: fuzzel over bluetoothctl, result via notify-send.
#   bluetooth.sh          open the menu: known devices at once and a Scanning…
#                         row; the menu reopens with what the scan found
#   bluetooth.sh --list   print the menu entries and exit (no fuzzel, no changes)
#   bluetooth.sh --scan   scan for WAYBAR_BT_SCAN s (8), then print the entries
#                         with their keys (for menu.sh --refresh)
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

main() {
  case ${1:-} in
    --list | --scan)
      [[ $1 == --scan ]] && bluetoothctl --timeout "${WAYBAR_BT_SCAN:-8}" scan on >/dev/null 2>&1
      powered && load_devices
      if [[ $1 == --list ]]; then entries | cut -f1; else entries; fi
      return 0
      ;;
  esac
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
