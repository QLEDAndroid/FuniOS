#!/system/bin/sh
export ONEIOS_CPU_FAST_FIRST=1
export ONEIOS_AUDIO_TARGET_MS=75
set -u
S=/data/local/tmp/oneios
LOG=$S/logs/xnuhost.log
DLOG=$S/logs/display.log
CTL=$S/control
mkdir -p "$S/logs" "$S/data" "$S/session" "$CTL"
XP=
DP=

log() { echo "run-ios27: $*" >>"$LOG" 2>/dev/null; }

cleanup() {
  rc=$?
  trap - EXIT INT TERM HUP
  [ -n "${OLD_TIMEOUT:-}" ] && settings put system screen_off_timeout "$OLD_TIMEOUT" 2>/dev/null
  [ -n "${OLD_SWAP:-}" ] && echo "$OLD_SWAP" > /proc/sys/vm/swappiness 2>/dev/null
  echo 100 > /proc/sys/vm/vfs_cache_pressure 2>/dev/null
  settings put global heads_up_notifications_enabled 1 2>/dev/null
  settings put global mode_ringer "${OLD_RINGER:-2}" 2>/dev/null
  dumpsys deviceidle unforce 2>/dev/null || true
  /vendor/bin/thermal_intf thermal_policy_03 0 >/dev/null 2>&1 || true
  svc power stayon false 2>/dev/null
  [ -n "$XP" ] && kill -9 "$XP" 2>/dev/null
  [ -n "$DP" ] && kill -9 "$DP" 2>/dev/null
  killall -9 xnuhost oneios-display oneios-venus oneios-audio 2>/dev/null
  rm -f "$CTL/xnuhost.pid" "$CTL/display.pid"
  if [ "$(getprop init.svc.surfaceflinger)" != running ]; then
    setprop ctl.start surfaceflinger
  fi
  log "xnuhost rc=$rc stopped, android restored, surfaceflinger=$(getprop init.svc.surfaceflinger)"
  exit "$rc"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
trap 'exit 129' HUP

if [ "$(getprop init.svc.surfaceflinger)" != running ]; then
  echo "run-ios27: refusing: surfaceflinger not running (reboot first)" >&2
  exit 3
fi

OLD_TIMEOUT=$(settings get system screen_off_timeout 2>/dev/null || echo 60000)
OLD_SWAP=$(cat /proc/sys/vm/swappiness 2>/dev/null || echo 60)
OLD_RINGER=$(settings get global mode_ringer 2>/dev/null || echo 2)

# Silence Android notifications/ringer without touching DND (keeps STREAM_MUSIC loud)
settings put global heads_up_notifications_enabled 0 2>/dev/null
settings put global mode_ringer 0 2>/dev/null
cmd media_session volume --stream 5 --set 0 >/dev/null 2>&1 || true
cmd media_session volume --stream 2 --set 0 >/dev/null 2>&1 || true
cmd media_session volume --stream 3 --set 15 >/dev/null 2>&1 || true

# Safe Mali & memory prep (keep page cache hot, prevent guest RAM swap-out)
echo coarse_demand > /sys/devices/platform/soc/13000000.mali/power_policy 2>/dev/null || true
echo 36 > /sys/kernel/ged/hal/custom_boost_gpu_freq 2>/dev/null || true
echo 1 > /proc/sys/vm/swappiness 2>/dev/null || true
echo 50 > /proc/sys/vm/vfs_cache_pressure 2>/dev/null || true
ulimit -l unlimited 2>/dev/null || true

settings put system screen_off_timeout 2147483647 2>/dev/null
am force-stop com.vivo.hiboard 2>/dev/null || true
/vendor/bin/thermal_intf thermal_policy_03 1 >/dev/null 2>&1 || true
am kill-all 2>/dev/null
dumpsys deviceidle force-idle 2>/dev/null || true
echo 1 > /proc/sys/vm/compact_memory 2>/dev/null || true
svc power stayon true 2>/dev/null

DH=$S/runtime/bin/oneios-display
[ -x "$DH" ] && HAVE_DH=yes || HAVE_DH=no
: > "$LOG"
: > "$DLOG"
echo "run-ios27: start $(date) image=$S/image-set display=shm gpu=venus hz=60 ram=2304M lock=1 view=6144M helper=$HAVE_DH" >>"$LOG"

"$S/runtime/bin/xnuhost" \
  --image "$S/image-set" \
  --runtime "$S/runtime" \
  --data "$S/data" \
  --session "$S/session" \
  --config "$S/config/xnuhost-ios27.conf" \
  --ram auto \
  --display shm --gpu venus --hz 60 >>"$LOG" 2>&1 &
XP=$!
echo "$XP" >"$CTL/xnuhost.pid"
echo -900 > "/proc/$XP/oom_score_adj" 2>/dev/null
log "xnuhost pid $XP, uclamp_min=256, swappiness=$(cat /proc/sys/vm/swappiness)"

if [ "$HAVE_DH" = yes ]; then
  "$DH" --session "$S/session" --wait 60 </dev/null >>"$DLOG" 2>&1 &
  DP=$!
  echo "$DP" >"$CTL/display.pid"
  echo -900 > "/proc/$DP/oom_score_adj" 2>/dev/null
  log "display helper pid $DP, log $DLOG"
fi

# Boost oneios-audio (SCHED_FIFO 10) and xnuhost threads once spawned
(
  sleep 20
  for tid in /proc/"$XP"/task/*; do
    t=${tid##*/}
  done
  APID=$(pidof oneios-audio 2>/dev/null | awk '{print $1}')
  if [ -n "$APID" ]; then
    chrt -f -p "$APID" 10; renice -n -20 "$APID" 2>/dev/null || true
    echo -900 > "/proc/$APID/oom_score_adj" 2>/dev/null || true
  fi
) </dev/null >/dev/null 2>&1 &

wait "$XP"
