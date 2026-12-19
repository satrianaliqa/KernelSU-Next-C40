# POCO C40 (`frost`) — KernelSU-Next + SUSFS v2.4.0 (`master` Full Offline Archive)

Branch **`master`** ini adalah arsip **100% offline / self-contained** untuk kernel **POCO C40 (`frost` / JLQ JR510, Linux `5.4.242`, `r11`)** — seluruh source code, patch, toolchain, dan AnyKernel3 sudah tertanam di sini tanpa perlu mengunduh dari server Xiaomi, KernelSU-Next, AOSP, atau osm0sis lagi.

- **Branch `main`** → versi ringkas (*download & patch*).
- **Branch `master` (ini)** → versi lengkap (*truly offline archive*).

## Isi Arsip
- `kernel/` — Full Linux `5.4.242` (`frost-r-oss` @ `47cd8bd8`) + **sudah ter-patch `r11`** (Manual Hooks, SUSFS `v2.4.0`, VFS `readdir` & single-pass `packages.list`, stealth hardening, vendor compat).
- `kernel/KernelSU-Next/` — Full `KernelSU-Next` (`e3292239`, UAPI v5) + **sudah ter-patch SUSFS**.
- `toolchain/clang-r416183b/` — Full AOSP Clang `12.0.5` / LLD `12.0.5` (`r416183b`).
- `AnyKernel3/` — AnyKernel3 (`41f04bdb`) siap pakai dengan `anykernel.sh` POCO C40.
- `configs/`, `anykernel/`, `patches/`, `device_config.gz` — Konfigurasi, patch backup, dan config stock perangkat.

## Cara Build Offline

```bash
git clone -b master --depth=1 https://github.com/satrianaliqa/KernelSU-Next-C40.git
cd KernelSU-Next-C40
chmod +x build.sh
./build.sh
```

Hasil build: `./Image.gz`, `./AnyKernel3-pococ40-kernelsu.zip`, dan `./SHA256SUMS.txt`.

## Lisensi
Mengikuti lisensi kernel Linux ([GPL-2.0](LICENSE)).
