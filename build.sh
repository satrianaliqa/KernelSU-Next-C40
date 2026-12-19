#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
KERNEL_DIR="${ROOT_DIR}/kernel"
OUT_DIR="${ROOT_DIR}/out"
TOOLCHAIN_DIR="${ROOT_DIR}/toolchain/clang-r416183b"
AK3_DIR="${ROOT_DIR}/AnyKernel3"

JOBS="${JOBS:-$(nproc)}"

mkdir -p "${OUT_DIR}"

for req in "${TOOLCHAIN_DIR}/bin/clang" "${KERNEL_DIR}/Makefile" "${KERNEL_DIR}/KernelSU-Next/kernel/Kconfig" "${AK3_DIR}/anykernel.sh"; do
    if [ ! -e "${req}" ]; then
        echo "ERROR: Required offline component missing: ${req}" >&2
        exit 1
    fi
done

echo "[1/3] Using bundled offline toolchain, kernel (pre-patched r11), and AnyKernel3..."
ln -sfn ../KernelSU-Next/kernel "${KERNEL_DIR}/drivers/kernelsu"

export PATH="${TOOLCHAIN_DIR}/bin:${PATH}"
MAKE_ARGS=(
    -C "${KERNEL_DIR}"
    O="${OUT_DIR}"
    ARCH=arm64
    CROSS_COMPILE=aarch64-linux-gnu-
    CC=clang
    LD=ld.lld
    AR=llvm-ar
    NM=llvm-nm
    OBJCOPY=llvm-objcopy
    OBJDUMP=llvm-objdump
    STRIP=llvm-strip
    LLVM=1
    LLVM_IAS=1
    KBUILD_BUILD_USER=builder
    KBUILD_BUILD_HOST=mi-server
    KSU_VERSION_OVERRIDE=33313
    KSU_VERSION_TAG_OVERRIDE=v3.4.0-legacy
    KCFLAGS="-Wno-error -Wno-strict-prototypes -Wno-vla-extension"
)

echo "[2/3] Configuring & compiling Image.gz offline (-j${JOBS})..."
make "${MAKE_ARGS[@]}" gki_defconfig
(
    cd "${KERNEL_DIR}"
    ARCH=arm64 "${KERNEL_DIR}/scripts/kconfig/merge_config.sh" -m -O "${OUT_DIR}" \
        "${OUT_DIR}/.config" \
        arch/arm64/configs/vendor/jr510_JGKI.config \
        arch/arm64/configs/vendor/jr510_JGKI-perfuser.config \
        "${ROOT_DIR}/configs/ksu-next.fragment"
)
make "${MAKE_ARGS[@]}" olddefconfig

for cfg in \
    "CONFIG_KSU=y" \
    "CONFIG_KSU_MANUAL_HOOK=y" \
    "CONFIG_KSU_SUSFS=y" \
    "CONFIG_SHADOW_CALL_STACK=y" \
    "CONFIG_OVERLAY_FS=y" \
    "CONFIG_DEFAULT_BBR=y" \
    "CONFIG_DEFAULT_FQ=y" \
    "CONFIG_CRYPTO_LZ4HC=y" \
    "# CONFIG_KSU_SUSFS_ENABLE_LOG is not set"; do
    if ! grep -Fxq "${cfg}" "${OUT_DIR}/.config"; then
        echo "ERROR: Expected config '${cfg}' missing after olddefconfig!" >&2
        exit 1
    fi
done

make -j"${JOBS}" "${MAKE_ARGS[@]}" Image.gz
cp -f "${OUT_DIR}/arch/arm64/boot/Image.gz" "${ROOT_DIR}/Image.gz"

echo "[3/3] Packaging AnyKernel3 zip offline..."
rm -f "${AK3_DIR}/Image.gz" "${ROOT_DIR}/AnyKernel3-pococ40-kernelsu.zip"
cp -f "${ROOT_DIR}/anykernel/anykernel.sh" "${AK3_DIR}/anykernel.sh"
cp -f "${ROOT_DIR}/Image.gz" "${AK3_DIR}/Image.gz"
(
    cd "${AK3_DIR}"
    zip -r9 "${ROOT_DIR}/AnyKernel3-pococ40-kernelsu.zip" . -x ".git*" "README.md" "LICENSE" ".github*"
)

(
    cd "${ROOT_DIR}"
    sha256sum Image.gz AnyKernel3-pococ40-kernelsu.zip > SHA256SUMS.txt
)

echo ""
echo "Offline build succeeded!"
cat "${ROOT_DIR}/SHA256SUMS.txt"
