#!/usr/bin/env bash
# Waybar Tailscale module (custom/tailscale, return-type json): online when BackendState is Running.
set -uo pipefail
offline='{"text":"󰖂","tooltip":"Tailscale offline","class":"offline"}'
command -v tailscale >/dev/null || { echo "$offline"; exit 0; }
json=$(tailscale status --json 2>/dev/null) || { echo "$offline"; exit 0; }
jq -c --argjson off "$offline" '
  if .BackendState == "Running" then
    {text: "󰖂", tooltip: "Tailscale: \(.Self.HostName // "?") \((.Self.TailscaleIPs // [])[0] // "")", class: "online"}
  else $off end' <<<"$json" 2>/dev/null || echo "$offline"
