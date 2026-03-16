#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")"
. ./dashboard_lib.sh

refresh_interval=10
use_color=auto
run_once=0

usage() {
  cat <<'EOF'
Usage: ./system.sh [options]

Options:
  -i, --interval SEC   Refresh interval in seconds (default: 10)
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
root_disk=$(detect_root_physical_disk)

render_system() {
  local now top_out cpu_total cpu_value
  local disk_size disk_used disk_avail disk_pct disk_value
  local disk_read_before disk_write_before disk_read_total disk_write_total
  local disk_read_rate_bytes disk_write_rate_bytes disk_read_human disk_write_human
  local disk_io_pct disk_io_value disk_sample

  now=$(date '+%Y-%m-%d %H:%M:%S')
  top_out=$(get_top_snapshot)
  cpu_total=$(get_cpu_total_pct "$top_out")
  cpu_value=$(get_cpu_breakdown "$top_out")
  IFS=$'\t' read -r disk_size disk_used disk_avail disk_pct <<< "$(get_disk_usage_snapshot)"

  disk_sample=$(get_disk_totals "$root_disk")
  disk_read_before=$(printf "%s\n" "$disk_sample" | awk -F'\t' 'NR==1 {print $1+0}')
  disk_write_before=$(printf "%s\n" "$disk_sample" | awk -F'\t' 'NR==1 {print $2+0}')
  sleep 1
  disk_sample=$(get_disk_totals "$root_disk")
  disk_read_total=$(printf "%s\n" "$disk_sample" | awk -F'\t' 'NR==1 {print $1+0}')
  disk_write_total=$(printf "%s\n" "$disk_sample" | awk -F'\t' 'NR==1 {print $2+0}')
  disk_read_rate_bytes=$(( disk_read_total - disk_read_before ))
  if [[ "$disk_read_rate_bytes" -lt 0 ]]; then disk_read_rate_bytes=0; fi
  disk_write_rate_bytes=$(( disk_write_total - disk_write_before ))
  if [[ "$disk_write_rate_bytes" -lt 0 ]]; then disk_write_rate_bytes=0; fi
  disk_read_human=$(rate_to_human "$disk_read_rate_bytes")
  disk_write_human=$(rate_to_human "$disk_write_rate_bytes")
  disk_io_pct=$(rate_to_percent "$(( disk_read_rate_bytes + disk_write_rate_bytes ))" 209715200)

  disk_value="${disk_used} used of ${disk_size} | ${disk_avail} free"
  disk_io_value="Read ${disk_read_human} ($(bytes_to_human "$disk_read_total") total) | Write ${disk_write_human} ($(bytes_to_human "$disk_write_total") total)"

  if [[ $run_once -eq 0 ]]; then
    printf '\033[2J\033[H'
  fi

  printf "%s%s%s%s SYSTEM DASHBOARD %s\n" "$c_bg" "$c_bold" "$c_white" " " "$c_reset"
  printf "%sDisk:%s %s    %sUpdated:%s %s    %sRefresh:%s every %ss\n" \
    "$c_dim" "$c_reset" "$root_disk" "$c_dim" "$c_reset" "$now" "$c_dim" "$c_reset" "$refresh_interval"
  echo

  render_metric "CPU Total" "$cpu_value" "$cpu_total"
  render_metric "Disk Used" "$disk_value" "$disk_pct"
  render_metric "Disk I/O" "$disk_io_value" "$disk_io_pct"
  echo

  if awk -v p="$cpu_total" 'BEGIN{ exit !(p >= 80.0) }'; then
    printf "%sHint:%s CPU is the current bottleneck.\n" "$c_dim" "$c_reset"
  elif awk -v p="$disk_io_pct" 'BEGIN{ exit !(p >= 25.0) }'; then
    printf "%sHint:%s Disk activity is elevated on %s.\n" "$c_dim" "$c_reset" "$root_disk"
  else
    printf "%sHint:%s CPU and disk activity look stable.\n" "$c_dim" "$c_reset"
  fi
}

while :; do
  render_system
  if [[ "$run_once" -eq 1 ]]; then
    break
  fi
  sleep "$refresh_interval"
done
