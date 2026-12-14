#!/system/bin/sh
cd "$(dirname "$0")" || exit 1
if [ ! -s logs/health.log ]; then
    echo "Chưa có log. Hãy khởi động lại máy sau khi cài và chờ Android khởi động xong."
    exit 0
fi

echo "TB322FC Kernel Health | 5 phút/lần"
echo "NA = không đọc được. Nhiệt độ pin tính bằng °C."
echo "thermal 0–6 là mức giới hạn nhiệt của Android, từ 3 là nghiêm trọng."
echo "suspend_ok_fail = số lần ngủ thành công/thất bại."
echo "errors_mod_gpu_io_kernel = số dòng lỗi module/GPU/I/O/kernel còn trong bộ đệm."
echo "Các mẫu có thể đếm lại cùng một lỗi."
echo "Log: $(pwd)/logs/health.log"
echo
awk '
    / BOOT / {boot=$0; sample=""; warning=""; features=""}
    / FEATURES / {features=$0}
    / SAMPLE / {sample=$0}
    / WARN_THERMAL | CHECK_DMESG / {warning=$0}
    END {
        if (boot) print boot
        if (sample) print sample
        if (warning && warning != sample) {
            print "Cảnh báo gần nhất trong log hiện tại:"
            print warning
        }
        if (features) print features
    }
' logs/health.log
