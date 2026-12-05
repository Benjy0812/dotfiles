#!/usr/bin/env bash
# Wi-Fi menu for Waybar: fuzzel over nmcli, result via notify-send.
#   wifi.sh          open the menu: known networks at once and a Scanning… row;
#                    the menu reopens with the scan's results (menu.sh --refresh)
#   wifi.sh --list   print the menu entries and exit (no fuzzel, no changes)
#   wifi.sh --scan   scan, then print the entries with their keys (for --refresh)
# Entries are "text<TAB>key" (key: radio, net:<SSID>, scanning); fuzzel shows
# the text and prints the key, so a choice still holds after the list changed.
set -uo pipefail

notify() { notify-send -a Wi-Fi -i network-wireless "Wi-Fi" "$1"; }

menu() { "$(dirname -- "$0")/menu.sh" --id wifi --header "$(header)" "$@" --with-nth=1 --match-nth=1 --accept-nth=2; }

# The menu's title row: the network in use, if any.
header() {
  local i
  radio_on || { echo "󰤮  Wi-Fi  ·  off"; return; }
  for i in "${!SSIDS[@]}"; do
    [[ -n ${ACTIVE[i]} ]] && { echo "󰤨  Wi-Fi  ·  ${SSIDS[i]}"; return; }
  done
  echo "󰤯  Wi-Fi  ·  not connected"
}

radio_on() { [[ $(nmcli radio wifi) == enabled ]]; }

# Wi-Fi device that is currently connected, if any.
active_device() {
  nmcli -t -e no -f DEVICE,TYPE,STATE dev |
    while IFS=: read -r dev type state; do
      [[ $type == wifi && $state == connected ]] && { printf '%s\n' "$dev"; break; }
    done
}

# Fills SSIDS/SECS/ACTIVE/LINES: one entry per SSID, in-use first, then by signal.
SSIDS=() SECS=() ACTIVE=() LINES=()
load_networks() {
  local inuse signal sec ssid
  declare -A seen=()
  # -e no: no escaping; SSID is the last field so it keeps any ':' it contains.
  while IFS=: read -r inuse signal sec ssid; do
    [[ -z $ssid || -n ${seen[$ssid]:-} ]] && continue
    seen[$ssid]=1
    SSIDS+=("$ssid")
    SECS+=("$sec")
    ACTIVE+=("$([[ $inuse == '*' ]] && echo 1)")
    local bars='󰤟' lock='' mark=''
    ((signal >= 25)) && bars='󰤢'
    ((signal >= 50)) && bars='󰤥'
    ((signal >= 75)) && bars='󰤨'
    [[ -n $sec && $sec != -- ]] && lock='  󰌾'
    [[ $inuse == '*' ]] && mark='  ✓'
    LINES+=("$bars  $ssid$lock$mark")
  done < <(nmcli -t -e no -f IN-USE,SIGNAL,SECURITY,SSID dev wifi list --rescan no |
    sort -t: -k1,1r -k2,2nr)
}

known() { nmcli -t -e no -f NAME,TYPE connection show | grep -Fxq -- "$1:802-11-wireless"; }

connect() {
  local ssid=$1 sec=$2 out pass rc
  if known "$ssid"; then
    out=$(nmcli connection up id "$ssid" 2>&1)
    rc=$?
  elif [[ -z $sec || $sec == -- ]]; then
    out=$(nmcli dev wifi connect "$ssid" 2>&1)
    rc=$?
  else
    pass=$("$(dirname -- "$0")/menu.sh" --id wifi --header "󰌾  $ssid" --password --prompt '󰌾  ' --placeholder Password --lines 0 </dev/null) || return 0
    [[ -z $pass ]] && return 0
    out=$(nmcli dev wifi connect "$ssid" password "$pass" 2>&1)
    rc=$?
  fi
  if ((rc == 0)); then
    notify "Connected to $ssid"
  else
    notify "Could not connect to $ssid: ${out##*Error: }"
  fi
}

disconnect() {
  local dev out
  dev=$(active_device)
  [[ -z $dev ]] && return 0
  if out=$(nmcli dev disconnect "$dev" 2>&1); then
    notify "Disconnected from $1"
  else
    notify "Could not disconnect: $out"
  fi
}

entries() { # [scanning]
  local i
  if radio_on; then
    printf '%s\t%s\n' '󰤮  Wi-Fi off' radio
    for i in "${!SSIDS[@]}"; do printf '%s\tnet:%s\n' "${LINES[i]}" "${SSIDS[i]}"; done
    [[ ${1:-} == scanning ]] && printf '%s\t%s\n' '󰑐  Scanning…' scanning
  else
    printf '%s\t%s\n' '󰤨  Wi-Fi on' radio
  fi
  return 0
}

main() {
  case ${1:-} in
    --list | --scan)
      # --rescan yes waits for the scan.
      [[ $1 == --scan ]] && nmcli -t dev wifi list --rescan yes >/dev/null 2>&1
      radio_on && load_networks
      if [[ $1 == --list ]]; then entries | cut -f1; else entries; fi
      return 0
      ;;
  esac
  "$(dirname -- "$0")/menu.sh" --claim wifi || return 0
  local key i
  if radio_on; then
    load_networks
    key=$(entries scanning | menu --refresh "'$0' --scan") || return 0
  else
    key=$(entries | menu) || return 0
  fi
  case $key in
    radio)
      if radio_on; then
        nmcli radio wifi off && notify "Wi-Fi off"
      else
        nmcli radio wifi on && notify "Wi-Fi on"
      fi
      ;;
    net:*)
      SSIDS=() SECS=() ACTIVE=() LINES=()
      load_networks # the scan may have changed the list since it opened
      for i in "${!SSIDS[@]}"; do
        [[ ${SSIDS[i]} == "${key#net:}" ]] || continue
        if [[ -n ${ACTIVE[i]} ]]; then
          disconnect "${SSIDS[i]}"
        else
          connect "${SSIDS[i]}" "${SECS[i]}"
        fi
        return 0
      done
      ;;
  esac
}

main "$@"
