#!/system/bin/sh
# One snapshot. Only report explicit config entries and observable runtime state.
config=$(
    if [ -r /proc/config.gz ]; then
        gzip -dc /proc/config.gz 2>/dev/null
    fi | awk '
        /^CONFIG_[A-Z0-9_]+=[ym]$/ {split($0, pair, "="); states[pair[1]]=pair[2]}
        /^# CONFIG_[A-Z0-9_]+ is not set$/ {states[$2]="n"}
        END {
            count=split("KSU_SUSFS BBG TCP_CONG_BBR NTSYNC WIREGUARD CIFS ZRAM F2FS_FS EROFS_FS EXFAT_FS MODVERSIONS", names, " ")
            for (i=1; i<=count; i++) {
                key="CONFIG_" names[i]
                printf "%s=%s ", key, (key in states ? states[key] : "NA")
            }
        }'
)

# An unreadable interface is different from a negative result.
contains() {
    if [ ! -r "$1" ]; then
        echo NA
        return
    fi
    grep -Eq "$2" "$1" 2>/dev/null
    case $? in
        0) echo yes ;;
        1) echo no ;;
        *) echo NA ;;
    esac
}

bbg=$(contains /sys/kernel/security/lsm '(^|,)baseband_guard(,|$)')
bbr=$(contains /proc/sys/net/ipv4/tcp_available_congestion_control '(^|[[:space:]])bbr([[:space:]]|$)')
tcp=$(cat /proc/sys/net/ipv4/tcp_congestion_control 2>/dev/null)
zram=$(contains /proc/swaps '(^|/)zram[0-9]+[[:space:]]')
ntsync=NA
if [ -c /dev/ntsync ]; then ntsync=yes; elif [ -x /dev ]; then ntsync=no; fi
wireguard=NA
if [ -d /sys/module/wireguard ]; then wireguard=yes; elif [ -x /sys/module ]; then wireguard=no; fi

printf '%s' "$config"
printf 'bbg_lsm=%s bbr_available=%s tcp_default=%s zram_swap=%s ntsync_dev=%s wg_module=%s' \
    "$bbg" "$bbr" "${tcp:-NA}" "$zram" "$ntsync" "$wireguard"
for fs in cifs f2fs erofs exfat; do
    printf ' fs_%s=%s' "$fs" "$(contains /proc/filesystems "(^|[[:space:]])$fs$")"
done
printf '\n'
