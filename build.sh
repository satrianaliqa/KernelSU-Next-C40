#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WORK_DIR="${ROOT_DIR}/work"
KERNEL_DIR="${WORK_DIR}/kernel"
OUT_DIR="${WORK_DIR}/out"
TOOLCHAIN_DIR="${ROOT_DIR}/toolchain/clang-r416183b"

KERNEL_REPO="https://github.com/MiCode/Xiaomi_Kernel_OpenSource.git"
KERNEL_BRANCH="frost-r-oss"
KERNEL_COMMIT="47cd8bd80c2c910ed35feadf16e41785fd114603"
KSU_REPO="https://github.com/KernelSU-Next/KernelSU-Next.git"
KSU_COMMIT="e3292239f3b8384cc52bdc6f23995d643271a7ce"
AK3_REPO="https://github.com/osm0sis/AnyKernel3.git"
AK3_COMMIT="41f04bdb4ee30a44e429c2c1131d5e8bb32b15f1"
CLANG_GIT_REPO="https://github.com/LineageOS/android_prebuilts_clang_kernel_linux-x86_clang-r416183b.git"
CLANG_COMMIT="54220fd601050b350b2af7adc913089ebf0e7aed"
CLANG_URL="https://android.googlesource.com/platform/prebuilts/clang/host/linux-x86/+archive/refs/heads/android12-release/clang-r416183b.tar.gz"

JOBS="${JOBS:-$(nproc)}"

clone_pinned() {
    local url="$1"
    local sha="$2"
    local dir="$3"
    local branch="${4:-}"

    if [ ! -d "${dir}/.git" ]; then
        mkdir -p "${dir}"
        git init -q "${dir}"
        git -C "${dir}" remote add origin "${url}"
    fi
    if ! git -C "${dir}" cat-file -e "${sha}^{commit}" 2>/dev/null; then
        if ! git -C "${dir}" fetch --depth=1 origin "${sha}"; then
            if [ -n "${branch}" ]; then
                git -C "${dir}" fetch --depth=1 origin "${branch}"
            else
                git -C "${dir}" fetch origin
            fi
        fi
    fi
    git -C "${dir}" checkout -f "${sha}"
}

mkdir -p "${WORK_DIR}" "${OUT_DIR}" "${ROOT_DIR}/toolchain"

if [ ! -d "${TOOLCHAIN_DIR}/bin" ]; then
    echo "[1/6] Downloading AOSP clang-r416183b @ ${CLANG_COMMIT}..."
    rm -rf "${TOOLCHAIN_DIR}"
    if ! clone_pinned "${CLANG_GIT_REPO}" "${CLANG_COMMIT}" "${TOOLCHAIN_DIR}"; then
        echo "GitHub mirror failed, falling back to android.googlesource.com..."
        rm -rf "${TOOLCHAIN_DIR}"
        mkdir -p "${TOOLCHAIN_DIR}"
        curl -fL --retry 3 --retry-delay 5 "${CLANG_URL}" -o "${WORK_DIR}/clang-r416183b.tar.gz"
        tar -xzf "${WORK_DIR}/clang-r416183b.tar.gz" -C "${TOOLCHAIN_DIR}"
        rm -f "${WORK_DIR}/clang-r416183b.tar.gz"
    fi
else
    echo "[1/6] Using existing toolchain at ${TOOLCHAIN_DIR}"
fi

if [ ! -d "${KERNEL_DIR}/.git" ]; then
    echo "[2/6] Cloning Xiaomi frost-r-oss kernel source @ ${KERNEL_COMMIT}..."
    clone_pinned "${KERNEL_REPO}" "${KERNEL_COMMIT}" "${KERNEL_DIR}" "${KERNEL_BRANCH}"
else
    echo "[2/6] Resetting existing kernel source to ${KERNEL_COMMIT}..."
    clone_pinned "${KERNEL_REPO}" "${KERNEL_COMMIT}" "${KERNEL_DIR}" "${KERNEL_BRANCH}"
    git -C "${KERNEL_DIR}" clean -fd -e KernelSU-Next -e drivers/kernelsu
fi

echo "[3/6] Preparing KernelSU-Next @ ${KSU_COMMIT}..."
clone_pinned "${KSU_REPO}" "${KSU_COMMIT}" "${KERNEL_DIR}/KernelSU-Next"
git -C "${KERNEL_DIR}/KernelSU-Next" clean -fd
ln -sfn ../KernelSU-Next/kernel "${KERNEL_DIR}/drivers/kernelsu"

echo "[4/6] Applying POCO C40 + KernelSU-Next + SUSFS patches..."
git -C "${KERNEL_DIR}" apply --check "${ROOT_DIR}/patches/0001-pococ40-kernelsu-next.patch"
git -C "${KERNEL_DIR}" apply "${ROOT_DIR}/patches/0001-pococ40-kernelsu-next.patch"
git -C "${KERNEL_DIR}/KernelSU-Next" apply --check "${ROOT_DIR}/patches/0002-kernelsu-next-susfs.patch"
git -C "${KERNEL_DIR}/KernelSU-Next" apply "${ROOT_DIR}/patches/0002-kernelsu-next-susfs.patch"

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
    KCFLAGS="-Wno-error -Wno-strict-prototypes -Wno-vla-extension"
)

echo "[5/6] Configuring & compiling Image.gz (-j${JOBS})..."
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

echo "[6/6] Packaging AnyKernel3 zip @ ${AK3_COMMIT}..."
AK3_DIR="${WORK_DIR}/AnyKernel3"
clone_pinned "${AK3_REPO}" "${AK3_COMMIT}" "${AK3_DIR}"
sed -i 's/^[[:space:]]*mount_apex;$/    : # mount_apex skipped (avoids TWRP losetup hang on frost)/' \
    "${AK3_DIR}/META-INF/com/google/android/update-binary"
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
echo "Build succeeded!"
cat "${ROOT_DIR}/SHA256SUMS.txt"
