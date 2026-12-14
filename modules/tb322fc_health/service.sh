#!/system/bin/sh
# KernelSU late_start service. All measurements are read-only.
umask 077
MODDIR=$(dirname "$0")
cd "$MODDIR" || exit 1
mkdir -p logs || exit 1
LOG=logs/health.log
MAX_BYTES=1048576

enabled() {
    [ -f module.prop ] && [ ! -e disable ] && [ ! -e remove ]
}

read_value() {
    if [ -r "$1" ] && IFS= read -r value < "$1" && [ -n "$value" ]; then
        printf '%s' "$value"
    else
        printf 'NA'
    fi
}

record() {
    line="$(date '+%Y-%m-%dT%H:%M:%S%z') $*"
    if [ -f "$LOG" ]; then
        size=$(wc -c < "$LOG") || exit 1
        if [ "$((size + ${#line} + 1))" -gt "$MAX_BYTES" ]; then
            mv -f "$LOG" logs/previous.log || exit 1
        fi
    fi
    printf '%s\n' "$line" >> "$LOG" || exit 1
}

# Count only selected messages still in the kernel ring buffer. Never clear it.
driver_counts() {
    dmesg 2>/dev/null | awk '
        {
            line = tolower($0)
            if (line ~ /disagrees about version of symbol|unknown symbol|invalid module format/) modules++
            if (line ~ /gpu fault|gpu hang|gpu page fault|adreno.*fault/) gpu++
            if (line ~ /i\/o error|ufshcd.*(fatal|timeout)|f2fs-fs.*corrupt/) storage++
            if (line ~ /kernel panic|watchdog: bug:|soft lockup|hard lockup|oops:/) kernel++
        }
        END {
            if (!NR) print "NA"
            else printf "%d/%d/%d/%d", modules, gpu, storage, kernel
        }'
}

sample() {
    battery=/sys/class/power_supply/battery
    level=$(read_value "$battery/capacity")
    charging=$(read_value "$battery/status")
    temp=$(read_value "$battery/temp" | awk '/^-?[0-9]+$/ {printf "%.1f", $1 / 10}')
    thermal=$(dumpsys -t 4 thermalservice 2>/dev/null |
        awk '/^[[:space:]]*Thermal Status: [0-6][[:space:]]*$/ {print $3; exit}')
    ram=$(awk '/^MemAvailable:/ {print int($2 / 1024)}' /proc/meminfo 2>/dev/null)
    uptime=$(awk '{print int($1)}' /proc/uptime 2>/dev/null)
    loaded=$(awk 'END {print NR}' /proc/modules 2>/dev/null)
    cpu=$(read_value /sys/devices/system/cpu/online)
    wifi=$(read_value /sys/class/net/wlan0/operstate)
    slept=$(read_value /sys/power/suspend_stats/success)
    failed=$(read_value /sys/power/suspend_stats/fail)
    errors=$(driver_counts)

    flags=
    case "$thermal" in
        3|4|5|6) flags=" WARN_THERMAL" ;;
    esac
    case "$errors" in
        NA|0/0/0/0) ;;
        *) flags="$flags CHECK_DMESG" ;;
    esac
    record "SAMPLE$flags up_s=${uptime:-NA} battery=$level status=$charging battery_C=${temp:-NA}" \
        "thermal=${thermal:-NA} mem_available_MiB=${ram:-NA} cpu_online=$cpu wlan0=$wifi" \
        "modules=${loaded:-NA} suspend_ok_fail=$slept/$failed errors_mod_gpu_io_kernel=$errors"
}

while [ "$(getprop sys.boot_completed)" != 1 ]; do
    enabled || exit 0
    sleep 10 || exit 1
done
enabled || exit 0
reason=$(getprop sys.boot.reason)
[ -n "$reason" ] || reason=$(getprop ro.boot.bootreason)
security=$(getenforce 2>/dev/null)
case "$reason" in
    *kernel_panic*|*watchdog*) warning=" WARN_REBOOT" ;;
    *) warning= ;;
esac
record "BOOT$warning kernel=$(uname -r) reason=${reason:-NA} selinux=${security:-NA}"
if features=$(. ./checks.sh) && [ -n "$features" ]; then
    record "FEATURES $features"
fi
while enabled; do
    sample
    sleep 300 || exit 1
done
