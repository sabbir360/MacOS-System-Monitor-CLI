#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")"
. ./dashboard_lib.sh

refresh_interval=0.3
use_color=auto
run_once=0

usage() {
  cat <<'EOF'
Usage: ./network.sh [options]

Options:
  -i, --interval SEC   Refresh interval in seconds (default: 0.3)
      --once           Render once and exit
      --no-color       Disable ANSI colors
  -h, --help           Show this help
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    -i|--interval)
      shift
      if [[ $# -eq 0 || ! "$1" =~ ^[0-9]+([.][0-9]+)?$ ]]; then
        echo "Invalid value for --interval. Expected a positive number." >&2
        exit 1
      fi
      refresh_interval="$1"
      ;;
    --once)
      run_once=1
      ;;
    --no-color)
      use_color=never
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "Unknown option: $1" >&2
      usage >&2
      exit 1
      ;;
  esac
  shift
done

setup_colors
default_iface=$(detect_default_interface)

render_network() {
  local now top_out net_line net_in_field net_out_field
  local down_rate_bytes up_rate_bytes down_rate_human up_rate_human net_pct
  local network_sample net_value

  now=$(date '+%Y-%m-%d %H:%M:%S')
  top_out=$(get_top_snapshot)
  net_line=$(printf "%s\n" "$top_out" | awk '/^Networks:/ {print; exit}')
  net_in_field=$(printf "%s\n" "$net_line" | awk -F'packets: ' '{print $2}' | awk -F' in' '{print $1}' | awk -F'/' '{print $2}')
  net_out_field=$(printf "%s\n" "$net_line" | awk -F' in, ' '{print $2}' | awk -F' out' '{print $1}' | awk -F'/' '{print $2}')

  network_sample=$(get_live_network_rates "$default_iface")
  down_rate_bytes=$(printf "%s\n" "$network_sample" | awk -F'\t' 'NR==1 {print $1+0}')
  up_rate_bytes=$(printf "%s\n" "$network_sample" | awk -F'\t' 'NR==1 {print $2+0}')
  down_rate_human=$(rate_to_human "$down_rate_bytes")
  up_rate_human=$(rate_to_human "$up_rate_bytes")
  net_pct=$(rate_to_percent "$(( down_rate_bytes + up_rate_bytes ))" 104857600)
  net_value="Down ${down_rate_human} (${net_in_field:-0B} total) | Up ${up_rate_human} (${net_out_field:-0B} total)"

  if [[ $run_once -eq 0 ]]; then
    printf '\033[2J\033[H'
  fi

  printf "%s%s%s%s NETWORK DASHBOARD %s\n" "$c_bg" "$c_bold" "$c_white" " " "$c_reset"
  printf "%sInterface:%s %s    %sUpdated:%s %s    %sRefresh:%s every %ss\n" \
    "$c_dim" "$c_reset" "$default_iface" "$c_dim" "$c_reset" "$now" "$c_dim" "$c_reset" "$refresh_interval"
  echo

  printf "%s%s%s %s %sDownload%s %s  %sUpload%s %s\n" \
    "$c_cyan" "$(pad_right "Network")" "$c_reset" \
    "$(percent_bar "$net_pct" 14)" \
    "$c_blue" "$c_reset" "$down_rate_human" \
    "$c_magenta" "$c_reset" "$up_rate_human"
  printf "  %s\n" "$net_value"
  echo

  if awk -v p="$net_pct" 'BEGIN{ exit !(p >= 40.0) }'; then
    printf "%sHint:%s Traffic is active right now on %s.\n" "$c_dim" "$c_reset" "$default_iface"
  else
    printf "%sHint:%s Traffic is currently light. This row updates every refresh.\n" "$c_dim" "$c_reset"
  fi
}

while :; do
  render_network
  if [[ "$run_once" -eq 1 ]]; then
    break
  fi
  sleep "$refresh_interval"
done
