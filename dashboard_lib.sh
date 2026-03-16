#!/usr/bin/env bash

bytes_to_human() {
  awk -v b="${1:-0}" 'BEGIN{
    if (b>=1099511627776) {printf "%.1fT", b/1099511627776; exit}
    if (b>=1073741824)    {printf "%.1fG", b/1073741824; exit}
    if (b>=1048576)       {printf "%.1fM", b/1048576; exit}
    if (b>=1024)          {printf "%.1fK", b/1024; exit}
    printf "%dB", b
  }'
}

rate_to_human() {
  local bytes="${1:-0}"
  printf "%s/s" "$(bytes_to_human "$bytes")"
}

rate_to_percent() {
  local bytes="${1:-0}"
  local ceiling="${2:-104857600}"
  awk -v b="$bytes" -v c="$ceiling" 'BEGIN{
    if (c <= 0) c = 1
    p = (b * 100.0) / c
    if (p < 0) p = 0
    if (p > 100) p = 100
    printf "%.1f", p
  }'
}

parse_size_to_bytes() {
  local s="${1:-0}"
  awk -v s="$s" 'BEGIN{
    gsub(/[ ,]/,"",s)
    if (s=="") { print 0; exit }
    nlen=length(s)
    unit=substr(s,nlen,1)
    if (unit ~ /[KkMmGgTtBb]/) {
      num=substr(s,1,nlen-1)+0.0
      if (unit ~ /[Bb]/) mult=1
      else if (unit ~ /[Kk]/) mult=1024
      else if (unit ~ /[Mm]/) mult=1024*1024
      else if (unit ~ /[Gg]/) mult=1024*1024*1024
      else if (unit ~ /[Tt]/) mult=1024*1024*1024*1024
    } else {
      num=s+0.0
      mult=1
    }
    bytes=num*mult
    if (bytes<0) bytes=0
    printf "%d\n", int(bytes+0.5)
  }'
}

supports_color() {
  [[ -t 1 ]] || return 1
  [[ "${TERM:-}" != "dumb" ]] || return 1
  return 0
}

setup_colors() {
  if [[ "${use_color:-auto}" == "never" || -n "${NO_COLOR:-}" ]]; then
    c_reset=""
    c_bold=""
    c_dim=""
    c_red=""
    c_green=""
    c_yellow=""
    c_blue=""
    c_magenta=""
    c_cyan=""
    c_white=""
    c_bg=""
  else
    if supports_color; then
      c_reset=$'\033[0m'
      c_bold=$'\033[1m'
      c_dim=$'\033[2m'
      c_red=$'\033[38;5;203m'
      c_green=$'\033[38;5;78m'
      c_yellow=$'\033[38;5;221m'
      c_blue=$'\033[38;5;81m'
      c_magenta=$'\033[38;5;213m'
      c_cyan=$'\033[38;5;87m'
      c_white=$'\033[38;5;231m'
      c_bg=$'\033[48;5;235m'
    else
      c_reset=""
      c_bold=""
      c_dim=""
      c_red=""
      c_green=""
      c_yellow=""
      c_blue=""
      c_magenta=""
      c_cyan=""
      c_white=""
      c_bg=""
    fi
  fi
}

color_for_percent() {
  local pct="${1:-0}"
  if awk -v p="$pct" 'BEGIN{ exit !(p >= 90.0) }'; then
    printf "%s" "$c_red"
  elif awk -v p="$pct" 'BEGIN{ exit !(p >= 75.0) }'; then
    printf "%s" "$c_yellow"
  else
    printf "%s" "$c_green"
  fi
}

color_for_pressure() {
  case "${1:-Unknown}" in
    High) printf "%s" "$c_red" ;;
    Medium) printf "%s" "$c_yellow" ;;
    Normal) printf "%s" "$c_green" ;;
    *) printf "%s" "$c_magenta" ;;
  esac
}

percent_bar() {
  local pct="${1:-0}"
  local width="${2:-24}"
  local fill empty i
  fill=$(awk -v p="$pct" -v w="$width" 'BEGIN{
    f=int((p*w)/100 + 0.5)
    if (f<0) f=0
    if (f>w) f=w
    print f
  }')
  empty=$(( width - fill ))
  printf "|"
  for ((i=0; i<fill; i++)); do printf "#"; done
  for ((i=0; i<empty; i++)); do printf "."; done
  printf "|"
}

pad_right() {
  printf "%-18s" "$1"
}

render_metric() {
  local label="$1"
  local value="$2"
  local pct="$3"
  local color
  color=$(color_for_percent "$pct")
  printf "%s%s%s %s %s%5.1f%%%s\n" \
    "$c_cyan" "$(pad_right "$label")" "$c_reset" \
    "$(percent_bar "$pct" 22)" \
    "$color" "$pct" "$c_reset"
  printf "  %s\n" "$value"
}

print_table_bar() {
  local pct="$1"
  local width=14
  local fill empty i
  fill=$(awk -v p="$pct" -v w="$width" 'BEGIN{
    f=int((p*w)/100 + 0.5)
    if (f<0) f=0
    if (f>w) f=w
    print f
  }')
  empty=$(( width - fill ))
  for ((i=0; i<fill; i++)); do printf "#"; done
  for ((i=0; i<empty; i++)); do printf "."; done
}

detect_default_interface() {
  local iface
  iface=$(route -n get default 2>/dev/null | awk '/interface:/{print $2; exit}')
  if [[ -z "$iface" ]]; then
    iface="en0"
  fi
  printf "%s\n" "$iface"
}

detect_root_physical_disk() {
  local physical_store whole
  physical_store=$(diskutil info / 2>/dev/null | awk -F': *' '/APFS Physical Store:/{print $2; exit}')
  if [[ -n "$physical_store" ]]; then
    printf "%s\n" "$(printf "%s\n" "$physical_store" | sed 's/s[0-9].*$//')"
    return
  fi

  whole=$(diskutil info / 2>/dev/null | awk -F': *' '/Part of Whole:/{print $2; exit}')
  if [[ -n "$whole" ]]; then
    printf "%s\n" "$whole"
    return
  fi

  printf "disk0\n"
}

get_live_network_rates() {
  local iface="$1"
  local sample
  sample=$(netstat -w 1 -b -I "$iface" 2>/dev/null | awk 'NR==3 {print; exit}' || true)
  if [[ -n "$sample" ]]; then
    awk '{print $3 "\t" $6}' <<< "$sample"
  else
    printf "0\t0\n"
  fi
}

get_disk_totals() {
  local disk="$1"
  ioreg -r -c IOBlockStorageDriver -l 2>/dev/null \
  | awk -v disk="$disk" '
      BEGIN { RS=""; FS="\n" }
      $0 ~ "\"BSD Name\" = \"" disk "\"" {
        stats_line = ""
        for (i = 1; i <= NF; i++) {
          if ($i ~ /"Statistics" = /) {
            stats_line = $i
            break
          }
        }
        read_v = stats_line
        write_v = stats_line
        gsub(/.*"Bytes \(Read\)"=/, "", read_v)
        sub(/[^0-9].*/, "", read_v)
        gsub(/.*"Bytes \(Write\)"=/, "", write_v)
        sub(/[^0-9].*/, "", write_v)
        if (read_v != "" && write_v != "") {
          printf "%s\t%s\n", read_v, write_v
          exit
        }
      }
    '
}

get_top_snapshot() {
  top -l 1 -n 0 2>/dev/null
}

get_total_ram_bytes() {
  sysctl -n hw.memsize
}

get_cpu_total_pct() {
  local top_out="$1"
  local cpu_line cpu_user cpu_sys cpu_idle
  cpu_line=$(printf "%s\n" "$top_out" | awk '/^CPU usage:/ {print; exit}')
  cpu_user=$(printf "%s\n" "$cpu_line" | awk -F'[:,%]' '{gsub(/ /,"",$2); print $2+0}')
  cpu_sys=$(printf "%s\n" "$cpu_line" | awk -F'[:,%]' '{gsub(/ /,"",$4); print $4+0}')
  cpu_idle=$(printf "%s\n" "$cpu_line" | awk -F'[:,%]' '{gsub(/ /,"",$6); print $6+0}')
  awk -v u="$cpu_user" -v s="$cpu_sys" -v i="$cpu_idle" 'BEGIN{
    total=u+s
    if (total<=0 && i>0) total=100-i
    printf "%.1f", total
  }'
}

get_cpu_breakdown() {
  local top_out="$1"
  local cpu_line cpu_user cpu_sys cpu_idle
  cpu_line=$(printf "%s\n" "$top_out" | awk '/^CPU usage:/ {print; exit}')
  cpu_user=$(printf "%s\n" "$cpu_line" | awk -F'[:,%]' '{gsub(/ /,"",$2); print $2+0}')
  cpu_sys=$(printf "%s\n" "$cpu_line" | awk -F'[:,%]' '{gsub(/ /,"",$4); print $4+0}')
  cpu_idle=$(printf "%s\n" "$cpu_line" | awk -F'[:,%]' '{gsub(/ /,"",$6); print $6+0}')
  printf "%s%% user | %s%% system | %s%% idle\n" "$cpu_user" "$cpu_sys" "$cpu_idle"
}

get_memory_snapshot() {
  local top_out="$1"
  local total_bytes pagesize physmem_line used_field unused_field used_bytes unused_bytes used_pct
  total_bytes=$(get_total_ram_bytes)
  physmem_line=$(printf "%s\n" "$top_out" | awk 'BEGIN{found=0} /^PhysMem/ && !found {print; found=1}')
  used_field=$(echo "$physmem_line" | awk '{ for(i=1;i<=NF;i++){ if($i=="used" || $i=="used.") {print $(i-1); exit} } }')
  unused_field=$(echo "$physmem_line" | awk '{ for(i=1;i<=NF;i++){ if($i=="unused" || $i=="unused." || $i=="free" || $i=="free.") {print $(i-1); exit} } }')
  used_field=$(echo "${used_field:-0}" | tr -d '(),')
  unused_field=$(echo "${unused_field:-0}" | tr -d '(),')
  used_bytes=$(parse_size_to_bytes "${used_field:-0}")
  unused_bytes=$(parse_size_to_bytes "${unused_field:-0}")

  if [[ -z "$physmem_line" || ( "$used_bytes" -eq 0 && "$unused_bytes" -eq 0 ) ]]; then
    pagesize=$(sysctl -n hw.pagesize)
    eval "$(vm_stat | awk -v ps="$pagesize" '
      /Pages free/                 {gsub(/\./,"",$3); free=$3*ps}
      /Pages speculative/          {gsub(/\./,"",$3); spec=$3*ps}
      /Pages wired down/           {gsub(/\./,"",$4); wired=$4*ps}
      /Pages active/               {gsub(/\./,"",$3); active=$3*ps}
      /Pages inactive/             {gsub(/\./,"",$3); inactive=$3*ps}
      /Pages occupied by compressor/ {gsub(/\./,"",$5); comp=$5*ps}
      END {
        if (free=="") free=0
        if (spec=="") spec=0
        if (wired=="") wired=0
        if (active=="") active=0
        if (inactive=="") inactive=0
        if (comp=="") comp=0
        printf "vm_free=%d\n", free+spec
        printf "vm_used=%d\n", wired+active+inactive+comp
      }')"
    used_bytes=${vm_used:-0}
    unused_bytes=${vm_free:-0}
  fi

  used_pct=$(awk -v u="$used_bytes" -v t="$total_bytes" 'BEGIN{
    if(t>0){ printf "%.1f", (u*100.0)/t } else { print "0.0" }
  }')
  printf "%s\t%s\t%s\t%s\t%s\n" "$total_bytes" "$used_bytes" "$unused_bytes" "$used_pct" "$(bytes_to_human "$total_bytes")"
}

get_memory_pressure() {
  local total_bytes="$1"
  local status="Unknown"
  local line="Unavailable"
  local pagesize reclaimable_bytes reclaimable_pct compressor_bytes

  if command -v memory_pressure >/dev/null 2>&1; then
    local mp_out mp_summary
    mp_out=$(memory_pressure 2>/dev/null || true)
    mp_summary=$(printf "%s\n" "$mp_out" | awk '
      /System-wide memory free percentage:/ {
        free=$NF
        gsub(/[^0-9.]/, "", free)
      }
      /Pages used by compressor:/ {
        comp=$(NF-1)
        gsub(/[^0-9]/, "", comp)
      }
      /Swap I\/O:/ {
        swap=$NF
        gsub(/[^0-9.]/, "", swap)
      }
      END {
        if (free != "") {
          if (free+0 <= 5) status="High"
          else if (free+0 <= 12) status="Medium"
          else status="Normal"
          printf "Status: %s, Free memory: %s%%", status, free
          if (comp != "") printf ", Compressor pages: %s", comp
          if (swap != "") printf ", Swap I/O: %s", swap
        }
      }')
    if [[ -n "$mp_summary" ]]; then
      status=$(printf "%s\n" "$mp_summary" | awk -F'Status: ' '{print $2}' | awk -F',' '{print $1}')
      line="$mp_summary"
    fi
  fi

  if [[ "$status" == "Unknown" ]]; then
    pagesize=$(sysctl -n hw.pagesize)
    eval "$(vm_stat | awk -v ps="$pagesize" '
      /Pages free/                   {gsub(/\./,"",$3); free_only=$3*ps}
      /Pages speculative/            {gsub(/\./,"",$3); spec=$3*ps}
      /Pages occupied by compressor/ {gsub(/\./,"",$5); comp=$5*ps}
      END {
        if (free_only=="") free_only=0
        if (spec=="") spec=0
        if (comp=="") comp=0
        printf "vm_free_only=%d\n", free_only
        printf "vm_spec=%d\n", spec
        printf "vm_comp=%d\n", comp
      }')"
    compressor_bytes=${vm_comp:-0}
    reclaimable_bytes=$(( ${vm_free_only:-0} + ${vm_spec:-0} ))
    reclaimable_pct=$(awk -v f="$reclaimable_bytes" -v t="$total_bytes" 'BEGIN{
      if(t>0){ printf "%.1f", (f*100.0)/t } else { print "0.0" }
    }')
    if awk -v p="$reclaimable_pct" 'BEGIN{ exit !(p <= 5.0) }'; then
      status="High"
    elif awk -v p="$reclaimable_pct" 'BEGIN{ exit !(p <= 12.0) }'; then
      status="Medium"
    else
      status="Normal"
    fi
    line="Status: ${status}, Reclaimable free: ${reclaimable_pct}%"
    if [[ "$compressor_bytes" -gt 0 ]]; then
      line+=", Compressed: $(bytes_to_human "$compressor_bytes")"
    fi
  fi

  printf "%s\n%s\n" "$status" "$line"
}

collect_top_apps() {
  local total_bytes="$1"
  local top_n="$2"
  local who ps_data

  who=$(id -un 2>/dev/null || true)
  if [[ -z "${who:-}" ]]; then
    who="${USER:-}"
  fi

  ps_data=""
  if [[ -n "$who" ]]; then
    if ps -U "$who" -axo pid,rss,command >/dev/null 2>&1; then
      ps_data=$(ps -U "$who" -axo pid,rss,command)
    elif ps -u "$who" -axo pid,rss,command >/dev/null 2>&1; then
      ps_data=$(ps -u "$who" -axo pid,rss,command)
    fi
  fi
  if [[ -z "$ps_data" ]]; then
    ps_data=$(ps -axo pid,rss,command)
  fi

  printf "%s\n" "$ps_data" \
  | tail -n +2 \
  | awk -v total="$total_bytes" -v who="$who" -v limit="$top_n" '
    function bytes_human(b, out){
      if (b>=1099511627776) {out=sprintf("%.1fT", b/1099511627776); return out}
      if (b>=1073741824)    {out=sprintf("%.1fG", b/1073741824); return out}
      if (b>=1048576)       {out=sprintf("%.1fM", b/1048576); return out}
      if (b>=1024)          {out=sprintf("%.1fK", b/1024); return out}
      return sprintf("%dB", b)
    }
    function basename(p, i, ls){
      ls=0
      for(i=1;i<=length(p);i++) if (substr(p,i,1)=="/") ls=i
      return (ls>0)?substr(p,ls+1):p
    }
    function extract_app_from_cmd(cmd, pos, pre, app, len, start){
      pos = index(cmd, ".app/")
      if (pos>0) {
        pre = pos-1
        while (pre>1 && substr(cmd, pre, 1) != "/") pre--
        start = pre+1
        len = pos - start
        if (len<1) len=1
        app = substr(cmd, start, len)
        return app
      }
      return ""
    }
    {
      if (who=="" && ($0 ~ /(^|[[:space:]])\/System\// || $0 ~ /(launchd|xpcproxy|UserEventAgent|systemstats)/)) next
      rss_kb=$2
      idx = index($0, $3)
      if (idx>0) cmd = substr($0, idx); else cmd=$0
      app = extract_app_from_cmd(cmd)
      if (app=="") {
        token=$3
        tmp = extract_app_from_cmd(token)
        if (tmp!="") app=tmp
        else app=basename(token)
      }
      sub(/ Helper.*/,"",app)
      sub(/ \(Renderer\).*/,"",app)
      gsub(/ Web Content.*/,"",app)
      gsub(/ CP Helper.*/,"",app)
      gsub(/ GPU Process.*/,"",app)
      gsub(/ (Renderer|Utility|Network).*/,"",app)
      if (app=="" || app ~ /^com\.apple\.WebKit/ || app=="WebKit" || cmd ~ /WebKit\.WebContent|WebKit\.GPU/) app="__WEBKIT__"
      rss_bytes = rss_kb * 1024
      sum[app] += rss_bytes
      if (app=="Safari") hasSafari=1
    }
    END {
      if (hasSafari==1 && sum["__WEBKIT__"]>0) {
        sum["Safari"] += sum["__WEBKIT__"]
        delete sum["__WEBKIT__"]
      } else if (sum["__WEBKIT__"]>0) {
        sum["WebKit (Safari)"] = sum["__WEBKIT__"]
        delete sum["__WEBKIT__"]
      }
      n=0
      for (k in sum) if (k!="") apps[++n]=k
      for (i=1; i<=n; i++) {
        max=i
        for (j=i+1; j<=n; j++) if (sum[apps[j]]>sum[apps[max]]) max=j
        tmp=apps[i]; apps[i]=apps[max]; apps[max]=tmp
      }
      shown=(n<limit?n:limit)
      for (i=1; i<=shown; i++) {
        k=apps[i]
        pct=(total>0) ? (sum[k]*100.0/total) : 0
        printf "%d\t%s\t%s\t%.2f\n", i, k, bytes_human(sum[k]), pct
      }
    }'
}

collect_top_processes() {
  local total_bytes="$1"
  local top_n="$2"
  local ps_data
  ps_data=$(ps -axo pid,rss,command)
  printf "%s\n" "$ps_data" \
  | tail -n +2 \
  | awk -v total="$total_bytes" -v limit="$top_n" '
    function bytes_human(b, out){
      if (b>=1099511627776) {out=sprintf("%.1fT", b/1099511627776); return out}
      if (b>=1073741824)    {out=sprintf("%.1fG", b/1073741824); return out}
      if (b>=1048576)       {out=sprintf("%.1fM", b/1048576); return out}
      if (b>=1024)          {out=sprintf("%.1fK", b/1024); return out}
      return sprintf("%dB", b)
    }
    function basename(p, i, ls){
      ls=0
      for(i=1;i<=length(p);i++) if (substr(p,i,1)=="/") ls=i
      return (ls>0)?substr(p,ls+1):p
    }
    function extract_app_from_cmd(cmd, pos, pre, app, len, start){
      pos = index(cmd, ".app/")
      if (pos>0) {
        pre = pos-1
        while (pre>1 && substr(cmd, pre, 1) != "/") pre--
        start = pre+1
        len = pos - start
        if (len<1) len=1
        app = substr(cmd, start, len)
        return app
      }
      return ""
    }
    {
      pid=$1
      rss_kb=$2
      idx = index($0, $3)
      if (idx>0) cmd = substr($0, idx); else cmd=$0
      name = extract_app_from_cmd(cmd)
      if (name=="") {
        name = basename($3)
        if (name=="" || name==rss_kb) name = cmd
      }
      rss_bytes = rss_kb * 1024
      proc_pid[++n] = pid
      proc_name[n] = name
      proc_rss[n] = rss_bytes
    }
    END {
      for (i=1; i<=n; i++) {
        max=i
        for (j=i+1; j<=n; j++) if (proc_rss[j]>proc_rss[max]) max=j
        tp=proc_pid[i]; proc_pid[i]=proc_pid[max]; proc_pid[max]=tp
        tn=proc_name[i]; proc_name[i]=proc_name[max]; proc_name[max]=tn
        tr=proc_rss[i]; proc_rss[i]=proc_rss[max]; proc_rss[max]=tr
      }
      shown=(n<limit?n:limit)
      for (i=1; i<=shown; i++) {
        pct=(total>0) ? (proc_rss[i]*100.0/total) : 0
        printf "%s\t%s\t%s\t%.2f\n", proc_pid[i], proc_name[i], bytes_human(proc_rss[i]), pct
      }
    }'
}

get_swap_used_bytes() {
  local swap_line swap_used_field
  swap_line=$(sysctl vm.swapusage 2>/dev/null || true)
  if [[ -n "$swap_line" ]]; then
    swap_used_field=$(printf "%s\n" "$swap_line" | awk -F'used = ' '{print $2}' | awk -F',' '{print $1}')
    swap_used_field=$(echo "${swap_used_field:-0}" | tr -d ' ')
    parse_size_to_bytes "${swap_used_field:-0}"
  else
    printf "0\n"
  fi
}

get_disk_usage_snapshot() {
  local disk_line disk_size disk_used disk_avail disk_pct
  disk_line=$(df -H / | awk 'NR==2 {print}')
  disk_size=$(printf "%s\n" "$disk_line" | awk '{print $2}')
  disk_used=$(printf "%s\n" "$disk_line" | awk '{print $3}')
  disk_avail=$(printf "%s\n" "$disk_line" | awk '{print $4}')
  disk_pct=$(printf "%s\n" "$disk_line" | awk '{gsub(/%/,"",$5); print $5+0}')
  printf "%s\t%s\t%s\t%s\n" "$disk_size" "$disk_used" "$disk_avail" "$disk_pct"
}
