#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")"

usage() {
  cat <<'EOF'
Split dashboards:
  ./ram.sh       RAM view
  ./network.sh   Network view
  ./system.sh    CPU and disk view

Examples:
  ./ram.sh --processes
  ./network.sh
  ./system.sh --once
EOF
}

case "${1:-}" in
  ram)
    shift
    exec ./ram.sh "$@"
    ;;
  network)
    shift
    exec ./network.sh "$@"
    ;;
  system)
    shift
    exec ./system.sh "$@"
    ;;
  ""|-h|--help|help)
    usage
    ;;
  *)
    echo "Unknown dashboard: $1" >&2
    echo >&2
    usage >&2
    exit 1
    ;;
esac
