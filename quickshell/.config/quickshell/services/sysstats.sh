#!/usr/bin/env bash
# One snapshot of system stats as JSON, for the stats panel (ALT + S).
# Run by services/SystemStats.qml every 1.5 s ONLY while the panel is open.
# Counters are cumulative; the panel turns differences into rates.
# Never wakes the RTX 3050: nvidia-smi only runs if the GPU is already awake, and
# rarely enough that an unused GPU can fall asleep again.
#   sysstats.sh first   the first snapshot after opening: also has the counters
#                       from its start ("before"), so rates are known at once
set -u
export LC_ALL=C

json_str() { printf '"%s"' "$(printf '%s' "$1" | sed 's/\\/\\\\/g; s/"/\\"/g')"; }

host=$(cat /proc/sys/kernel/hostname)
kernel=$(cat /proc/sys/kernel/osrelease)
uptime=$(cut -d' ' -f1 /proc/uptime)
load=$(awk '{printf "[%s,%s,%s]", $1, $2, $3}' /proc/loadavg)

# CPU: [busy, total] jiffies for the whole CPU and for each core
read_cpu() { awk '/^cpu/ { busy=$2+$3+$4+$7+$8+$9; total=busy+$5+$6; printf "%s[%d,%d]", (n++ ? "," : ""), busy, total }' /proc/stat; }
# Disk I/O of the disk holding / (sectors read, written)
rootsrc=$(findmnt -rn -o SOURCE / | sed 's/\[.*//')
rootdev=$(lsblk -no PKNAME "$rootsrc" 2>/dev/null | head -1)
read_diskio() { local v; v=$(awk -v d="$rootdev" '$3 == d { printf "[%d,%d]", $6, $10 }' /proc/diskstats); echo "${v:-null}"; }
# Network: interface of the default route, bytes received / sent
iface=$(ip -4 route show default 2>/dev/null | awk '{ for (i=1;i<NF;i++) if ($i=="dev") { print $(i+1); exit } }')
read_net() {
  local v=""
  [[ -n $iface ]] && v=$(awk -v i="$iface:" '$1 == i { printf "{\"iface\":\"%s\",\"rx\":%d,\"tx\":%d}", substr(i,1,length(i)-1), $2, $10 }' /proc/net/dev)
  echo "${v:-null}"
}
before=null
if [[ ${1:-} == first ]]; then
  t0=$EPOCHREALTIME
  before="\"cpu\":[$(read_cpu)],\"diskio\":$(read_diskio),\"net\":$(read_net)"
fi

# Frequency (MHz): average and max over cores
freq=$(cat /sys/devices/system/cpu/cpu*/cpufreq/scaling_cur_freq 2>/dev/null |
       awk '{ s+=$1; if ($1>m) m=$1; n++ } END { if (n) printf "[%d,%d]", s/n/1000, m/1000; else printf "null" }')

# CPU package temperature from the coretemp hwmon (found by name; numbers change).
# Only shown until services/cputemp.sh's first average arrives: a single reading
# is a random snapshot of a sensor that spikes for split seconds.
temp=null
for h in /sys/class/hwmon/hwmon*; do
  if [[ $(cat "$h/name" 2>/dev/null) == coretemp ]]; then
    temp=$(awk '{ printf "%.1f", $1/1000 }' "$h/temp1_input" 2>/dev/null || echo null)
    break
  fi
done

mem=$(awk '/^(MemTotal|MemAvailable|SwapTotal|SwapFree):/ { gsub(":",""); v[$1]=$2 }
           END { printf "{\"total\":%d,\"avail\":%d,\"swapTotal\":%d,\"swapFree\":%d}", v["MemTotal"], v["MemAvailable"], v["SwapTotal"], v["SwapFree"] }' /proc/meminfo)

# Intel iGPU: current / max frequency (MHz)
igpu=null
for gt in /sys/class/drm/card*/gt/gt0; do
  if [[ -r $gt/rps_act_freq_mhz ]]; then
    igpu="{\"cur\":$(cat "$gt/rps_act_freq_mhz"),\"max\":$(cat "$gt/rps_max_freq_mhz")}"
    break
  fi
done

# NVIDIA: only query when it's already awake (querying wakes it up otherwise).
# Each query also restarts the driver's ~21 s countdown to sleep, so while the
# GPU does nothing (0 %) the last answer is reused for 30 s.
nv=null
nvcache=${XDG_RUNTIME_DIR:-/tmp}/sysstats-nvidia
[[ ${1:-} == first ]] && rm -f "$nvcache"
for d in /sys/bus/pci/devices/*; do
  [[ $(cat "$d/vendor" 2>/dev/null) == 0x10de && $(cat "$d/class" 2>/dev/null) == 0x03* ]] || continue
  state=$(cat "$d/power/runtime_status" 2>/dev/null || echo unknown)
  if [[ $state == active && -n $(find "$nvcache" -newermt '-30 seconds' 2>/dev/null) ]]; then
    nv=$(<"$nvcache")
  elif [[ $state == active ]] && command -v nvidia-smi >/dev/null; then
    # (an error message, e.g. driver updated but not rebooted, also goes to
    # stdout: only the exit code tells)
    q=$(nvidia-smi --query-gpu=name,utilization.gpu,temperature.gpu,memory.used,memory.total,power.draw,clocks.gr \
                   --format=csv,noheader,nounits 2>/dev/null) || q=""
    q=${q%%$'\n'*}
    if [[ -n $q ]]; then
      IFS=',' read -r name util t mu mt pw clk <<<"$q"
      # nvidia-smi prints [N/A], [Not Supported], ... for missing values
      num() { local v=${1// /}; [[ $v =~ ^-?[0-9]+(\.[0-9]+)?$ ]] && printf '%s' "$v" || printf null; }
      nv="{\"state\":\"active\",\"name\":$(json_str "${name# }"),\"util\":$(num "$util"),\"temp\":$(num "$t"),\"memUsed\":$(num "$mu"),\"memTotal\":$(num "$mt"),\"power\":$(num "$pw"),\"clock\":$(num "$clk")}"
      if [[ $(num "$util") == 0 ]]; then printf '%s' "$nv" >"$nvcache"; else rm -f "$nvcache"; fi
    fi
  fi
  [[ $nv == null ]] && nv="{\"state\":$(json_str "$state")}"
  break
done

# Disks: one entry per real filesystem (btrfs subvolumes collapse into one),
# skipping FUSE (Google Drive), tmpfs and friends
# (findmnt's JSON mode: mount points with spaces / non-ASCII names, e.g. a USB
# stick labelled "NO NAME", stay valid JSON; -r would print \x20 escapes)
disks=$(LC_ALL=C.UTF-8 findmnt -J -l -b -o TARGET,SOURCE,FSTYPE,SIZE,USED -t btrfs,ext4,xfs,vfat,exfat,ntfs3,f2fs 2>/dev/null |
        jq -r 'reduce (.filesystems // [])[] as $f ({seen: {}, out: []};
                 ($f.source | sub("\\[.*"; "")) as $dev
                 | if .seen[$dev] then . else .seen[$dev] = true
                   | .out += [{mount: $f.target, dev: $dev, fs: $f.fstype, size: $f.size, used: $f.used}] end)
               | .out | map(tojson) | join(",")' 2>/dev/null)

# Processes: top 10 by CPU (measured over 0.6 s) and top 10 by memory
# (neutral HOME: a saved ~/.config/procps/toprc would change the columns)
toplist=$(HOME=/nonexistent XDG_CONFIG_HOME=/nonexistent top -b -n 2 -d 0.6 -w 512 2>/dev/null | awk '
  /^ *PID/ { frame++; next }
  frame == 2 && NF >= 12 && $1 ~ /^[0-9]+$/ && $9 ~ /^[0-9.]+$/ && $10 ~ /^[0-9.]+$/ {
    cmd=$12
    for (k=13; k<=NF; k++) cmd = cmd " " $k
    gsub(/\\/, "\\\\", cmd); gsub(/"/, "\\\"", cmd)
    print $1 "\t" $9 "\t" $10 "\t" cmd "\t" $2
  }')
tojson() { awk -F'\t' 'NF >= 5 && $1 != "" { printf "%s{\"pid\":%d,\"cpu\":%s,\"mem\":%s,\"name\":\"%s\",\"user\":\"%s\"}", (n++ ? "," : ""), $1, $2, $3, $4, $5 }'; }
procs_cpu=$(printf '%s\n' "$toplist" | sort -t$'\t' -k2,2nr | head -n 10 | tojson)
procs_mem=$(printf '%s\n' "$toplist" | sort -t$'\t' -k3,3nr | head -n 10 | tojson)

# The counters, read last so the first snapshot spans the time above
cpu=$(read_cpu) diskio=$(read_diskio) net=$(read_net)
if [[ $before != null ]]; then
  t1=$EPOCHREALTIME
  before="{$before,\"seconds\":$(awk -v a="$t0" -v b="$t1" 'BEGIN { printf "%.3f", b - a }')}"
fi

printf '{"host":%s,"kernel":%s,"uptime":%s,"load":%s,"cpu":[%s],"freq":%s,"temp":%s,"mem":%s,"igpu":%s,"nv":%s,"disks":[%s],"diskio":%s,"net":%s,"procsCpu":[%s],"procsMem":[%s],"before":%s}\n' \
  "$(json_str "$host")" "$(json_str "$kernel")" "$uptime" "$load" "$cpu" "$freq" "$temp" "$mem" "$igpu" "$nv" "$disks" "$diskio" "$net" "$procs_cpu" "$procs_mem" "$before"
