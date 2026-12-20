#!/usr/bin/env bash
# CIR-1451 image inventory: prints "CIR1451 inv.<key>=<value>" lines. Read-only.
set -u
p(){ printf 'CIR1451 inv.%s=%s\n' "$1" "$2"; }
p cpu "$(grep -m1 'model name' /proc/cpuinfo | cut -d: -f2- | xargs)"
p nproc "$(nproc)"
p mem_mb "$(awk '/MemTotal/{print int($2/1024)}' /proc/meminfo)"
p swap_mb "$(awk '/SwapTotal/{print int($2/1024)}' /proc/meminfo)"
p go "$(go version 2>/dev/null || echo missing)"
p kernel "$(uname -r)"
p os "$(. /etc/os-release; echo "$PRETTY_NAME")"
p image_version "${ImageVersion:-unset}"
p baked_marker "$(cat /opt/ci-router/baked 2>/dev/null || echo none)"
p user "$(id -un) uid=$(id -u)"
p root_fs "$(findmnt -no FSTYPE,SOURCE,OPTIONS / | tr ' ' '|')"
p work_fs "$(findmnt -no FSTYPE,SOURCE -T "${GITHUB_WORKSPACE:-$PWD}" | tr ' ' '|')"
p tmp_fs "$(findmnt -no FSTYPE -T /tmp)"
p df_root "$(df -BG --output=size,used,avail / | tail -1 | xargs)"
p df_work "$(df -BG --output=size,used,avail "${GITHUB_WORKSPACE:-$PWD}" | tail -1 | xargs)"
p used_root_gb "$(df -BG --output=used / | tail -1 | tr -dc 0-9)"
p dpkg_count "$(dpkg-query -f '.\n' -W 2>/dev/null | wc -l)"
p snap "$(command -v snap >/dev/null && echo yes || echo no)"
for d in /opt/hostedtoolcache /usr/local /opt /usr/lib/jvm; do
  [ -d "$d" ] && p "du$(echo $d | tr / _)" "$(sudo du -sm "$d" 2>/dev/null | cut -f1)MB"
done
p toolcache "$(ls /opt/hostedtoolcache 2>/dev/null | tr '\n' ' ')"
for t in node Python go Java_Temurin-Hotspot_jdk PyPy Ruby CodeQL; do
  [ -d /opt/hostedtoolcache/$t ] && p "tc.$t" "$(ls /opt/hostedtoolcache/$t | tr '\n' ' ')"
done
for c in node npm pnpm yarn python3 pip3 java rustc cargo gcc clang cmake docker gh aws az gcloud kubectl helm terraform jq yq zstd git git-lfs pwsh dotnet ruby php; do
  v=$( (timeout 5 $c --version 2>&1 || timeout 5 $c version 2>&1) | head -1 | tr -d '\r' | cut -c1-60)
  command -v $c >/dev/null 2>&1 && p "ver.$c" "$v" || p "ver.$c" missing
done
p apt_sources "$(grep -rhoE 'https?://[^ ]+' /etc/apt/sources.list /etc/apt/sources.list.d/ 2>/dev/null | sort -u | tr '\n' ' ')"
p apt_lists_mb "$(sudo du -sm /var/lib/apt/lists 2>/dev/null | cut -f1)"
p apt_conf "$(ls /etc/apt/apt.conf.d | tr '\n' ' ')"
p dpkg_cfg "$(cat /etc/dpkg/dpkg.cfg.d/* 2>/dev/null | grep -v '^#' | tr '\n' ';')"
p mandb_auto "$(debconf-show man-db 2>/dev/null | tr '\n' ';' ; ls /var/lib/man-db/auto-update 2>/dev/null || echo no-auto-update-file)"
for k in vm.swappiness vm.dirty_ratio vm.dirty_background_ratio vm.vfs_cache_pressure fs.inotify.max_user_watches fs.inotify.max_user_instances fs.file-max kernel.pid_max net.core.somaxconn vm.max_map_count kernel.unprivileged_userns_clone net.ipv4.tcp_congestion_control; do
  p "sysctl.$k" "$(sysctl -n $k 2>/dev/null || echo na)"
done
p ulimit_n "$(ulimit -n)"
p io_sched "$(for b in /sys/block/*/queue/scheduler; do echo -n "$(basename $(dirname $(dirname $b))):$(cat $b) "; done)"
p thp "$(cat /sys/kernel/mm/transparent_hugepage/enabled 2>/dev/null)"
p cpufreq_gov "$(cat /sys/devices/system/cpu/cpu0/cpufreq/scaling_governor 2>/dev/null || echo na)"
p virt "$(systemd-detect-virt 2>/dev/null || echo na)"
p resolv "$(grep -v '^#' /etc/resolv.conf | tr '\n' ';')"
p services_running "$(systemctl list-units --type=service --state=running --no-legend 2>/dev/null | awk '{print $1}' | tr '\n' ' ')"
p uptime_s "$(cut -d' ' -f1 /proc/uptime)"
p boot_systemd "$(systemd-analyze 2>/dev/null | head -1)"
p env_keys "$(env | cut -d= -f1 | grep -vE 'TOKEN|SECRET|KEY|JIT|PASSWORD' | sort | tr '\n' ' ')"
systemd-analyze blame 2>/dev/null | head -15 | awk '{printf "%s:%s ", $NF, $1} END {print ""}' | sed 's/^/CIR1451 inv.boot_blame=/'
systemd-analyze critical-chain 2>/dev/null | tail -n +3 | head -15 | tr -s ' ' | tr '\n' ';' | sed 's/^/CIR1451 inv.boot_chain=/'; echo
sudo journalctl -b -o short-monotonic --no-pager 2>/dev/null | grep -E 'Reload|ci-router|Starting docker|Started docker|containerd.service|chronyd|ssh|Startup finished|cloud-init\[|Started cloud|Finished cloud|systemd-run|Accepted|Reached target' | cut -c1-200 | head -120 | sed 's/^/CIR1451 journal=/'
for u in apt-daily.timer apt-daily-upgrade.timer docker.service containerd.service docker.socket snapd.service ModemManager.service multipathd.service pollinate.service unattended-upgrades.service; do printf 'CIR1451 unit.%s=%s/%s\n' "$u" "$(systemctl is-enabled $u 2>&1 | head -1)" "$(systemctl is-active $u 2>&1 | head -1)"; done
# full journal window around our bootstrap (ours only has ci-router-boot)
sudo journalctl -b -o short-monotonic --no-pager 2>/dev/null | awk '/Started ci-router-boot/{f=1} f{print; n++} n>=160{exit}' | grep -v 'containerd\[' | cut -c1-220 | sed 's/^/CIR1451 jwin=/'
sudo journalctl -b -u ci-router-boot -o short-monotonic --no-pager 2>/dev/null | head -40 | cut -c1-220 | sed 's/^/CIR1451 jboot=/'
T0=$(date +%s.%N); sudo systemctl mask --now apt-daily.timer apt-daily-upgrade.timer >/dev/null 2>&1; printf 'CIR1451 t.post_mask_now=%.3f\n' "$(echo "$(date +%s.%N) - $T0" | bc)"
T0=$(date +%s.%N); sudo systemctl mask apt-daily.service apt-daily-upgrade.service unattended-upgrades.service >/dev/null 2>&1; printf 'CIR1451 t.post_mask=%.3f\n' "$(echo "$(date +%s.%N) - $T0" | bc)"
