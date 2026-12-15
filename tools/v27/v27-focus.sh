#!/system/bin/sh
# Vivo V27 5G (MT6886) OneiOS Host-Focus Mode v5
# Cool-First + Safe Vivo Gaming Thermal Policy (52C) + 100% iOS Volume Control (0 dB host unity)

MODE="${1:-on}"
VOL_FILE="/data/local/tmp/.v27_saved_vol"

case "$MODE" in
  on)
    echo "[v27-focus] Entering Host-Focus Mode v5..."
    # 1. Reclaim RAM safely (no cgroup.freeze, no hwservicemanager/system_server touch)
    am kill-all >/dev/null 2>&1
    sync
    # drop_caches removed: keep image-set hot in page cache for fast boot
    echo 0 > /proc/sys/vm/page-cluster 2>/dev/null
    echo advise > /sys/kernel/mm/transparent_hugepage/shmem_enabled 2>/dev/null

    # 2. Isolate background Android work off CPU0 (Mali IRQs) and CPU3 (UFS IRQ)
    echo "1-2" > /dev/cpuset/background/cpus 2>/dev/null
    echo "1-2" > /dev/cpuset/system-background/cpus 2>/dev/null

    # 3. Scheduler latency hint for foreground / OneiOS
    echo 1 > /dev/cpuctl/top-app/cpu.uclamp.latency_sensitive 2>/dev/null

    # 4. Keep Mali + DDR on stock dynamic scaling (prevents thermal waste)
    echo coarse_demand > /sys/class/misc/mali0/device/power_policy 2>/dev/null
    echo 36 > /sys/kernel/ged/hal/custom_boost_gpu_freq 2>/dev/null
    echo 800000000 > /sys/class/devfreq/mtk-dvfsrc-devfreq/min_freq 2>/dev/null

    # 5. Switch to Vivo factory gaming thermal policy (52C target, thermal protection stays ON)
    /vendor/bin/thermal_intf thermal_policy_03 1 >/dev/null 2>&1

    # 6. Give iOS 100% volume control: save Android STREAM_MUSIC, set host to 15/15 (0 dB unity)
    CUR_VOL=$(dumpsys audio 2>/dev/null | grep -A 5 "STREAM_MUSIC:" | grep "streamVolume:" | sed 's/[^0-9]//g' | head -n 1)
    if [ -n "$CUR_VOL" ] && [ ! -f "$VOL_FILE" ]; then
      echo "$CUR_VOL" > "$VOL_FILE"
    fi
    cmd media_session volume --stream 3 --set 15 >/dev/null 2>&1

    # 7. Cap display to 60 Hz to match OneiOS guest vsync and cut HWC/panel heat,
    #    and suppress heads-up/ring/notification audio without enabling DND (FuntouchOS 15 hard-mutes STREAM_MUSIC under DND).
    settings put system peak_refresh_rate 60.0 >/dev/null 2>&1
    settings put system min_refresh_rate 60.0 >/dev/null 2>&1
    settings put global heads_up_notifications_enabled 0 >/dev/null 2>&1
    settings put global mode_ringer 0 >/dev/null 2>&1
    cmd media_session volume --stream 5 --set 0 >/dev/null 2>&1
    cmd media_session volume --stream 2 --set 0 >/dev/null 2>&1
    cmd media_session volume --stream 3 --set 15 >/dev/null 2>&1

    MEM=$(grep MemAvailable /proc/meminfo | awk '{print $2}')
    echo "[v27-focus] ON (v5). MemAvailable: ${MEM} kB | HostVol: 15/15 (saved=${CUR_VOL:-?}) | Thermal: policy_03"
    ;;

  pin)
    for p in $(pidof xnuhost oneios-venus oneios-display oneios-audio oneios-camera oneios-encoder 2>/dev/null); do
      echo "$p" > /dev/cpuset/top-app/cgroup.procs 2>/dev/null
      echo "$p" > /dev/cpuctl/top-app/cgroup.procs 2>/dev/null
    done
    echo 1 > /dev/cpuctl/top-app/cpu.uclamp.latency_sensitive 2>/dev/null
    echo "[v27-focus] Pinned OneiOS PIDs to top-app (latency_sensitive=1)."
    ;;

  off)
    echo "[v27-focus] Restoring stock Android host..."
    echo "0-3" > /dev/cpuset/background/cpus 2>/dev/null
    echo "0-3" > /dev/cpuset/system-background/cpus 2>/dev/null
    echo 0 > /dev/cpuctl/top-app/cpu.uclamp.latency_sensitive 2>/dev/null
    echo 3 > /proc/sys/vm/page-cluster 2>/dev/null
    echo never > /sys/kernel/mm/transparent_hugepage/shmem_enabled 2>/dev/null
    echo coarse_demand > /sys/class/misc/mali0/device/power_policy 2>/dev/null
    echo 36 > /sys/kernel/ged/hal/custom_boost_gpu_freq 2>/dev/null
    echo 800000000 > /sys/class/devfreq/mtk-dvfsrc-devfreq/min_freq 2>/dev/null
    /vendor/bin/thermal_intf thermal_policy_03 0 >/dev/null 2>&1
    if [ -f "$VOL_FILE" ]; then
      SAVED_VOL=$(cat "$VOL_FILE" 2>/dev/null)
      [ -n "$SAVED_VOL" ] && cmd media_session volume --stream 3 --set "$SAVED_VOL" >/dev/null 2>&1
      rm -f "$VOL_FILE"
    fi
    settings put system peak_refresh_rate 120.0 >/dev/null 2>&1
    settings put system min_refresh_rate 60.0 >/dev/null 2>&1
    settings put global mode_ringer 2 >/dev/null 2>&1
    settings put global heads_up_notifications_enabled 1 >/dev/null 2>&1
    echo "[v27-focus] OFF. Stock host + thermal + volume restored."
    ;;

  status)
    echo "MemAvailable: $(grep MemAvailable /proc/meminfo | awk '{print $2}') kB"
    echo "BattTemp: $(cat /sys/class/power_supply/battery/temp 2>/dev/null) (0.1C)"
    echo "CPU max: p0=$(cat /sys/devices/system/cpu/cpufreq/policy0/scaling_max_freq 2>/dev/null) p6=$(cat /sys/devices/system/cpu/cpufreq/policy6/scaling_max_freq 2>/dev/null)"
    echo "Mali: policy=$(cat /sys/class/misc/mali0/device/power_policy 2>/dev/null) boost_opp=$(cat /sys/kernel/ged/hal/custom_boost_gpu_freq 2>/dev/null)"
    echo "DDR: cur=$(cat /sys/class/devfreq/mtk-dvfsrc-devfreq/cur_freq 2>/dev/null) min=$(cat /sys/class/devfreq/mtk-dvfsrc-devfreq/min_freq 2>/dev/null)"
    echo "Refresh: $(settings get system peak_refresh_rate 2>/dev/null)"
    ;;
esac