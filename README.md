# Terminal Dashboards

Small Bash dashboards for monitoring RAM, network, CPU, and disk activity on macOS.

## Files

- `run.sh`: launcher for the individual dashboards
- `ram.sh`: RAM usage and top apps/processes
- `network.sh`: live network traffic view
- `system.sh`: CPU, disk usage, and disk I/O view
- `dashboard_lib.sh`: shared helpers used by the dashboards

## Requirements

- macOS
- Bash
- Standard macOS tools used by the scripts, including `top`, `netstat`, `route`, `diskutil`, `ioreg`, `vm_stat`, `ps`, and `sysctl`

These scripts are built around macOS command output and are not expected to work unchanged on Linux or Windows.

## Usage

Run the launcher:

```bash
./run.sh help
./run.sh ram
./run.sh network
./run.sh system
```

Run the scripts directly:

```bash
./ram.sh
./network.sh
./system.sh
```

If the scripts are not executable yet:

```bash
chmod +x run.sh ram.sh network.sh system.sh
```

## Dashboard Options

### RAM

```bash
./ram.sh [options]
```

- `-n, --top N`: show top `N` apps by RAM, default `7`
- `-p, --processes`: also show top individual processes
- `-i, --interval SEC`: refresh interval in seconds, default `10`
- `--once`: render once and exit
- `--no-color`: disable ANSI colors

Examples:

```bash
./ram.sh --processes
./ram.sh --top 10 --interval 5
```

### Network

```bash
./network.sh [options]
```

- `-i, --interval SEC`: refresh interval in seconds, default `0.3`
- `--once`: render once and exit
- `--no-color`: disable ANSI colors

Examples:

```bash
./network.sh
./network.sh --interval 1
```

### System

```bash
./system.sh [options]
```

- `-i, --interval SEC`: refresh interval in seconds, default `10`
- `--once`: render once and exit
- `--no-color`: disable ANSI colors

Examples:

```bash
./system.sh
./system.sh --once
```

## Notes

- `network.sh` detects the default network interface automatically.
- `system.sh` detects the root physical disk automatically.
- `Ctrl+C` stops any dashboard running in refresh mode.
