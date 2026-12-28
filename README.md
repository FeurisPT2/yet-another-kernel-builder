# GKI Kernel Auto-Builder (Root + SUSFS + WildKernels Stealth)

**Tiếng Việt** | [English](README_EN.md)

Workflow GitHub Actions tự động biên dịch **Android GKI 2.0 Kernel** theo kiến trúc **WildKernels (`Wild_Kernel_Builder` + `kernel_patches`)**, tối ưu cho thiết bị **Xiaomi / Redmi / POCO (HyperOS / MIUI / Custom ROM có `init_boot`)**, tích hợp đầy đủ các **Root Management** từ [awesome-android-root](https://github.com/awesome-android-root/awesome-android-root) cùng **SUSFS**, **Baseband-guard**, **Stealth Anti-Detection** và **AnyKernel3 / `boot.img`**.

---

## 1. Ma trận 8 dòng GKI hỗ trợ

| `gki_version` | Nhánh AOSP mặc định | AOSP Clang | Nhánh `susfs4ksu` |
| :--- | :--- | :--- | :--- |
| `android12-5.10` | `android12-5.10-lts` | `clang-r416183b` | `gki-android12-5.10` |
| `android13-5.10` | `android13-5.10-lts` | `clang-r416183b` | `gki-android13-5.10` |
| `android13-5.15` | `android13-5.15-lts` | `clang-r450784d` | `gki-android13-5.15` |
| `android14-5.15` | `android14-5.15-lts` | `clang-r450784d` | `gki-android14-5.15` |
| `android14-6.1` *(mặc định)* | `android14-6.1-lts` | `clang-r487747c` | `gki-android14-6.1` |
| `android15-6.6` | `android15-6.6-lts` | `clang-r510928` | `gki-android15-6.6` |
| `android16-6.12` | `android16-6.12-lts` | `clang-r536225` | `gki-android16-6.12` |
| `android17-6.18` | `android17-6.18-lts` | `clang-r596125` | `gki-android17-6.18` *(tự bật khi upstream phát hành)* |

> Mẹo: Có thể điền `kernel_branch_override` (ví dụ `android14-6.1-2025-12`) để khóa đúng bản vá tháng khớp với KMI trên máy Xiaomi.

---

## 2. Danh sách 17 Root Management (`awesome-android-root` + `Wild_KSU`)

### Nhóm KernelSU & Fork (biên dịch trực tiếp vào nhân)
| Giá trị `root_impl` | Dự án | Nhánh mặc định | SUSFS tích hợp sẵn | Ghi chú |
| :--- | :--- | :--- | :---: | :--- |
| `sukisu-nova` *(mặc định)* | `SukiSU-Nova/SukiSU-Nova` | `builtin-new` | Có | Hỗ trợ KPM (`patch_linux`), SUSFS (`INLINE_HOOK`), AVC log spoofing, CPU/vvar spoofing, UTS/version spoofing, module blacklist, hosts redirect, NyaZygisk |
| `kernelsu-next` | `pershoot/KernelSU-Next` / `KernelSU-Next` | `dev-susfs` / `dev` | Có (`dev-susfs`) | Nhánh `pershoot/dev-susfs` (SUSFS v2.x) khi bật SUSFS |
| `bakasu` | `Baka-SU/BakaSU` | `main` | Có | Tiền thân là ReSukiSU |
| `finasu` | `LyraVoid/FinaSU` | `master` | Có | Tích hợp FolkZygisk, Folk-Mount, tự bật `KSU_HOOK_SUSFS_INLINE` |
| `kazesu` | `KazeSU/KazeSU` | `main` | Vá tự động | Dòng SukiSU, hỗ trợ KPM (`patch_linux`), `KSU_STEALTH` & `KSU_KPROBES_HIDE` |
| `kowsu` | `KOWX712/KernelSU` | `master` | Vá tự động | Giao diện Manager tùy biến, đa ngôn ngữ |
| `rksu` | `rksuorg/KernelSU` | `susfs-rksu-master` / `main` | Có (`susfs-rksu-master`) | Hỗ trợ Magic Mount & manual hooks |
| `rexxsu` | `RexxSU/KernelSU` | `rebase` | Vá tự động | Tiếp nối nhánh xxKSU cho kernel non-GKI & GKI (`3.0`–`5.4+` / `arm64-v8a`, `armeabi-v7a`) |
| `samsung-ksu` | `diabl0w/KernelSU` | `main` | Vá tự động | KernelSU hỗ trợ tương thích Samsung DEFEX / RKP / KDP |
| `xeckernel` | `byBOOK10086/XECKernelPro` | `main` | Có | Hỗ trợ LKM/per-app profiles/SUSFS |
| `yukisu` | `Rouyashiki/YukiSU` | `main` | Vá tự động | Nhánh từ SukiSU-Ultra, manager C++ |
| `sakisu` | `XingChenRS/SakiSU` | `main` | Có | Fork hỗ trợ thêm tinh chỉnh vivo/iQOO & GKI |
| `wild-ksu` | `WildKernels/Wild_KSU` | `dev` | Vá tự động | Đã archive trên upstream (giữ để tương thích cũ) |
| `kernelsu` | `tiann/KernelSU` | `main` | Vá tự động | KernelSU gốc |
| `mksu` | `5ec1cff/KernelSU` | `main` | Vá tự động | Nhánh nghiên cứu Magic Mount |

### Nhóm KernelPatch (Binary Image Patching)
| Giá trị `root_impl` | Dự án áp dụng | Cơ chế hoạt động |
| :--- | :--- | :--- |
| `apatch-kernelpatch` | **APatch**, **Aster**, **FolkPatch** | Dùng `bmax121/KernelPatch` (`kptools-linux` + `kpimg-android`) vá trực tiếp vào `Image` khi đóng gói. **Bắt buộc** nhập `kpatch_superkey` (được mask khỏi log CI). |

### Nhóm GKI sạch (không nhúng root kernel)
| Giá trị `root_impl` | Dự án áp dụng | Ghi chú |
| :--- | :--- | :--- |
| `none` | **Magisk** (trên `init_boot`) hoặc GKI thuần | Vẫn có thể hưởng Baseband-guard, Stealth patches, BBR, ThinLTO; sau đó patch `init_boot.img` bằng Magisk Manager trên máy. |

---

## 3. Feature Preset & Lớp Stealth (Ngân hàng VN, VNeID, Play Integrity)

| Preset | Thành phần bật mặc định | Mục đích |
| :--- | :--- | :--- |
| `stealth-max` *(mặc định)* | `SUSFS` + `NoMount-Suite (CONFIG_NOMOUNT=y)` + `Baseband-guard` + `WildKernels Stealth Patches` (`fake_config`, `hide_adb_jdwp_sockets`, `unicode_bypass_fix`, `gki_ptrace`, `69_hide_stuff`) + `BBR` + `ThinLTO` + Stealth Build Identity (`build-user@build-host`) | Tối đa khả năng qua mặt app ngân hàng VN / VNeID / Play Integrity (không hiện mount module trong `/proc/mounts`) và giữ tương thích cao nhất với `vendor_dlkm` của HyperOS (tắt LZ4KD). |
| `full` | Bật tất cả (gồm cả `NoMount-Suite`, `KPM` và `ZRAM/LZ4KD` nếu kernel hỗ trợ) | Dành cho máy muốn đủ tính năng KPM + nén RAM LZ4KD + NoMount. |
| `minimal-root` | Chỉ `Root` + `SUSFS` + `ThinLTO` | Giảm tối đa patch ngoài khi thiết bị kén patch. |
| `custom` | Tự chọn theo từng checkbox bên dưới | Tùy biến chi tiết. |

> **Lưu ý khi dùng NoMount-Suite (`stealth-max` / `full` / `enable_nomount=true`)**: Workflow đã tự động tải và đính kèm sẵn gói **`00_NoMount-Module-*.zip`** (và **Root Manager APK** tương ứng) ngay trong Release/Artifacts — chỉ cần flash bản `00_` này trong Manager (không dùng bản `01_NoMount-Module-LKM.zip` dành cho stock kernel). Chạy `nomount check` trong root shell để kiểm tra trạng thái.

### Gói mở rộng `extra_packs` (kiểu WildKernels)
Cả hai workflow đều có lựa chọn **`extra_packs`** (`none`, `net`, `net+ntsync`, `net+droidspaces`, `net+ntsync+droidspaces`, `ntsync`, `droidspaces`):
- **`net`** *(mặc định)*: Bật `WireGuard` trong nhân, `TTL/HL target`, `TPROXY`, `IPSet`, `CAKE/FQ`, `CIFS` + `CIFS_XATTR` (chủ động bỏ qua `NF_TABLES` để bảo vệ KMI `struct net` cho module gốc). BBR điều khiển riêng qua `enable_bbr` / preset.
- **`ntsync`**: Backport driver `CONFIG_NTSYNC=y` từ WildKernels cho giả lập PC Winlator/Wine/Proton (GKI `5.10`–`6.12`; `android17-6.18` đã có sẵn mainline `drivers/misc/ntsync.c`).
- **`droidspaces`**: Tích hợp `ravindu644/Droidspaces-OSS` (SYSVIPC kABI fix + namespaces/cgroups/veth/bridge) để chạy Docker / LXC / Linux container native trên Android.

---

## 4. Bốn Workflow chính

### 1) Build GKI Kernel (Root + SUSFS + Stealth)
File: `.github/workflows/build-gki-kernel.yml`
- Biên dịch nhân GKI chuẩn từ AOSP `https://android.googlesource.com/kernel/common` (8 dòng từ `android12-5.10` đến `android17-6.18`).
- Hỗ trợ chọn `gki_version = auto` kèm `stock_boot_url`: tự đọc chuỗi `Linux version ...` và `os_patch_level` trong `boot.img` gốc để tự chọn đúng dòng GKI và nhánh KMI tháng (`androidXX-X.XX-YYYY-MM`, fallback `-lts`).
- Xuất ra `*-AnyKernel3.zip`, GKI v4 `boot*.img`, và `*-stock-repacked-boot.img` (nếu có `stock_boot_url`).

### 2) Build Custom Kernel Source to AnyKernel3 (từ Source URL riêng)
File: `.github/workflows/build-custom-source.yml`
- Nhập trực tiếp **Git `kernel_source_url`** (kernel Xiaomi/OEM, kernel tùy biến, cả các cây `4.19` / `5.4` / `5.10`–`6.12`), **`kernel_branch`**, **`kernel_subdir`** (nếu mã nguồn nằm trong thư mục con như `common`) và **`defconfig`** (ví dụ `gki_defconfig` hoặc `vendor/kalama_defconfig`).
- **Tính năng phụ cho Clone URL**:
  - **Repo Private**: Thêm GitHub Secret `CUSTOM_REPO_TOKEN` (PAT có quyền `repo`) trong *Settings → Secrets and variables → Actions* để clone repo private.
  - **`clone_submodules`**: Tự đồng bộ và init submodule an toàn (tự bỏ qua nếu có submodule chết link để không làm fail cả build).
  - **`extra_clone_specs`**: Clone thêm repo phụ (driver/techpack) trực tiếp vào cây kernel theo cú pháp `url[@branch] -> relative/path` (ngăn cách bằng `;`, ví dụ: `https://github.com/org/qcacld-3.0.git@main -> drivers/staging/qcacld-3.0`).
  - **Tự gợi ý `defconfig`**: Nếu nhập sai tên `defconfig`, log lỗi sẽ tự liệt kê danh sách file có sẵn trong `arch/arm64/configs/`.
- Tùy chọn tích hợp đầy đủ **17 Root Management**, **SUSFS**, **NoMount-Suite (`CONFIG_NOMOUNT=y`)**, **Baseband-guard**, **KPM**, **WildKernels Stealth Patches**, **LZ4KD**, **BBR**, **LTO**.
- Tự động đóng gói ra **`*-AnyKernel3.zip`** (dùng `anykernel_url` riêng nếu nhập, hoặc mặc định dựng trên `osm0sis` `ak3-core.sh` với banner `yet-another-kernel-builder` sạch branding) — không cần `boot.img`.
- **Ví dụ cấu hình Lenovo Legion Y700 Gen 4 (`elden` / SM8750)**:
  - `kernel_source_url`: `https://github.com/turbo-boo/android_kernel_lenovo_sm8750.git`
  - `kernel_branch`: `lineage-23.2` (`6.6.139`, dùng `clang-r510928`)
  - `defconfig`: `gki_defconfig vendor/sun_perf.config`
  - `gki_series`: `android15-6.6`

### 3) Repack NoMount-Suite Module (Custom Netlink Proto)
File: `.github/workflows/repack-nomount-proto.yml`
- Đóng gói nhanh (~30 giây) module **`00_NoMount-Module-vX.Y.Z-proto<N>.zip`** từ bản phát hành mới nhất của `Bouteillepleine/NoMount-Suite` (hiện tại `v1.4.1`) cho các máy phải đổi cổng Netlink (ví dụ Redmi K60 Ultra dùng `nomount_nl_proto=27`). Tự biên dịch lại `bin/arm64-v8a/nm`, cập nhật `nomount.sha256sums`, và trỏ `updateJson=` trong `module.prop` về nhánh `updates` của chính repo này (`https://raw.githubusercontent.com/<owner>/<repo>/updates/nomount-proto<N>.json`) để Manager tự kiểm tra/cập nhật bản `proto<N>` mà không bị ghi đè về proto 29.

### 4) Clear GitHub Actions Cache
File: `.github/workflows/clear-cache.yml`
- Dọn nhanh cache (`ccache-`, `clang-` hoặc toàn bộ cache) khi chạm giới hạn 10 GB của GitHub Actions hoặc cần build sạch từ đầu.

---

## 5. Tra cứu `uname -r` & Flash trên Xiaomi (`init_boot`)

1. Kiểm tra phiên bản kernel hiện tại của máy Xiaomi qua ADB hoặc *Cài đặt → Giới thiệu điện thoại → Phiên bản Kernel*:
   ```bash
   adb shell uname -r
   ```
   - Ví dụ `6.1.75-android14-11-...` → chọn `gki_version = android14-6.1` (hoặc đặt `gki_version = auto` kèm `stock_boot_url`).
   - Ví dụ `6.6.30-android15-8-...` → chọn `gki_version = android15-6.6`.
   - Ví dụ `5.15.148-android13-8-...` → chọn `gki_version = android13-5.15`.
2. **Cách flash an toàn trên máy có `init_boot`**:
   - **Ưu tiên 1 (`*-AnyKernel3.zip`)**: Đóng gói AnyKernel3 chuẩn `ak3-core.sh`, flash qua TWRP/OrangeFox hoặc app Kernel Manager — tự giữ nguyên header/cấu trúc `boot` gốc của thiết bị.
   - **Ưu tiên 2 (`*-stock-repacked-boot.img` / `*-repacked-boot.img`)**: Tự giải nén và đóng gói lại bằng Python chuẩn AOSP (`unpack_bootimg.py` + `mkbootimg.py`), giữ nguyên hoàn toàn ramdisk/header/nén gốc rồi flash bằng `fastboot flash boot <file>.img`.
   - **Lưu ý**: Kernel GKI nằm ở phân vùng **`boot`** (`boot_a`/`boot_b`), **không** flash `boot.img` đè lên phân vùng `init_boot`! Luôn giữ sẵn `boot.img` gốc của ROM để cứu máy qua `fastboot flash boot stock_boot.img` nếu cần.

---

## 6. Đẩy lên GitHub & Chạy Workflow

```bash
git init
git add .
git commit -m "feat: add GKI kernel builder workflow with WildKernels stealth & root options"
git branch -M main
git remote add origin https://github.com/<username>/<repo>.git
git push -u origin main
```

Sau khi push, vào tab **Actions** trên GitHub, chọn **Build GKI Kernel (Root + SUSFS + Stealth)** hoặc **Build Custom Kernel Source to AnyKernel3** → **Run workflow**, điền cấu hình và tải kết quả ở **Artifacts** hoặc **Releases**.

> **Ghi chú Antigravity Skills**: `find-skills` và bộ `ponytail` được cài trong `.agents/skills/`; plugin **Superpowers** cài từ Antigravity Marketplace.
