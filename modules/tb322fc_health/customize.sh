#!/system/bin/sh
# Keep the previous monitor's bounded logs across an in-place update.
old_logs=/data/adb/modules/tb322fc_health/logs
if [ -d "$old_logs" ] && [ ! -L "$old_logs" ]; then
    mkdir -p "$MODPATH/logs" || abort "Không tạo được thư mục log"
    set_perm "$MODPATH/logs" 0 0 0700
    for name in health.log previous.log; do
        if [ -f "$old_logs/$name" ] && [ ! -L "$old_logs/$name" ] && [ ! -e "$MODPATH/logs/$name" ]; then
            cp "$old_logs/$name" "$MODPATH/logs/$name" || abort "Không sao chép được $name"
            set_perm "$MODPATH/logs/$name" 0 0 0600
        fi
    done
fi
