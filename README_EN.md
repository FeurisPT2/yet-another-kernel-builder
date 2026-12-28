# GKI Kernel Auto-Builder (Root + SUSFS + WildKernels Stealth)

[Tiếng Việt](README.md) | **English**

Automated GitHub Actions workflows to build **Android GKI 2.0** and custom-source kernels using a **WildKernels (`Wild_Kernel_Builder` + `kernel_patches`)** architecture, optimized for **Xiaomi / Redmi / POCO / Lenovo (`init_boot` / GKI 2.0)** devices with full support for **Root Implementations** from [awesome-android-root](https://github.com/awesome-android-root/awesome-android-root), **SUSFS**, **NoMount-Suite**, **Baseband-guard**, **KPM**, **Stealth Anti-Detection**, **NTSync**, **DroidSpaces**, and **AnyKernel3 / `boot.img`**.

---

## 1. Supported GKI Matrix (8 Series)

| `gki_version` | Default AOSP Branch | AOSP Clang | `susfs4ksu` Branch |
| :--- | :--- | :--- | :--- |
| `android12-5.10` | `android12-5.10-lts` | `clang-r416183b` | `gki-android12-5.10` |
| `android13-5.10` | `android13-5.10-lts` | `clang-r416183b` | `gki-android13-5.10` |
| `android13-5.15` | `android13-5.15-lts` | `clang-r450784d` | `gki-android13-5.15` |
| `android14-5.15` | `android14-5.15-lts` | `clang-r450784d` | `gki-android14-5.15` |
| `android14-6.1` *(default)* | `android14-6.1-lts` | `clang-r487747c` | `gki-android14-6.1` |
| `android15-6.6` | `android15-6.6-lts` | `clang-r510928` | `gki-android15-6.6` |
| `android16-6.12` | `android16-6.12-lts` | `clang-r536225` | `gki-android16-6.12` |
| `android17-6.18` | `android17-6.18-lts` | `clang-r596125` | `gki-android17-6.18` *(auto-enabled once published upstream)* |

> Tip: Set `kernel_branch_override` (for example `android15-6.6-2026-07` or `android13-5.15-2026-12`) to pin a specific monthly AOSP release branch matching your device's KMI and security patch level.

---

## 2. 17 Supported Root Implementations (`awesome-android-root` + `Wild_KSU`)

### In-Tree KernelSU & Forks (compiled into the kernel)
| `root_impl` | Upstream Repository | Default Branch | Native SUSFS | Notes |
| :--- | :--- | :--- | :---: | :--- |
| `sukisu-nova` *(default)* | `SukiSU-Nova/SukiSU-Nova` | `builtin-new` | Yes | Supports KPM (built from `SukiSU_KernelPatch_patch` `HEAD`, including ARM64 BTI & MTE fixes), SUSFS (`INLINE_HOOK`), AVC log spoofing, CPU/vvar spoofing, UTS/version spoofing, module blacklist, hosts redirect, adbroot, NyaZygisk |
| `kernelsu-next` | `pershoot/KernelSU-Next` / `KernelSU-Next` | `dev-susfs` / `dev` | Yes (`dev-susfs`) | Uses `pershoot/dev-susfs` (SUSFS v2.x) when SUSFS is enabled |
| `bakasu` | `Baka-SU/BakaSU` | `main` | Yes | Formerly ReSukiSU |
| `finasu` | `LyraVoid/FinaSU` | `master` | Yes | Integrates FolkZygisk, Folk-Mount, auto-enables `KSU_HOOK_SUSFS_INLINE` |
| `kazesu` | `KazeSU/KazeSU` | `main` | Auto-patched | SukiSU lineage, supports KPM (`patch_linux`), `KSU_STEALTH` & `KSU_KPROBES_HIDE` |
| `kowsu` | `KOWX712/KernelSU` | `master` | Auto-patched | Custom multi-language Manager UI |
| `rksu` | `rksuorg/KernelSU` | `susfs-rksu-master` / `main` | Yes (`susfs-rksu-master`) | Supports Magic Mount & manual hooks |
| `rexxsu` | `RexxSU/KernelSU` | `rebase` | Auto-patched | Continuation of xxKSU for non-GKI & GKI (`3.0`–`5.4+` / `arm64-v8a`, `armeabi-v7a`) |
| `samsung-ksu` | `diabl0w/KernelSU` | `main` | Auto-patched | KernelSU with Samsung DEFEX / RKP / KDP compatibility |
| `xeckernel` | `byBOOK10086/XECKernelPro` | `main` | Yes | Supports LKM, per-app profiles, and SUSFS |
| `yukisu` | `Rouyashiki/YukiSU` | `main` | Auto-patched | SukiSU-Ultra fork with C++ manager |
| `sakisu` | `XingChenRS/SakiSU` | `main` | Yes | Fork with additional vivo/iQOO & GKI tweaks |
| `wild-ksu` | `WildKernels/Wild_KSU` | `dev` | Auto-patched | Archived upstream (retained for compatibility) |
| `kernelsu` | `tiann/KernelSU` | `main` | Auto-patched | Official upstream KernelSU |
| `mksu` | `5ec1cff/KernelSU` | `main` | Auto-patched | Magic Mount reference branch |

### KernelPatch Group (Binary Image Patching)
| `root_impl` | Applicable Projects | Mechanism |
| :--- | :--- | :--- |
| `apatch-kernelpatch` | **APatch**, **Aster**, **FolkPatch** | Uses `bmax121/KernelPatch` (`kptools-linux` + `kpimg-android`) to patch the built `Image` directly during packaging. **Requires** `kpatch_superkey` (masked from CI logs). |

### Clean GKI Group (no in-kernel root)
| `root_impl` | Applicable Projects | Notes |
| :--- | :--- | :--- |
| `none` | **Magisk** (on `init_boot`) or pure GKI | Still supports Baseband-guard, Stealth patches, BBR, ThinLTO, and `extra_packs`; patch `init_boot.img` with Magisk Manager on-device afterwards. |

---

## 3. Feature Presets & Stealth Stack

| Preset | Enabled by Default | Purpose |
| :--- | :--- | :--- |
| `stealth-max` *(default)* | `SUSFS` + `NoMount-Suite (CONFIG_NOMOUNT=y)` + `Baseband-guard` + `WildKernels Stealth Patches` (`fake_config`, `hide_adb_jdwp_sockets`, `unicode_bypass_fix`, `gki_ptrace`, `69_hide_stuff`) + `BBR` + `ThinLTO` + Stealth Build Identity (`build-user@build-host`) | Maximum compatibility with strict apps (banking apps, Play Integrity) with no module mounts in `/proc/mounts`, while keeping stock `vendor_dlkm` compatibility (`LZ4KD` disabled). |
| `full` | All features enabled (including `NoMount-Suite`, `KPM`, and `ZRAM/LZ4KD` where supported) | For setups wanting KPM + LZ4KD RAM compression + NoMount. |
| `minimal-root` | `Root` + `SUSFS` + `ThinLTO` only | Minimal patch footprint for sensitive kernel trees. |
| `custom` | Controlled individually via workflow checkboxes | Fine-grained customization. |

> **NoMount-Suite Note (`stealth-max` / `full` / `enable_nomount=true`)**: Workflows automatically fetch and bundle **`00_NoMount-Module-*.zip`** and the matching **Root Manager APK** directly in Releases/Artifacts. Use the `00_` zip for kernels built with `CONFIG_NOMOUNT=y` (not `01_NoMount-Module-LKM.zip`). Verify in a root shell with `nomount check`.

### Optional `extra_packs` (WildKernels-style Extensions)
Both build workflows accept **`extra_packs`** (`none`, `net`, `net+ntsync`, `net+droidspaces`, `net+ntsync+droidspaces`, `ntsync`, `droidspaces`):
- **`net`** *(default)*: Enables in-kernel `WireGuard`, `TTL/HL` targets, `TPROXY`, `IPSet`, `CAKE/FQ`, and `CIFS` + `CIFS_XATTR` (intentionally omits `NF_TABLES` to preserve `struct net` KMI for vendor modules). TCP BBR is controlled separately via `enable_bbr` / preset.
- **`ntsync`**: Backports `CONFIG_NTSYNC=y` from WildKernels (`5.10`–`6.12`; `android17-6.18` includes mainline native `drivers/misc/ntsync.c`) with `/dev/ntsync` permissions `0666` (`gpu_device`) for **Winlator / Wine / Proton** PC emulation.
- **`droidspaces`**: Integrates `ravindu644/Droidspaces-OSS` (GKI kABI-safe `SYSVIPC` padding patch + namespaces, cgroups, `veth`, `bridge`, `macvlan`, `tmpfs` POSIX ACL/xattr, `IPv6 NAT66`, and `UFW/Fail2Ban` netfilter options) for native Docker / LXC / Linux containers on Android. To keep GKI KMI 100% intact, `CONFIG_CGROUP_DEVICE`, `CONFIG_CGROUP_PIDS`, and `CONFIG_CFS_BANDWIDTH` are omitted on GKI (`android*`) and enabled only on non-GKI (`kernel-*`) trees.

---

## 4. Workflows (4)

### 1) Build GKI Kernel (Root + SUSFS + Stealth)
File: `.github/workflows/build-gki-kernel.yml`
- Builds AOSP GKI kernels from `https://android.googlesource.com/kernel/common` across 8 series (`android12-5.10` to `android17-6.18`).
- Supports `gki_version = auto` with `stock_boot_url`: automatically inspects `Linux version ...` and `os_patch_level` inside your stock `boot.img` to pick the matching GKI series and monthly KMI branch (`androidXX-X.XX-YYYY-MM`, falling back to `-lts`).
- Outputs `*-AnyKernel3.zip`, GKI v4 `boot*.img`, `BUILD_INFO.md`, `.config`, `SHA256SUMS.txt`, companion `00_NoMount-Module-*.zip` + Root Manager APK, and `*-stock-repacked-boot.img` (when `stock_boot_url` is provided).

### 2) Build Custom Kernel Source to AnyKernel3
File: `.github/workflows/build-custom-source.yml`
- Clones any custom Git **`kernel_source_url`** (Xiaomi/OEM sources, custom `4.19` / `5.4` / `5.10`–`6.12` trees), **`kernel_branch`**, **`kernel_subdir`** (e.g., `common`), and **`defconfig`** (e.g., `gki_defconfig` or `vendor/kalama_defconfig`).
- **Clone URL & Source Features**:
  - **Private Repositories**: Set GitHub Secret `CUSTOM_REPO_TOKEN` (PAT with `repo` scope) under *Settings → Secrets and variables → Actions*.
  - **`clone_submodules`**: Safely initializes submodules (automatically skips dead submodule URLs instead of failing the build).
  - **`extra_clone_specs`**: Clones additional driver/techpack repos directly into the kernel tree using `url[@branch] -> relative/path` separated by `;` (e.g., `https://github.com/org/qcacld-3.0.git@main -> drivers/staging/qcacld-3.0`).
  - **Auto Defconfig Hints**: On an invalid `defconfig` name, logs list available configs in `arch/arm64/configs/`.
- Supports all **17 Root Implementations**, **SUSFS**, **NoMount-Suite (`CONFIG_NOMOUNT=y`)**, **Baseband-guard**, **KPM**, **WildKernels Stealth Patches**, **LZ4KD**, **BBR**, **LTO**, and **`extra_packs`**.
- Packages cleanly into **`*-AnyKernel3.zip`** (via a custom `anykernel_url` or default clean `osm0sis` `ak3-core.sh`) with no `boot.img` input required.
- **Example — Lenovo Legion Y700 Gen 4 (`elden` / SM8750)**:
  - `kernel_source_url`: `https://github.com/turbo-boo/android_kernel_lenovo_sm8750.git`
  - `kernel_branch`: `lineage-23.2` (`6.6.139`, `clang-r510928`)
  - `defconfig`: `gki_defconfig vendor/sun_perf.config`
  - `gki_series`: `android15-6.6`

### 3) Repack NoMount-Suite Module (Custom Netlink Proto)
File: `.github/workflows/repack-nomount-proto.yml`
- Fast (~30s) repack workflow producing **`00_NoMount-Module-vX.Y.Z-proto<N>.zip`** from the latest `Bouteillepleine/NoMount-Suite` release (currently `v1.4.1`) for devices using a custom Netlink protocol (e.g., Redmi K60 Ultra `nomount_nl_proto=27`). Recompiles `bin/arm64-v8a/nm`, regenerates `nomount.sha256sums`, and points `updateJson=` in `module.prop` to this repo's own `updates` branch (`https://raw.githubusercontent.com/<owner>/<repo>/updates/nomount-proto<N>.json`) so Manager updates safely to our `proto<N>` builds instead of reverting to upstream proto 29.

### 4) Clear GitHub Actions Cache
File: `.github/workflows/clear-cache.yml`
- Quickly prunes `ccache-`, `clang-`, or all GitHub Actions caches when approaching the 10 GB quota or performing a clean rebuild.

---

## 5. Checking `uname -r` & Flashing Safely (`init_boot` / GKI 2.0)

1. Check your current kernel string via ADB or *Settings → About device → Kernel version*:
   ```bash
   adb shell uname -r
   ```
   - `6.6.x-android15-8-...` → choose `gki_version = android15-6.6`
   - `6.1.x-android14-11-...` → choose `gki_version = android14-6.1` (or `auto` + `stock_boot_url`)
   - `5.15.x-android13-8-...` → choose `gki_version = android13-5.15`
2. **Recommended flashing order**:
   - **Option 1 (`*-AnyKernel3.zip`)**: Standard `ak3-core.sh` AnyKernel3 package; flash via a Kernel Manager or custom recovery to preserve your device's stock boot header and partitions.
   - **Option 2 (`*-stock-repacked-boot.img` / `*-repacked-boot.img`)**: Repacked from your stock `boot.img` using AOSP `unpack_bootimg.py` + `mkbootimg.py` (`fastboot flash boot <file>.img`).
   - **Important**: On GKI 2.0 devices, the kernel lives in the **`boot`** partition (`boot_a` / `boot_b`) — **never** flash `boot.img` onto `init_boot`. Always keep a backup of your stock `boot.img` for recovery via `fastboot flash boot stock_boot.img`.

---

## 6. Push to GitHub & Run Workflows

```bash
git init
git add .
git commit -m "feat: add GKI kernel builder workflow with WildKernels stealth & root options"
git branch -M main
git remote add origin https://github.com/<username>/<repo>.git
git push -u origin main
```

Open the **Actions** tab on GitHub, pick **Build GKI Kernel (Root + SUSFS + Stealth)** or **Build Custom Kernel Source to AnyKernel3**, click **Run workflow**, fill in your target options, and download outputs from **Artifacts** or **Releases**.

> **Antigravity Skills Note**: `find-skills`, `gh-fix-ci`, and `ponytail` skills live in `.agents/skills/`; the **Superpowers** plugin is installed via Antigravity Marketplace.
