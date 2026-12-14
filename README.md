# GKI Kernel Auto-Builder (Root + SUSFS + WildKernels Stealth)

Workflow GitHub Actions tự động biên dịch **Android GKI 2.0 Kernel** theo kiến trúc **WildKernels (`Wild_Kernel_Builder` + `kernel_patches`)**, tối ưu cho thiết bị **Xiaomi / Redmi / POCO (HyperOS / MIUI / Custom ROM có `init_boot`)**, tích hợp đầy đủ các **Root Management** từ [awesome-android-root](https://github.com/awesome-android-root/awesome-android-root) cùng **SUSFS**, **Baseband-guard**, **Stealth Anti-Detection** và **AnyKernel3 / `boot.img`**.

---

## 1. Ma trận 7 dòng GKI hỗ trợ

| `gki_version` | Nhánh AOSP mặc định | AOSP Clang | Nhánh `susfs4ksu` |
| :--- | :--- | :--- | :--- |
| `android12-5.10` | `android12-5.10-lts` | `clang-r416183b` | `gki-android12-5.10` |
| `android13-5.10` | `android13-5.10-lts` | `clang-r416183b` | `gki-android13-5.10` |
| `android13-5.15` | `android13-5.15-lts` | `clang-r450784e` | `gki-android13-5.15` |
| `android14-5.15` | `android14-5.15-lts` | `clang-r450784e` | `gki-android14-5.15` |
| `android14-6.1` *(mặc định)* | `android14-6.1-lts` | `clang-r487747c` | `gki-android14-6.1` |
| `android15-6.6` | `android15-6.6-lts` | `clang-r510928` | `gki-android15-6.6` |
| `android16-6.12` | `android16-6.12-lts` | `clang-r536225` | `gki-android16-6.12` |

> Mẹo: Có thể điền `kernel_branch_override` (ví dụ `android14-6.1-2025-12`) để khóa đúng bản vá tháng khớp với KMI trên máy Xiaomi.

---

## 2. Danh sách 15 Root Management (`awesome-android-root` + `Wild_KSU`)

### Nhóm KernelSU & Fork (biên dịch trực tiếp vào nhân)
| Giá trị `root_impl` | Dự án | Nhánh mặc định | SUSFS tích hợp sẵn | Ghi chú |
| :--- | :--- | :--- | :---: | :--- |
| `sukisu-nova` *(mặc định)* | `SukiSU-Nova/SukiSU-Nova` | `builtin` | Có | Hỗ trợ KPM (`patch_linux`), SUSFS, NyaZygisk |
| `kernelsu-next` | `pershoot/KernelSU-Next` / `KernelSU-Next` | `next-susfs` / `dev` | Có (`next-susfs`) | Nhánh `pershoot/next-susfs` khi bật SUSFS |
| `bakasu` | `Baka-SU/BakaSU` | `main` | Có | Tiền thân là ReSukiSU |
| `finasu` | `LyraVoid/FinaSU` | `master` | Có | Tích hợp FolkZygisk, Folk-Mount |
| `kazesu` | `KazeSU/KazeSU` | `main` | Vá tự động | Dòng SukiSU, hỗ trợ KPM (`patch_linux`) |
| `kowsu` | `KOWX712/KernelSU` | `master` | Vá tự động | Giao diện Manager tùy biến, đa ngôn ngữ |
| `rksu` | `rksuorg/KernelSU` | `susfs-rksu-master` / `main` | Có (`susfs-rksu-master`) | Hỗ trợ Magic Mount & manual hooks |
| `xeckernel` | `byBOOK10086/XECKernelPro` | `fresh-main` | Có | Hỗ trợ LKM/per-app profiles/SUSFS |
| `yukisu` | `Rouyashiki/YukiSU` | `main` | Vá tự động | Nhánh từ SukiSU-Ultra, manager C++ |
| `sakisu` | `XingChenRS/SakiSU` | `main` | Có | Fork hỗ trợ thêm tinh chỉnh vivo/iQOO & GKI |
| `wild-ksu` | `WildKernels/Wild_KSU` | `dev` | Vá tự động | Fork KernelSU của WildKernels |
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

> **Lưu ý khi dùng NoMount-Suite (`stealth-max` / `full` / `enable_nomount=true`)**: Sau khi flash kernel đã tích hợp sẵn `CONFIG_NOMOUNT=y`, hãy flash gói **`00_NoMount-Module.zip`** từ [NoMount-Suite Releases](https://github.com/Bouteillepleine/NoMount-Suite/releases/latest) (không dùng gói `01_NoMount-Module-LKM.zip` dành cho stock kernel). Chạy `nomount check` trong root shell để kiểm tra trạng thái.

---

## 4. Làm việc với `boot.img` (2 chế độ)

### Cách 1: Chuyển nhanh `boot.img` → `AnyKernel3.zip` (~30 giây)
Dùng workflow **Convert boot.img to AnyKernel3 (Fast + Optional KernelPatch)** (`.github/workflows/boot-to-anykernel3.yml`):
- Truyền `boot_img_url` (link trực tiếp `boot.img` gốc hoặc GKI đã build sẵn).
- Tự động giải nén `kernel` (`raw` / `gz` / `lz4`), đọc `uname -r`, đóng gói thành `WildKernels/AnyKernel3` (`gki-2.0`) `.zip` và xuất kèm `repacked-boot.img` (giữ nguyên header & kiểu nén gốc).
- Tùy chọn vá nhị phân ngay vào `Image`:
  - `patch_kernelpatch=true` + `kpatch_superkey`: vá **bmax121/KernelPatch** (dùng với **APatch / Aster / FolkPatch**).
  - `patch_sukisu_kpm=true`: vá `patch_linux` để nạp `.kpm` trên SukiSU.

### Cách 2: Tự nhận diện KMI từ `stock_boot_url` khi Build từ Source
Trong workflow **Build GKI Kernel (Root + SUSFS + Stealth)**:
- Chọn `gki_version = auto` và điền `stock_boot_url`.
- `scripts/detect_boot_info.sh` sẽ tự đọc chuỗi `Linux version ...` và `os_patch_level` trong `boot.img` gốc, tự chọn đúng dòng GKI (`android14-6.1`, `android15-6.6`, ...) và (khi `auto_match_kmi_branch=true`) tự khớp nhánh KMI theo tháng (`android14-6.1-YYYY-MM`, fallback `-lts`).
- Cuối build xuất ra đủ cả `*-AnyKernel3.zip` lẫn `*-stock-repacked-boot.img`.

### So sánh: Vá KernelPatch (binary) vs Biên dịch từ Source (SUSFS + BBG)

| Tiêu chí | Vá `KernelPatch` trên `boot.img` gốc | Compile từ Source (KernelSU / SukiSU + SUSFS + BBG) |
| :--- | :--- | :--- |
| **Thời gian chạy CI** | ~30 giây | ~15–25 phút |
| **Độ khớp KMI / module hãng** | 100% giữ nguyên `Image` gốc của Xiaomi | Khớp theo nhánh AOSP KMI + xóa `abi_gki_protected_exports_*` |
| **Hỗ trợ Root & KPM** | Có (**APatch / Aster / FolkPatch**, nạp `.kpm`, inline/syscall hook) | Có đầy đủ (**SukiSU-Nova / KernelSU-Next / 13 fork**, hỗ trợ KPM ở SukiSU/KazeSU) |
| **SUSFS & Baseband-guard** | **Không** (do chỉ vá nhị phân `Image`, không sửa source VFS/LSM) | **Có đầy đủ** (`SUSFS`, `Baseband-guard`, `fake_config`, `hide_adb_jdwp_sockets`...) |
| **Phù hợp với** | Cần root nhanh + giữ nguyên 100% kernel hãng, hoặc dùng `.kpm` | Cần **ẩn root tối đa** cho app Ngân hàng VN, VNeID, Play Integrity |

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
   - **Ưu tiên 1 (`*-AnyKernel3.zip`)**: Dùng `WildKernels/AnyKernel3` (`gki-2.0`), flash qua TWRP/OrangeFox hoặc app Kernel Manager — tự giữ nguyên header/cấu trúc `boot` gốc của Xiaomi.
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

Sau khi push, vào tab **Actions** trên GitHub, chọn **Build GKI Kernel (Root + SUSFS + Stealth)** hoặc **Convert boot.img to AnyKernel3 (Fast + Optional KernelPatch)** → **Run workflow**, điền cấu hình và tải kết quả ở **Artifacts** hoặc **Releases**.

> **Ghi chú Antigravity Skills**: `find-skills` và bộ `ponytail` được cài trong `.agents/skills/`; plugin **Superpowers** cài từ Antigravity Marketplace.
