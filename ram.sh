#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")"
. ./dashboard_lib.sh

top_n=7
show_processes=0
refresh_interval=10
use_color=auto
run_once=0

usage() {
  cat <<'EOF'
Usage: ./ram.sh [options]

Options:
  -n, --top N          Show top N apps/processes (default: 7)
  -p, --processes      Also show top individual processes
  -i, --interval SEC   Refresh interval in seconds (default: 10)
      --once           Render once and exit
      --no-color       Disable ANSI colors
  -h, --help           Show this help
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    -n|--top)
      shift
      if [[ $# -eq 0 || ! "$1" =~ ^[0-9]+$ || "$1" -le 0 ]]; then
        echo "Invalid value for --top. Expected a positive integer." >&2
        exit 1
      fi
      top_n="$1"
      ;;
    -p|--processes)
      show_processes=1
      ;;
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

render_ram() {
  local now top_out total_bytes used_bytes unused_bytes used_pct total_human
  local pressure_status pressure_line pressure_color swap_used_bytes memory_value
  local apps_data procs_data line

  now=$(date '+%Y-%m-%d %H:%M:%S')
  top_out=$(get_top_snapshot)
  IFS=$'\t' read -r total_bytes used_bytes unused_bytes used_pct total_human <<< "$(get_memory_snapshot "$top_out")"

  pressure_status="Unknown"
  pressure_line="Unavailable"
  while IFS= read -r line; do
    if [[ "$pressure_status" == "Unknown" ]]; then
      pressure_status="$line"
    else
      pressure_line="$line"
      break
    fi
  done < <(get_memory_pressure "$total_bytes")
  pressure_color=$(color_for_pressure "$pressure_status")

  swap_used_bytes=$(get_swap_used_bytes)
  if [[ "$swap_used_bytes" -gt 0 && "$pressure_line" != *"Swap used:"* ]]; then
    pressure_line="${pressure_line}, Swap used: $(bytes_to_human "$swap_used_bytes")"
  fi
  memory_value="$(bytes_to_human "$used_bytes") used of ${total_human} | $(bytes_to_human "$unused_bytes") free | $(bytes_to_human "$swap_used_bytes") swap"

  if [[ $run_once -eq 0 ]]; then
    printf '\033[2J\033[H'
  fi

  printf "%s%s%s%s RAM DASHBOARD %s\n" "$c_bg" "$c_bold" "$c_white" " " "$c_reset"
  printf "%sUpdated:%s %s    %sRefresh:%s every %ss    %sExit:%s Ctrl+C\n" \
    "$c_dim" "$c_reset" "$now" "$c_dim" "$c_reset" "$refresh_interval" "$c_dim" "$c_reset"
  echo

  render_metric "Memory" "$memory_value" "$used_pct"
  echo
  printf "%sPressure:%s %s%s%s\n" "$c_dim" "$c_reset" "$pressure_color" "$pressure_status" "$c_reset"
  printf "%sDetails:%s %s\n" "$c_dim" "$c_reset" "$pressure_line"

  if awk -v p="$used_pct" 'BEGIN{ exit !(p >= 90.0) }'; then
    printf "%sHint:%s Memory is tight. Start with the top apps below.\n" "$c_dim" "$c_reset"
  elif awk -v p="$used_pct" 'BEGIN{ exit !(p >= 75.0) }'; then
    printf "%sHint:%s RAM use is elevated. Browsers and Electron apps are the usual first wins.\n" "$c_dim" "$c_reset"
  else
    printf "%sHint:%s Memory headroom looks stable.\n" "$c_dim" "$c_reset"
  fi

  echo
  printf "%sTop %s Apps By Combined RAM%s\n" "$c_bold" "$top_n" "$c_reset"
  printf "%-4s %-28s %12s %10s %s\n" "Rank" "App" "RAM" "% Total" "Share"
  apps_data=$(collect_top_apps "$total_bytes" "$top_n")
  if [[ -n "$apps_data" ]]; then
    while IFS=$'\t' read -r rank app ram pct; do
      [[ -n "$rank" ]] || continue
      printf "%-4s %-28.28s %12s %9.2f%% %s%s%s\n" \
        "$rank" "$app" "$ram" "$pct" \
        "$(color_for_percent "$pct")" "$(print_table_bar "$pct")" "$c_reset"
    done <<< "$apps_data"
  fi

  if [[ "$show_processes" -eq 1 ]]; then
    echo
    printf "%sTop %s Individual Processes%s\n" "$c_bold" "$top_n" "$c_reset"
    printf "%-6s %-28s %12s %10s\n" "PID" "Process" "RAM" "% Total"
    procs_data=$(collect_top_processes "$total_bytes" "$top_n")
    if [[ -n "$procs_data" ]]; then
      while IFS=$'\t' read -r pid name ram pct; do
        [[ -n "$pid" ]] || continue
        printf "%-6s %-28.28s %12s %9.2f%%\n" "$pid" "$name" "$ram" "$pct"
      done <<< "$procs_data"
    fi
  fi
}

while :; do
  render_ram
  if [[ "$run_once" -eq 1 ]]; then
    break
  fi
  sleep "$refresh_interval"
done
