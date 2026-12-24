#!/usr/bin/env bash
# Waybar Tailscale module (custom/tailscale), like Omarchy's Tailscale widget:
#   tailscale.sh          status JSON for the bar (online when BackendState is Running)
#   tailscale.sh icon     the bar icon (image#tailscale): icons/tailscale-on.png or -off.png
#   tailscale.sh menu     fuzzel menu: on/off, exit node, machines (copy IP or name, send files)
#   tailscale.sh toggle   turn Tailscale on or off
#   tailscale.sh --list   print the menu entries and exit (no fuzzel, no changes)
#   tailscale.sh panel    everything the popup (popup/Tailscale.qml) shows, as JSON
#   tailscale.sh exit <ip>|switch <id>|send <machine>   popup actions ("" exit: none)
# Without Quickshell the menu is fuzzel; with it, the popup (menu.sh --popup).
# Actions report through notify-send and refresh the bar (signal 8 in config.jsonc).
set -uo pipefail
# shellcheck source-path=SCRIPTDIR source=wm.sh
. "$(dirname -- "$(readlink -f -- "$0")")/wm.sh"

offline='{"text":"󰖂","tooltip":"Tailscale offline","class":"offline"}'

notify() { notify-send -a Tailscale "Tailscale" "$1"; }
refresh() { pkill -x -RTMIN+8 "$waybar_proc" 2>/dev/null; }
menu() { "$(dirname -- "$0")/menu.sh" --id tailscale --header "$1" --index; }

status_json() { tailscale status --json 2>/dev/null; }

bar() {
  command -v tailscale >/dev/null || { echo "$offline"; return; }
  local json
  json=$(tailscale status --json --peers=false 2>/dev/null) || { echo "$offline"; return; }
  jq -c --argjson off "$offline" '
    if .BackendState == "Running" then
      {text: "󰖂", tooltip: "Tailscale: \(.Self.HostName // "?") \((.Self.TailscaleIPs // [])[0] // "")", class: "online"}
    else $off end' <<<"$json" 2>/dev/null || echo "$offline"
}

running() { [[ $(jq -r .BackendState <<<"$JSON") == Running ]]; }

toggle() {
  local out
  if running; then
    out=$(tailscale down 2>&1) && notify "Off" || notify "Could not turn off: $out"
  else
    # `tailscale up` prints a login URL when the node needs one; open it.
    out=$(timeout 20 tailscale up 2>&1)
    local url
    url=$(grep -oE 'https://login\.tailscale\.com/[^ ]+' <<<"$out" | head -n1)
    if [[ -n $url ]]; then
      xdg-open "$url" >/dev/null 2>&1 &
      notify "Log in in the browser to connect"
    elif tailscale status >/dev/null 2>&1; then
      notify "On"
    else
      notify "Could not turn on: $out"
    fi
  fi
  refresh
}

# Fills LINES (menu text) with KIND (toggle, exit or peer) and ARG (what to act on) per line.
LINES=() KIND=() ARG=()
load() {
  LINES=() KIND=() ARG=()
  if ! running; then
    LINES+=("󰐥  Turn Tailscale on") KIND+=(toggle) ARG+=("")
    return
  fi
  LINES+=("󰐥  Turn Tailscale off") KIND+=(toggle) ARG+=("")
  local current id name online ip dns os
  current=$(jq -r '.ExitNodeStatus.ID // ""' <<<"$JSON")
  if [[ -n $current ]]; then
    LINES+=("󰈂  Stop using the exit node") KIND+=(exit) ARG+=($'\t')
  fi
  while IFS=$'\t' read -r id name online ip; do
    local mark=''
    [[ $id == "$current" ]] && mark='  ✓'
    LINES+=("󰈂  Exit node: $name$([[ $online == true ]] || echo ' (offline)')$mark") KIND+=(exit) ARG+=("$ip"$'\t'"$name")
  done < <(jq -r '[.Peer // {} | .[] | select(.ExitNodeOption)] | sort_by(.DNSName)[]
    | [.ID, (.DNSName | split(".")[0]), .Online, ([.TailscaleIPs[]? | select(test("^[0-9.]+$"))][0] // "")] | @tsv' <<<"$JSON")
  while IFS=$'\t' read -r name online os ip dns; do
    local dot='󰍹'
    [[ $online == true ]] || dot='󰶐'
    LINES+=("$dot  $name  $ip  $os") KIND+=(peer) ARG+=("$name"$'\t'"$ip"$'\t'"$dns")
  done < <(jq -r '[.Peer // {} | .[]] | sort_by((.Online | not), .DNSName)[]
    | [(.DNSName | split(".")[0]), .Online, .OS,
       ([.TailscaleIPs[]? | select(test("^[0-9.]+$"))][0] // ""), (.DNSName | rtrimstr("."))] | @tsv' <<<"$JSON")
}

copy() {
  printf %s "$1" | wl-copy && notify "Copied $1"
}

peer_menu() {
  local name ip dns i
  IFS=$'\t' read -r name ip dns <<<"$1"
  local entries=("󰆏  Copy IP  $ip" "󰆏  Copy name  $dns")
  command -v omarchy-tailscale-send >/dev/null && entries+=("󰒍  Send files")
  i=$(printf '%s\n' "${entries[@]}" | menu "󰍹  $name  ·  $ip") || return 0
  case $i in
    0) copy "$ip" ;;
    1) copy "$dns" ;;
    2) omarchy-tailscale-send "$dns" ;;
  esac
}

open_menu() {
  load
  if [[ ${1:-} == --list ]]; then
    printf '%s\n' "${LINES[@]}"
    return 0
  fi
  local i out header='󰖂  Tailscale  ·  off'
  running && header=$(jq -r '"󰖂  Tailscale  ·  \(.Self.DNSName | split(".")[0])  \((.Self.TailscaleIPs // [])[0] // "")"' <<<"$JSON")
  i=$(printf '%s\n' "${LINES[@]}" | menu "$header") || return 0
  [[ -z $i ]] && return 0
  case ${KIND[i]} in
    toggle) toggle ;;
    exit)
      local ip=${ARG[i]%%$'\t'*} name=${ARG[i]#*$'\t'}
      if out=$(tailscale set --exit-node="$ip" 2>&1); then
        notify "${name:+Exit node: $name}${name:-No exit node}"
      else
        notify "Could not set the exit node: $out"
      fi
      refresh
      ;;
    peer) peer_menu "${ARG[i]}" ;;
  esac
}

# The popup's data: state, this machine, operator, accounts, exit nodes
# (tailnet, then Mullvad from `tailscale exit-node list`) and machines.
panel() {
  local status accounts mullvad prefs
  status=$(tailscale status --json 2>/dev/null) || status='{"BackendState":"NoState"}'
  accounts=$(tailscale switch --list --json 2>/dev/null) || accounts='[]'
  prefs=$(tailscale debug prefs 2>/dev/null) || prefs='{}'
  # Mullvad rows have a country; tailnet nodes show "-". Columns are padded with 2+ spaces.
  mullvad=$(tailscale exit-node list 2>/dev/null | awk -F' {2,}' '
    $2 ~ /^[0-9.]+$/ && $4 != "-" && $4 != "" { printf "%s\t%s\t%s\t%s\n", $2, $3, $4, $5 }' |
    jq -R -s -c 'split("\n") | map(select(. != "") | split("\t") | {ip: .[0], name: (.[1] | split(".")[0]), country: .[2], city: .[3]})')
  jq -c --argjson accounts "$accounts" --argjson mullvad "${mullvad:-[]}" --argjson prefs "$prefs" \
    --arg user "${USER:-}" '
    def short: (. // "" | split(".")[0]);
    def v4: [(.TailscaleIPs // [])[] | select(test("^[0-9.]+$"))][0] // "";
    def v6: [(.TailscaleIPs // [])[] | select(test(":"))][0] // "";
    (.ExitNodeStatus.ID // "") as $exit
    | (.Self.UserID // 0) as $me
    | {
        state: .BackendState,
        authUrl: (.AuthURL // ""),
        operator: (($prefs.OperatorUser // "") == $user),
        fileSharing: ((.Self.CapMap // {}) | has("https://tailscale.com/cap/file-sharing")),
        self: {name: (.Self.DNSName | short), dns: (.Self.DNSName // "" | rtrimstr(".")), ip: (.Self | v4), ipv6: (.Self | v6)},
        tailnet: (.CurrentTailnet.Name // ""),
        accounts: [$accounts[] | {id, name: (.nickname // .account // .tailnet), tailnet, selected}],
        exitNodes: ([.Peer // {} | .[] | select(.ExitNodeOption)
          | {id: .ID, ip: v4, name: (.DNSName | short), online: (.Online // false), active: (.ID == $exit), mullvad: false}]
          | sort_by(.name))
          + [$mullvad[] | . + {id: .ip, online: true, active: false, mullvad: true}],
        peers: ([.Peer // {} | .[]
          | {name: (.DNSName | short), dns: (.DNSName // "" | rtrimstr(".")), ip: v4, ipv6: v6, os: (.OS // ""),
             online: (.Online // false), lastSeen: (.LastSeen // ""), exitNode: (.ID == $exit),
             mine: (.UserID == $me), mullvad: ((.DNSName // "") | test("mullvad"))}
          | select(.mullvad | not)]
          | sort_by((.online | not), .name))
      }' <<<"$status"
}

case ${1:-} in
  "") bar ;;
  icon)
    on=off
    [[ $(bar | jq -r .class) == online ]] && on=on
    echo "$(dirname -- "$(readlink -f -- "$0")")/../icons/tailscale-$on.png"
    ;;
  panel) panel ;;
  exit | switch | send)
    case $1 in
      exit)
        if out=$(tailscale set --exit-node="${2:-}" 2>&1); then
          notify "${2:+Exit node: $2}${2:-No exit node}"
        else
          notify "Could not set the exit node: $out"
        fi
        ;;
      switch) out=$(tailscale switch "$2" 2>&1) || notify "Could not switch: $out" ;;
      send) omarchy-tailscale-send "$2" ;;
    esac
    refresh
    ;;
  menu | --list | toggle)
    command -v tailscale >/dev/null || { notify "tailscale is not installed"; exit 0; }
    JSON=$(status_json) || JSON='{"BackendState":"Stopped"}'
    case $1 in
      toggle) toggle ;;
      menu)
        if command -v qs >/dev/null; then
          exec "$(dirname -- "$0")/menu.sh" --popup tailscale
        fi
        "$(dirname -- "$0")/menu.sh" --claim tailscale && open_menu
        ;;
      --list) open_menu --list ;;
    esac
    ;;
  *)
    echo "usage: ${0##*/} [icon|menu|toggle|--list|panel|exit|switch|send]" >&2
    exit 2
    ;;
esac
