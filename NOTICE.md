# NOTICE — Ghi chú cấu hình, lỗi đặc thù & cách khắc phục theo từng thiết bị

Tài liệu này lưu lại toàn bộ cấu hình chuẩn, các lỗi đặc thù đã gặp trên phần cứng thực tế và hướng xử lý cho **Redmi K60 Ultra (`corot`)** và **Lenovo Legion Y700 Gen 4 (`TB322FC`)** trên repository `FeurisPT2/yet-another-kernel-builder`.

---

## 1. Lưu ý chung cho tất cả thiết bị GKI

- **Luôn sao lưu `boot.img` và `init_boot.img` stock** trước khi flash bất kỳ kernel nào để có thể khôi phục ngay qua `fastboot flash` nếu xảy ra lỗi bootloop.
- **Bảo toàn KMI trên GKI (`android13-5.15`, `android15-6.6`, ...):**
  - **Không** bật `CONFIG_CGROUP_DEVICE`, `CONFIG_CGROUP_PIDS`, `CONFIG_CFS_BANDWIDTH` trên GKI vì làm thay đổi layout `struct css_set` / `struct task_struct` và gãy KMI CRC của module vendor. Builder đã chặn `CONFIG_CGROUP_DEVICE` / `CONFIG_CGROUP_PIDS` chỉ bật cho non-GKI (`kernel-*`), còn DroidSpaces SysV IPC trên GKI dùng patch `001.GKI-below-6.12-fix_sysvipc_kabi_6_7_8.patch` (dùng `ANDROID_KABI_RESERVE`).
  - **Luôn đặt `enable_lz4kd=false`** trên GKI `5.15` / `6.6` để giữ nguyên cấu trúc ZRAM/crypto khớp KMI gốc (kể cả khi `feature_preset=full` vốn mặc định bật LZ4KD — với máy GKI nhạy KMI nên dùng `feature_preset=custom`).
- **Các bản sửa lõi đã tích hợp sẵn trong builder:**
  - `kpimg` compile flags (`-fno-stack-protector -fno-stack-clash-protection -fno-pie -fno-pic -mbranch-protection=none`) cho `aarch64-linux-gnu-gcc` (`0816b1a`, `1caf28b`).
  - Tự động tắt `CONFIG_ARM64_BTI_KERNEL` khi bật **KPM** hoặc `apatch-kernelpatch` (`c00182a`) để `kpimg` chạy ổn định trên CPU ARMv9.
  - Tự động tách tạm (park) block `CONFIG_KSU_SUSFS_OPEN_REDIRECT` trong `fs/proc/task_mmu.c` trước khi áp `69_hide_stuff.patch` để tránh `-Werror,-Wsometimes-uninitialized` (`58ca9c1`).
  - Bọc kiểm tra `NULL` an toàn trong `fs/proc/task_mmu.c` (`dentry = file ? file->f_path.dentry : NULL;`) và `fs/proc/base.c` sau khi áp `69_hide_stuff.patch` (`1d2f24b`).
  - Thêm tùy chọn `nomount_nl_proto` (mặc định `29`) kèm tự động biên dịch lại `bin/arm64-v8a/nm` và cập nhật `nomount.sha256sums` tạo zip `*-proto<N>.zip` (`e8137be`).

---

## 2. Redmi K60 Ultra (`23078RKD5C` / `corot` / MediaTek Dimensity 9200+ `MT6985`)

### 2.1. Thông tin máy & ROM stock đã kiểm chứng
- **ROM stock tham chiếu:** HyperOS 3 `OS3.0.305.0.WMLCNXM` (Android 16).
- **Kernel stock:** `5.15.180-android13-8-00021-g46a5565a0982-ab13743836` (clang 14.0.7 / `r450784e`, `CONFIG_LTO_CLANG_FULL=y`, `CONFIG_CFI_CLANG=y`, `CONFIG_ARM64_BTI_KERNEL=y`).
- **Định dạng `boot.img` stock:** Header v4 (`os_version=0.0.0`), kernel nén **`lz4_legacy`** (`0x02214c18`), có AVB0/AVBf footer, partition A/B (`boot_a`/`boot_b`, `init_boot_a`/`init_boot_b`, `vendor_boot_a`/`vendor_boot_b`).
- **Vendor modules:** Toàn bộ **219/219** file `.ko` trong `vendor_boot.img` đều build với `__cfi_check` và khớp **8,432 / 8,432 (100%)** KMI CRC với kernel GKI do repo build.

### 2.2. Cấu hình `build-gki-kernel.yml` chuẩn cho Redmi K60 Ultra

| Input | Giá trị chuẩn (Full + NoMount) | Giá trị thay thế (Không dùng NoMount) | Ghi chú |
|---|---|---|---|
| `gki_version` | `android13-5.15` | `android13-5.15` | Bắt buộc đúng nhánh `5.15` |
| `kernel_branch_override` | `android13-5.15-2026-12` | `android13-5.15-2026-12` | Tránh nhánh `-lts` (`5.15.227`) bị reject SUSFS |
| `root_impl` | `sukisu-nova` | `sukisu-nova` | Hỗ trợ SUSFS native + KPM |
| `feature_preset` | `custom` | `custom` | Không dùng `full` vì `full` tự bật LZ4KD |
| `enable_susfs` | `true` | `true` | Cần patch từ `1d2f24b` để tránh crash `zygote64` |
| `enable_kpm` | `true` | `true` | Tự động tắt `ARM64_BTI_KERNEL` (`c00182a`) |
| `enable_bbg` | `true` | `true` | Baseband-guard LSM |
| `enable_nomount` | `true` | `false` | Tắt nếu không cần NoMount |
| `nomount_nl_proto` | **`27`** | `29` (bỏ qua) | **Bắt buộc khác `29`** trên `corot` |
| `enable_stealth_patches` | `true` | `true` | Đã gồm fix `69_hide_stuff.patch` |
| `enable_lz4kd` | `false` | `false` | Giữ `false` để an toàn KMI |
| `enable_bbr` | `true` | `true` | BBR mặc định |
| `extra_packs` | `net+ntsync+droidspaces` | `net+ntsync+droidspaces` | WireGuard/CAKE/NTSync/DroidSpaces |
| `lto_mode` | `thin` | `thin` | Tương thích tốt |
| `create_release` | `true` | `true` | Xuất kèm `*-proto27.zip` khi `nomount_nl_proto=27` |

**Release tham chiếu:**
- **Build #19 (`gki-android13-5.15-sukisu-nova-19`):** Không NoMount (`enable_nomount=false`, có KPM) — **đã boot lên Android thành công**.
- **Build #20 (`gki-android13-5.15-sukisu-nova-20`):** Full option kèm **`NMp27`** + file module đi kèm **`00_NoMount-Module-v1.3.221-proto27.zip`**.

### 2.3. Các lỗi đã gặp & cách khắc phục trên Redmi K60 Ultra

1. **Bootloop tại `4.21s` — Kernel Panic `KE at input_unregister_device+0x18/0x7c` (`gf_spi_tee.ko`)**
   - **Triệu chứng:** Treo/reboot ở logo Redmi. Log `console-ramoops-0`: `[goodixFP] [gf_netlink_init] : netlink create failed` rồi NULL pointer dereference tại `0x0000000000000600` trong `input_unregister_device` gọi từ `gf_probe [gf_spi_tee]`.
   - **Nguyên nhân:** Disassemble `gf_spi_tee.ko` (vân tay Goodix trong `vendor_boot.img`) cho thấy driver này dùng **Netlink protocol `29`** (`__netlink_kernel_create(&init_net, 29, &cfg)`), trùng đúng `#define NOMOUNT_NL_PROTO 29` của `NoMount-Suite`. NoMount chiếm cổng `29` từ lúc kernel khởi động khiến `gf_netlink_init` thất bại và nhánh lỗi của driver Goodix gọi `input_unregister_device(NULL)`.
   - **Kiểm tra `/proc/net/netlink` trên `corot`:** Các cổng `25, 26, 28, 29, 30, 31` đều đã có module/dịch vụ sử dụng; cổng **`27`** hoàn toàn trống.
   - **Cách khắc phục:** Đặt `nomount_nl_proto=27` (`e8137be`) để đổi cổng Netlink trong cả kernel (`fs/nomount.h`) lẫn binary userspace (`bin/arm64-v8a/nm`), hoặc tắt `enable_nomount=false`.

2. **Bootloop tại `11.34s` trong `zygote64` — Kernel Panic `KE at show_map_vma+0xa8/0x45c`**
   - **Triệu chứng:** Đã qua toàn bộ vendor module (kể cả vân tay Goodix), tới `surfaceflinger`/`zygote64` thì panic: `Unable to handle kernel NULL pointer dereference at virtual address 0000000000000018`.
   - **Nguyên nhân:** Trong `fs/proc/task_mmu.c`, khi đi cùng `CONFIG_KSU_SUSFS_SUS_KSTAT`, `69_hide_stuff.patch` Hunk #3 áp dụng với `--fuzz=3` trượt `dentry = file->f_path.dentry;` ra **ngoài** khối `if (file)`. Khi `zygote64` đọc `/proc/pid/maps` qua VMA ẩn danh (`file == NULL`), `file->f_path.dentry` đọc tại offset `0x18` của `NULL`.
   - **Cách khắc phục:** Đã sửa ở commit `1d2f24b` trong [integrate_root_and_patches.sh](scripts/integrate_root_and_patches.sh) bằng cách chuyển thành `dentry = file ? file->f_path.dentry : NULL;` và kiểm tra `if (dentry && dentry->d_name.name)` (kèm bọc NULL ở `fs/proc/base.c`).

3. **Lỗi reject patch SUSFS `fs/stat.c` Hunk #5 trên `android13-5.15-lts`**
   - **Nguyên nhân:** Nhánh `android13-5.15-lts` (`5.15.227`) có backport mới làm lệch ngữ cảnh `fs/stat.c` so với `susfs4ksu` nhánh `gki-android13-5.15`.
   - **Cách khắc phục:** Cố định `kernel_branch_override=android13-5.15-2026-12` (`5.15.223`).

4. **Lỗi biên dịch `-Werror,-Wsometimes-uninitialized` ở `fs/proc/task_mmu.c`**
   - **Nguyên nhân:** `69_hide_stuff.patch` khớp nhầm vào `pgoff = ...` bên trong block `CONFIG_KSU_SUSFS_OPEN_REDIRECT`.
   - **Cách khắc phục:** Đã sửa ở commit `58ca9c1` (tạm tách block `OPEN_REDIRECT` ra trước khi áp `69_hide_stuff.patch` rồi khôi phục lại).

5. **LKM `init_boot` của SukiSU-Nova v3.0.0 không boot trên kernel stock `corot` (trong khi KSU-Next v3.4.2 boot được)**
   - **Nguyên nhân:** Kernel stock `corot` bật `CONFIG_ARM64_BTI_KERNEL=y`; `.ko` của KSU-Next có `.note.gnu.property` (`BTI=True, PAC=True`), còn `lkm-aarch64-android13-5.15_kernelsu.ko` của SukiSU-Nova v3.0.0 thiếu `.note.gnu.property` (`BTI=False, PAC=False`).
   - **Cách khắc phục:** Dùng kernel GKI built-in thay cho LKM trên stock; khi bật KPM thì `configure_kernel.sh` (`c00182a`) đã tự động tắt `CONFIG_ARM64_BTI_KERNEL`.

### 2.4. Lưu ý khi flash & cập nhật NoMount-Suite trên Redmi K60 Ultra
- **Cách flash:** Flash `*-AnyKernel3.zip` qua TWRP/recovery/Kernel Flasher, hoặc nếu flash qua `fastboot`:
  ```bash
  fastboot flash boot_a <file>-boot-lz4.img   # hoặc boot_b tùy slot active
  ```
  (Kiểm tra slot hiện tại bằng `fastboot getvar current-slot`; ưu tiên dùng bản `-boot-lz4.img` vì stock `corot` nén `lz4_legacy`, không dùng `boot.img` raw khi muốn đồng bộ kiểu nén stock; lưu ý cảnh báo AVB footer của `init_boot` không ảnh hưởng tới phân vùng `boot`).
- **Cài & update NoMount-Suite (`proto27`) trong tương lai:**
  - Phải cài đúng file **`00_NoMount-Module-...-proto27.zip`** trong Release đi kèm kernel `NMp27`.
  - **Tự động trỏ Update về repo riêng (self-hosted `updateJson`):** Mọi file `*-proto27.zip` do repo này đóng gói (bằng [repack_nomount_module.sh](scripts/repack_nomount_module.sh)) sẽ ghi đè `updateJson=` trỏ về nhánh `updates` của chính repo (`https://raw.githubusercontent.com/FeurisPT2/yet-another-kernel-builder/updates/nomount-proto27.json`, tự xuất bản bởi [publish_nomount_update_json.sh](scripts/publish_nomount_update_json.sh)) và gắn nhãn `[Netlink proto 27]` vào `description`. Nhờ đó SukiSU-Nova / KernelSU Manager có thể bấm **Update trực tiếp** sang bản `proto27` mới nhất do chính repo đóng gói mà không bị ghi đè về cổng `29` gốc. (Nếu gọi script ngoài CI không có `GITHUB_REPOSITORY`, nó sẽ fallback xóa dòng `updateJson=`.)
  - **Trường hợp A — Tác giả chỉ cập nhật userspace / WebUI / script (không đổi kernel engine):** Chạy workflow nhanh **`Repack NoMount-Suite Module (Custom Netlink Proto)`** ([repack-nomount-proto.yml](.github/workflows/repack-nomount-proto.yml)) với `nomount_nl_proto=27` (chạy xong sau ~30 giây, không cần build lại kernel) → tải file `00_NoMount-Module-vX.Y.Z-proto27.zip` từ Release mới và flash đè trong Manager.
  - **Trường hợp B — Tác giả cập nhật kernel engine (`fs/nomount.c` hoặc NoMount Doctor báo lệch version với engine):** Chạy lại `build-gki-kernel.yml` với `nomount_nl_proto=27` → flash cả kernel mới lẫn file `*-proto27.zip` đi kèm Release.

---

## 3. Lenovo Legion Y700 Gen 4 (`TB322FC` / `elden` / Snapdragon 8 Elite `SM8750`)

### 3.1. Thông tin máy & ROM đã kiểm chứng
- **ROM đã test:** OneUI 9 Port (`TB322FC_OneUI9_Release_v1.3`).
- **Kernel GKI tương thích:** `android15-6.6`, khớp **16,645 / 16,645 (100.00%)** KMI CRC so với `boot.img` của `TB322FC_OneUI9_Release_v1.3`.
- **Kiểm chứng thực tế trên máy (`HA260XP5`, Build #11):**
  - Boot vào OneUI 9 và nhận root SukiSU-Nova bình thường.
  - **NTSync (Winlator):** `/dev/ntsync` tồn tại với quyền `crw-rw-rw- u:object_r:gpu_device:s0`.
  - **DroidSpaces `v7.5.0`:** Đạt **10/10 MUST HAVE**, **10/10 RECOMMENDED**, **12/15 OPTIONAL** ở Build #11; từ **Build #12** và **Build #21** đã bổ sung thêm **IPv6 NAT66** (`CONFIG_IP6_NF_NAT`, `CONFIG_IP6_NF_TARGET_MASQUERADE`) và netfilter/UFW/Fail2Ban (`CONFIG_IP_SET`, `CONFIG_NETFILTER_XT_TARGET_LOG`, `CONFIG_NETFILTER_XT_MATCH_RECENT`).
  - **Custom kernel source:** Repo vẫn giữ nguyên workflow [Build Custom Kernel Source to AnyKernel3](.github/workflows/build-custom-source.yml) để build trực tiếp nguồn `turbo-boo/android_kernel_lenovo_sm8750` nếu cần.

### 3.2. Cấu hình `build-gki-kernel.yml` chuẩn cho Lenovo Y700 Gen 4

| Input | Giá trị chuẩn | Ghi chú |
|---|---|---|
| `gki_version` | `android15-6.6` | Chuẩn GKI của Snapdragon 8 Elite / Y700 Gen 4 |
| `kernel_branch_override` | `android15-6.6-2026-07` | Đã kiểm chứng 100% KMI CRC |
| `root_impl` | `sukisu-nova` | Hỗ trợ SUSFS native + KPM |
| `feature_preset` | `custom` | Không dùng `full` vì `full` bật LZ4KD |
| `enable_susfs` | `true` | SUSFS + AVC log spoofing |
| `enable_kpm` | `true` | Đã có fix `kpimg` + tắt `ARM64_BTI_KERNEL` |
| `enable_bbg` | `true` | Baseband-guard LSM |
| `enable_nomount` | `true` | Hoạt động bình thường với cổng mặc định |
| `nomount_nl_proto` | **`29`** | Dùng chuẩn mặc định, update trực tiếp trong Manager được |
| `enable_stealth_patches` | `true` | Đã gồm fix `69_hide_stuff.patch` |
| `enable_lz4kd` | `false` | Bắt buộc `false` trên GKI `6.6` để giữ KMI |
| `enable_bbr` | `true` | BBR mặc định |
| `extra_packs` | `net+ntsync+droidspaces` | Full Net + NTSync + DroidSpaces + IPv6 NAT66 |
| `lto_mode` | `thin` | Tương thích tốt |
| `create_release` | `true` | Xuất kèm `00_NoMount-Module-*.zip` & Manager APK |

**Release tham chiếu:**
- **Build #11 (`gki-android15-6.6-sukisu-nova-11`):** Đã test thực tế ổn định trên phần cứng.
- **Build #12 (`gki-android15-6.6-sukisu-nova-12`):** Thêm IPv6 NAT66 + UFW/Fail2Ban.
- **Build #21 (`gki-android15-6.6-sukisu-nova-21`):** Bản full option mới nhất kèm toàn bộ fix (`BTI_KERNEL=n`, NULL-guard `69_hide_stuff`, `nomount_nl_proto=29`).

### 3.3. Các lỗi đã gặp, giới hạn & lưu ý trên Lenovo Y700 Gen 4

1. **Kẹt logo khi bật KPM do `kpimg` compile bằng cross-gcc Ubuntu**
   - **Nguyên nhân:** `aarch64-linux-gnu-gcc` mặc định bật `-fstack-protector`, `-fPIE` và BTI khác với bare-metal toolchain nên `kpimg` lỗi (`__stack_chk_guard` / GOT/PLT).
   - **Cách khắc phục:** Đã sửa ở `0816b1a` và `1caf28b` trong [package_outputs.sh](scripts/package_outputs.sh), cộng thêm tự động tắt `CONFIG_ARM64_BTI_KERNEL` khi bật KPM (`c00182a`).

2. **DroidSpaces kABI patch không áp được & gãy KMI**
   - **Nguyên nhân:** Tên file patch upstream đổi thành `001.GKI-below-6.12-fix_sysvipc_kabi_6_7_8.patch`; ngoài ra `CONFIG_CGROUP_DEVICE` và `CONFIG_CGROUP_PIDS` làm lệch KMI của GKI `6.6`.
   - **Cách khắc phục:** Đã sửa ở `0816b1a` và `a4dfd6f` trong [integrate_root_and_patches.sh](scripts/integrate_root_and_patches.sh) và [configure_kernel.sh](scripts/configure_kernel.sh).

3. **Tàn dư greeting/banner của WildKernel trong AnyKernel3**
   - **Cách khắc phục:** `package_outputs.sh` ghi đè sạch `banner` và `anykernel.sh` theo cấu hình `yet-another-kernel-builder`.

4. **Giới hạn phần cứng/HAL của Samsung Seamless Codec (SSC) trên ROM OneUI 9 Port (`SM8750`)**
   - **Hiện tượng:** Khi dùng module thử nghiệm ép bật SSC với Galaxy Buds2 Pro, bộ mã hóa `a2dp_vendor_ssc_encoder` (`libScalable_Encoder.so`) kích hoạt được nhưng không có tiếng.
   - **Nguyên nhân đã kiểm chứng từ logcat:** Tai nghe ép xuất PCM 24-bit/48kHz (`5184` bytes/lần đọc) trong khi HAL Bluetooth Qualcomm (`android.hardware.bluetooth.audio-impl-qti.so`) giới hạn FMQ tối đa `4608` bytes → `UNDERFLOW: ONLY READ 0 BYTES OUT OF 5184`, không thể đổi xuống 16-bit trên ROM/HAL này.
   - **Kết luận:** **Không thể sửa từ kernel, XML hay prop** vì do HAL Bluetooth Qualcomm. Khuyến nghị dùng **AAC / SBC offload** chuẩn và gỡ bỏ module ép SSC.

5. **Cập nhật NoMount-Suite:** Y700 Gen 4 dùng cổng mặc định **`29`**, nên có thể bấm **Update trực tiếp trong SukiSU-Nova Manager** bình thường.

---

## 4. Tra cứu nhanh các commit sửa lỗi chính trên nhánh `main`

| Commit | Nội dung | File liên quan |
|---|---|---|
| `0816b1a` / `1caf28b` | Sửa flags build `kpimg` & tên patch DroidSpaces kABI + gate GKI config | `scripts/package_outputs.sh`, `scripts/integrate_root_and_patches.sh`, `scripts/configure_kernel.sh` |
| `a4dfd6f` | Bổ sung IPv6 NAT66 & Netfilter/IPSet cho DroidSpaces/UFW | `scripts/configure_kernel.sh` |
| `58ca9c1` | Park `CONFIG_KSU_SUSFS_OPEN_REDIRECT` tránh lỗi `69_hide_stuff.patch` ở `task_mmu.c` | `scripts/integrate_root_and_patches.sh` |
| `c00182a` | Tự động tắt `CONFIG_ARM64_BTI_KERNEL` khi bật KPM / KernelPatch | `scripts/configure_kernel.sh` |
| `1d2f24b` | Bọc kiểm tra `NULL` cho `69_hide_stuff.patch` trong `task_mmu.c` và `base.c` (fix panic `zygote64`) | `scripts/integrate_root_and_patches.sh` |
| `e8137be` | Thêm `nomount_nl_proto` (cổng `27` cho K60 Ultra) + tự động repack `bin/arm64-v8a/nm` | `.github/workflows/*.yml`, `scripts/integrate_root_and_patches.sh`, `scripts/package_outputs.sh` |
| `36a7036` | Thêm workflow `repack-nomount-proto.yml` (~30s) & script `repack_nomount_module.sh` (hỗ trợ cả `NoMount-Suite v1.4.1`) kèm self-hosted `updateJson` trên nhánh `updates` | `.github/workflows/repack-nomount-proto.yml`, `scripts/repack_nomount_module.sh`, `scripts/publish_nomount_update_json.sh`, `scripts/package_outputs.sh` |
