#!/usr/bin/env bash
# Wi-Fi menu for Waybar: fuzzel over nmcli, result via notify-send.
#   wifi.sh          open the menu: known networks at once and a Scanning… row;
#                    the menu reopens with the scan's results (menu.sh --refresh)
#   wifi.sh --list   print the menu entries and exit (no fuzzel, no changes)
#   wifi.sh --scan   scan, then print the entries with their keys (for --refresh)
#   wifi.sh panel [--scan]   everything the popup (popup/Wifi.qml) shows, as JSON
#   wifi.sh radio|connect <ssid> [password]|disconnect|forget <ssid>   popup actions
# Without Quickshell the menu is fuzzel; with it, the popup (menu.sh --popup).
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

# The popup's data: radio, the connection in use (Wi-Fi or Ethernet) with its
# details, and the networks in range (known ones marked).
panel() {
  [[ ${1:-} == --scan ]] && nmcli -t dev wifi list --rescan yes >/dev/null 2>&1
  local route dev type ip prefix gw known nets wifi
  route=$(ip -j route get 1.1.1.1 2>/dev/null) || route='[{}]'
  dev=$(jq -r '.[0].dev // ""' <<<"$route")
  gw=$(jq -r '.[0].gateway // ""' <<<"$route")
  type=$(nmcli -t -g GENERAL.TYPE dev show "$dev" 2>/dev/null)
  read -r ip prefix < <(ip -j -4 addr show dev "$dev" 2>/dev/null | jq -r '.[0].addr_info[0] | "\(.local // "") \(.prefixlen // "")"')
  known=$(nmcli -t -e no -f NAME,TYPE connection show 2>/dev/null | sed -n 's/:802-11-wireless$//p' | jq -R -s -c 'split("\n") | map(select(. != ""))')
  nets=$(nmcli -t -e no -f IN-USE,SIGNAL,SECURITY,FREQ,SSID dev wifi list --rescan no 2>/dev/null |
    jq -R -s -c 'split("\n") | map(select(. != "") | capture("^(?<inuse>[^:]*):(?<signal>[0-9]*):(?<sec>[^:]*):(?<freq>[^:]*):(?<ssid>.*)$"))
      | map(select(.ssid != "")) | group_by(.ssid) | map(sort_by(.inuse != "*", -(.signal | tonumber? // 0))[0])
      | map({ssid, signal: (.signal | tonumber? // 0), secure: (.sec != "" and .sec != "--"), freq, active: (.inuse == "*")})')
  wifi=$(nmcli radio wifi 2>/dev/null)
  jq -n -c --arg radio "$wifi" --arg dev "$dev" --arg type "$type" --arg ip "$ip" --arg prefix "$prefix" \
    --arg gw "$gw" --argjson known "${known:-[]}" --argjson nets "${nets:-[]}" '
    {radio: ($radio == "enabled"),
     link: {dev: $dev, type: (if $type == "802-11-wireless" or $type == "wifi" then "wifi" elif $type == "ethernet" then "ethernet" else $type end),
            ip: $ip, prefix: $prefix, gateway: $gw},
     networks: ($nets | map(. + {known: (.ssid as $s | $known | index($s) != null)})
       | sort_by((.active | not), (.known | not), -.signal))}'
}

main() {
  case ${1:-} in
    panel) panel "${2:-}"; return ;;
    radio)
      if radio_on; then nmcli radio wifi off; else nmcli radio wifi on; fi
      return
      ;;
    connect)
      local out
      if known "$2"; then
        out=$(nmcli connection up id "$2" 2>&1)
      elif [[ -n ${3:-} ]]; then
        out=$(nmcli dev wifi connect "$2" password "$3" 2>&1)
      else
        out=$(nmcli dev wifi connect "$2" 2>&1)
      fi || { echo "${out##*Error: }"; return 1; }
      return 0
      ;;
    disconnect)
      local dev
      dev=$(active_device)
      [[ -n $dev ]] && nmcli dev disconnect "$dev" >/dev/null
      return
      ;;
    forget) nmcli connection delete id "$2" >/dev/null; return ;;
    --list | --scan)
      # --rescan yes waits for the scan.
      [[ $1 == --scan ]] && nmcli -t dev wifi list --rescan yes >/dev/null 2>&1
      radio_on && load_networks
      if [[ $1 == --list ]]; then entries | cut -f1; else entries; fi
      return 0
      ;;
  esac
  command -v qs >/dev/null && exec "$(dirname -- "$0")/menu.sh" --popup wifi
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
