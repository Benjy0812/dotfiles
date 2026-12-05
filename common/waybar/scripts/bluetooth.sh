#!/usr/bin/env bash
# Bluetooth menu for Waybar: fuzzel over bluetoothctl, result via notify-send.
#   bluetooth.sh          open the menu
#   bluetooth.sh --list   print the menu entries and exit (no fuzzel, no changes)
set -uo pipefail

notify() { notify-send -a Bluetooth -i bluetooth "Bluetooth" "$1"; }

menu() { "$(dirname -- "$0")/menu.sh" --id bluetooth --header "$(header)" --index; }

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
MACS=() STATE=() LINES=()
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

entries() {
  if powered; then
    printf '%s\n' '󰂲  Power off' '󰑐  Scan 10 s'
    ((${#LINES[@]})) && printf '%s\n' "${LINES[@]}"
  else
    printf '%s\n' '󰂯  Power on'
  fi
}

main() {
  [[ ${1:-} == --list ]] || "$(dirname -- "$0")/menu.sh" --claim bluetooth || return 0
  powered && load_devices
  if [[ ${1:-} == --list ]]; then
    entries
    return 0
  fi
  local i
  i=$(entries | menu) || return 0
  [[ -z $i ]] && return 0
  if ! powered; then
    run "Powered on" "Could not power on" power on
    return 0
  fi
  case $i in
    0) run "Powered off" "Could not power off" power off ;;
    1)
      notify "Scanning for 10 s…"
      bluetoothctl --timeout 10 scan on >/dev/null 2>&1
      exec "$0"
      ;;
    *)
      local n=$((i - 2)) mac name
      mac=${MACS[n]}
      name=${LINES[n]#? }
      name=${name%  (*}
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
