#!/usr/bin/env bash
# CIR-1451 timed micro probes. Usage: micro.sh <section>. Prints "CIR1451 t.<name>=<seconds>".
set -u
t0(){ T0=$(date +%s.%N); }
t1(){ printf 'CIR1451 t.%s=%.3f\n' "$1" "$(echo "$(date +%s.%N) - $T0" | bc)"; }
P(){ printf 'CIR1451 %s=%s\n' "$1" "$2"; }
case "$1" in
apt)
  export DEBIAN_FRONTEND=noninteractive
  PKGS="libpq-dev postgresql-client libxml2-dev libxslt1-dev imagemagick graphviz"
  rm_pkgs(){ sudo apt-get purge -y -qq $PKGS >/dev/null 2>&1; sudo apt-get autoremove --purge -y -qq >/dev/null 2>&1; P "apt_new_pkgs_$1" "$(apt-get install -s $PKGS 2>/dev/null | grep -c '^Inst ')"; }
  P mandb_before "$(debconf-show man-db 2>/dev/null | grep auto-update | xargs) file=$(test -e /var/lib/man-db/auto-update && echo yes || echo no)"
  t0; sudo apt-get update -qq; t1 apt_update
  t0; sudo apt-get install -y -qq --download-only $PKGS >/dev/null; t1 apt_download
  P apt_new_pkgs "$(apt-get install -s $PKGS 2>/dev/null | grep -c '^Inst ')"
  t0; sudo apt-get install -y -qq $PKGS >/dev/null; t1 apt_install_a_image_default
  rm_pkgs b
  t0; sudo apt-get install -y -qq $PKGS >/dev/null; t1 apt_install_b_image_default_again
  rm_pkgs c
  echo 'man-db man-db/auto-update boolean false' | sudo debconf-set-selections; sudo rm -f /var/lib/man-db/auto-update
  t0; sudo apt-get install -y -qq $PKGS >/dev/null; t1 apt_install_c_mandb_off
  rm_pkgs d
  echo 'force-unsafe-io' | sudo tee /etc/dpkg/dpkg.cfg.d/99cir1451-unsafe-io >/dev/null
  t0; sudo apt-get install -y -qq $PKGS >/dev/null; t1 apt_install_d_mandb_off_unsafe_io
  sudo rm -f /etc/dpkg/dpkg.cfg.d/99cir1451-unsafe-io
  ;;
disk)
  d=${RUNNER_TEMP:-/tmp}/cir1451-io; mkdir -p "$d"
  t0; dd if=/dev/zero of="$d/f" bs=1M count=2048 conv=fdatasync status=none; t1 dd_write_2g_fsync
  sync; echo 3 | sudo tee /proc/sys/vm/drop_caches >/dev/null
  t0; dd if="$d/f" of=/dev/null bs=1M status=none; t1 dd_read_2g_cold
  rm -f "$d/f"
  t0; python3 - "$d" <<'PY'
import os,sys
d=sys.argv[1]
for i in range(200):
    sd=os.path.join(d,"s%d"%i); os.mkdir(sd)
    for j in range(250):
        with open(os.path.join(sd,"f%d"%j),"wb") as f: f.write(b"x"*2048)
PY
  sync; t1 smallfiles_50k_create_sync
  t0; rm -rf "$d"; sync; t1 smallfiles_50k_delete
  t0; for i in $(seq 1 200); do echo x > /tmp/cir1451-fs-$i; sync /tmp/cir1451-fs-$i 2>/dev/null || sync; done; t1 fsync_200
  rm -f /tmp/cir1451-fs-*
  ;;
cpu)
  t0; openssl speed -seconds 5 sha256 2>/dev/null | tail -1 | awk '{print "CIR1451 cpu.sha256_1t_16k=" $NF}'; t1 cpu_1t_wall
  openssl speed -multi "$(nproc)" -seconds 5 sha256 2>/dev/null | tail -1 | awk '{print "CIR1451 cpu.sha256_mt_16k=" $NF}'
  t0; python3 -c 'sum(i*i for i in range(30000000))'; t1 py_loop_30m
  ;;
net)
  t0; curl -fsSL -o /dev/null https://nodejs.org/dist/v22.23.4/node-v22.23.4-linux-x64.tar.xz; t1 dl_nodejs_org_29mb
  t0; curl -fsSL -o /dev/null https://github.com/actions/runner/releases/download/v2.339.0/actions-runner-linux-x64-2.339.0.tar.gz; t1 dl_github_release_runner
  t0; curl -fsSL -o /dev/null https://static.rust-lang.org/dist/rust-std-1.99.1-x86_64-unknown-linux-gnu.tar.xz || true; t1 dl_static_rust_lang
  t0; curl -fsSL -o /dev/null https://registry.npmjs.org/typescript/-/typescript-5.9.3.tgz; t1 dl_npm_ts_tgz
  t0; curl -fsSL -o /dev/null https://files.pythonhosted.org/packages/source/n/numpy/numpy-2.3.5.tar.gz || true; t1 dl_pypi_numpy_sdist
  ;;
overhead)
  ps -eo pid,etimes,times,rss,args --sort=-times | grep -E 'wrapper|Runner\.(Listener|Worker)|telemetry|ci-router' | grep -v grep | cut -c1-160 | sed 's/^/CIR1451 proc=/'
  P load "$(cut -d' ' -f1-3 /proc/loadavg)"
  ;;
esac
