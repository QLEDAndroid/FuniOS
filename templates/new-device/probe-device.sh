#!/system/bin/sh
# FuniOS universal read-only Android device probe (Vivo, Samsung, Xiaomi, Pixel, etc.)

echo "=== 1. DEVICE IDENTITY ==="
for p in ro.product.manufacturer ro.product.brand ro.product.model ro.product.device \
         ro.board.platform ro.soc.model ro.soc.manufacturer ro.build.version.release \
         ro.build.display.id ro.boot.verifiedbootstate ro.boot.flash.locked; do
  printf "%-32s = %s\n" "$p" "$(getprop "$p")"
done
uname -a

echo "=== 2. VIRTUALIZATION (KVM / EL2 / HYP) ==="
ls -la /dev/kvm /dev/gunyah /dev/hyp* 2>/dev/null || echo "No /dev/kvm or hypervisor node found"
zcat /proc/config.gz 2>/dev/null | grep -E 'CONFIG_KVM=|CONFIG_ARM64_VA_BITS=' || true

echo "=== 3. CPU TOPOLOGY & FREQUENCIES ==="
for pol in /sys/devices/system/cpu/cpufreq/policy*; do
  [ -d "$pol" ] || continue
  printf "%s: cpus=%s max=%s kHz cur=%s kHz\n" \
    "$(basename "$pol")" \
    "$(cat "$pol/related_cpus" 2>/dev/null)" \
    "$(cat "$pol/cpuinfo_max_freq" 2>/dev/null)" \
    "$(cat "$pol/scaling_cur_freq" 2>/dev/null)"
done

echo "=== 4. MEMORY & DMA-HEAP ==="
grep -E 'MemTotal|MemAvailable|SwapTotal|CmaTotal' /proc/meminfo
ls -la /dev/dma_heap/ /dev/kgsl-3d0 /dev/mali0 2>/dev/null || true

echo "=== 5. GPU / VULKAN / DISPLAY ==="
ls -la /vendor/lib64/hw/vulkan*.so /vendor/lib64/egl/ 2>/dev/null | head -n 20
dumpsys SurfaceFlinger 2>/dev/null | grep -iE 'Display [0-9]|activeMode|vsync|fps|1080|1440|1260' | head -n 12

echo "=== 6. THERMAL & VIBRATOR / SENSORS HALS ==="
dumpsys thermalservice 2>/dev/null | grep -E 'Thermal Status|SKIN|mHotThrottlingThresholds' | head -n 8
service list 2>/dev/null | grep -iE 'vibrator|sensor|camera|audio' | head -n 12

echo "=== 7. INPUT DEVICES ==="
getevent -pl 2>/dev/null | grep -E 'add device|name:' | head -n 20
