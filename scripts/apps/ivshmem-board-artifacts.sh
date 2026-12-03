#!/usr/bin/env bash

set -euo pipefail

SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" >/dev/null 2>&1 && pwd -P)
TGOSIMAGES_ROOT=$(cd "${SCRIPT_DIR}/../.." && pwd -P)
source "${TGOSIMAGES_ROOT}/scripts/lib/build-paths.sh"
build_paths_init "${TGOSIMAGES_ROOT}"
source "${TGOSIMAGES_ROOT}/scripts/lib/utils.sh"

TGOSKITS_REPO_URL="${TGOSKITS_REPO_URL:-https://github.com/rcore-os/tgoskits.git}"
TGOSKITS_REF="${TGOSKITS_REF:-dev}"
OUTPUT_DIR="${OUTPUT_DIR:-${TGOSIMAGES_ROOT}/IMAGES/orangepi/ivshmem-rk3588}"
BUILD_ROOT="${IVSHMEM_BOARD_BUILD_DIR:-${BUILD_DIR}/ivshmem-rk3588}"

LINUX_KDIR="${LINUX_KDIR:-${KDIR:-}}"
BUSYBOX="${BUSYBOX:-}"
LINUX_CROSS_COMPILE="${LINUX_CROSS_COMPILE:-${CROSS_COMPILE:-aarch64-linux-gnu-}}"
MUSL_CC="${MUSL_CC:-}"
MUSL_AR="${MUSL_AR:-}"
MUSL_LOADER="${MUSL_LOADER:-}"
READELF="${READELF:-readelf}"
CLANG="${CLANG:-clang}"
RUST_LLD="${RUST_LLD:-rust-lld}"

STARRY_IMAGE_OVERRIDE=""
STARRY_SOURCE_COMMIT=""
ARCHIVE_PATH=""
STAGE_DIR=""
ARCHIVE_TMP=""
ARCHIVE_SHA_TMP=""
OUTPUT_PARENT=""
OUTPUT_BASENAME=""

PACKAGE_ARTIFACTS=(
    guest/ivshmem/ballpick/linux/Image
    guest/ivshmem/ballpick/linux/initramfs.cpio.gz
    guest/ivshmem/ballpick/starry/orangepi-5-plus
    guest/ivshmem/ballpick/starry/initramfs.cpio.gz
    guest/ivshmem/ballpick/zephyr/zephyr.bin
    guest/ivshmem/ballpick/zephyr/zephyr.dtb
    guest/ivshmem/benchmark/linux/Image
    guest/ivshmem/benchmark/linux/initramfs.cpio.gz
    guest/ivshmem/benchmark/zephyr/zephyr.bin
    guest/ivshmem/benchmark/zephyr/zephyr.dtb
)

TGOSKITS_SRC_DIR=""
TGOSKITS_COMMIT=""
TGOSIMAGES_COMMIT=""
WORK_DIR=""
FUNCTIONAL_DIR=""
BENCHMARK_DIR=""
POSIX_CLIENT_DIR=""
ZEPHYR_BENCHMARK_DIR=""
ZEPHYR_MODULE_DIR=""
BALLPICK_LINUX_INITRAMFS=""
BALLPICK_STARRY_INITRAMFS=""
BENCHMARK_LINUX_INITRAMFS=""
ZEPHYR_BALLPICK_DTB=""
ZEPHYR_BENCHMARK_DTB=""

usage() {
    cat <<'EOF'
Build an Orange Pi 5 Plus RK3588 IVSHMEM guest artifact package.

Usage:
  scripts/apps/ivshmem-board-artifacts.sh \
    --linux-kdir <prepared-Linux-KDIR> \
    --busybox <AArch64-BusyBox> \
    [options]

Required:
  --linux-kdir <dir>              Matching arm64 Linux KDIR
  --busybox <path>                Matching AArch64 BusyBox

Options:
  --tgoskits-repo-url <url|path>  Default: rcore-os/tgoskits
  --tgoskits-ref <ref>            Managed TGOSKits ref (default: dev)
  --linux-cross-compile <prefix>  Default: CROSS_COMPILE or aarch64-linux-gnu-
  --musl-cc <path|name>           Default: aarch64-linux-musl-gcc
  --musl-ar <path|name>           Default: aarch64-linux-musl-ar
  --musl-loader <path>            Needed for dynamic BusyBox
  --starry-image <path>           Reuse exact-source StarryOS
  --starry-source-commit <sha>    Must equal the managed TGOSKits commit
  --output-dir <path>             Default: IMAGES/orangepi/ivshmem-rk3588
  --archive <path>                Default: <output-dir>.tar.gz
  -h, --help

Example:
  ./scripts/apps/ivshmem-board-artifacts.sh \
    --tgoskits-ref <sha-or-branch> \
    --linux-kdir /path/to/linux-kdir \
    --busybox /path/to/aarch64-busybox \
    --linux-cross-compile aarch64-linux-gnu- \
    --musl-cc /path/to/aarch64-linux-musl-gcc \
    --musl-ar /path/to/aarch64-linux-musl-ar

The package contains the ten required guest files, manifest.toml and SHA256SUMS.
EOF
}

need_arg() {
    [[ $# -ge 2 ]] || die "$1 needs a value"
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --tgoskits-repo-url) need_arg "$@"; TGOSKITS_REPO_URL="$2"; shift 2 ;;
        --tgoskits-ref) need_arg "$@"; TGOSKITS_REF="$2"; shift 2 ;;
        --linux-kdir) need_arg "$@"; LINUX_KDIR="$2"; shift 2 ;;
        --busybox) need_arg "$@"; BUSYBOX="$2"; shift 2 ;;
        --linux-cross-compile) need_arg "$@"; LINUX_CROSS_COMPILE="$2"; shift 2 ;;
        --musl-cc) need_arg "$@"; MUSL_CC="$2"; shift 2 ;;
        --musl-ar) need_arg "$@"; MUSL_AR="$2"; shift 2 ;;
        --musl-loader) need_arg "$@"; MUSL_LOADER="$2"; shift 2 ;;
        --starry-image) need_arg "$@"; STARRY_IMAGE_OVERRIDE="$2"; shift 2 ;;
        --starry-source-commit) need_arg "$@"; STARRY_SOURCE_COMMIT="$2"; shift 2 ;;
        --output-dir) need_arg "$@"; OUTPUT_DIR="$2"; shift 2 ;;
        --archive) need_arg "$@"; ARCHIVE_PATH="$2"; shift 2 ;;
        -h|--help) usage; exit 0 ;;
        *) die "Unknown option: $1" ;;
    esac
done

[[ -n "${TGOSKITS_REPO_URL}" ]] || die "TGOSKITS repository must not be empty"
[[ -n "${TGOSKITS_REF}" ]] || die "TGOSKITS ref must not be empty"
[[ -n "${LINUX_KDIR}" ]] || die "--linux-kdir is required"
[[ -n "${BUSYBOX}" ]] || die "--busybox is required"
if [[ -n "${STARRY_IMAGE_OVERRIDE}" && -z "${STARRY_SOURCE_COMMIT}" ]]; then
    die "--starry-image requires --starry-source-commit"
fi
if [[ -z "${STARRY_IMAGE_OVERRIDE}" && -n "${STARRY_SOURCE_COMMIT}" ]]; then
    die "--starry-source-commit requires --starry-image"
fi

resolve_executable() {
    local label="$1" value="$2" resolved
    case "${value}" in
        */*) resolved="${value}" ;;
        *) resolved=$(command -v "${value}" 2>/dev/null || true) ;;
    esac
    [[ -n "${resolved}" && -x "${resolved}" ]] ||
        die "${label} is not executable: ${value}"
    printf '%s\n' "${resolved}"
}

resolve_inputs() {
    [[ "${LINUX_KDIR}" == /* ]] || die "--linux-kdir must be absolute"
    [[ -d "${LINUX_KDIR}" ]] || die "Linux KDIR not found: ${LINUX_KDIR}"
    LINUX_KDIR=$(cd "${LINUX_KDIR}" && pwd -P)

    [[ "${BUSYBOX}" == /* ]] || BUSYBOX=$(cd "$(dirname "${BUSYBOX}")" &&
        pwd -P)/$(basename "${BUSYBOX}")
    [[ -x "${BUSYBOX}" ]] || die "BusyBox not found or not executable: ${BUSYBOX}"

    for path in "${LINUX_KDIR}/Module.symvers" \
        "${LINUX_KDIR}/include/config/kernel.release" \
        "${LINUX_KDIR}/arch/arm64/boot/Image"; do
        [[ -s "${path}" ]] || die "Required Linux KDIR input missing: ${path}"
    done
    LINUX_RELEASE=$(sed -n '1p' "${LINUX_KDIR}/include/config/kernel.release")
    [[ -n "${LINUX_RELEASE}" ]] || die "Linux KDIR has an empty release"

    if [[ -z "${MUSL_AR}" && "${MUSL_CC}" == */* ]]; then
        MUSL_AR="$(dirname "${MUSL_CC}")/aarch64-linux-musl-ar"
    fi
    if [[ -z "${MUSL_CC}" || -z "${MUSL_AR}" ]]; then
        ensure_musl_toolchain aarch64
    fi
    [[ -n "${MUSL_CC}" ]] || MUSL_CC=aarch64-linux-musl-gcc
    [[ -n "${MUSL_AR}" ]] || MUSL_AR=aarch64-linux-musl-ar
    MUSL_CC=$(resolve_executable "musl CC" "${MUSL_CC}")
    MUSL_AR=$(resolve_executable "musl AR" "${MUSL_AR}")
    PATH="$(dirname "${MUSL_CC}"):$(dirname "${MUSL_AR}"):${PATH}"
    export PATH

    READELF=$(resolve_executable "readelf" "${READELF}")
    CLANG=$(resolve_executable "clang" "${CLANG}")
    RUST_LLD=$(resolve_executable "rust-lld" "${RUST_LLD}")
    if [[ -n "${MUSL_LOADER}" ]]; then
        [[ "${MUSL_LOADER}" == /* ]] || die "--musl-loader must be absolute"
        [[ -s "${MUSL_LOADER}" ]] || die "musl loader not found: ${MUSL_LOADER}"
    fi

    "${READELF}" -h "${BUSYBOX}" | grep -q 'Machine:.*AArch64' ||
        die "BusyBox is not an AArch64 ELF"
    BUSYBOX_INTERPRETER=$("${READELF}" -W -l "${BUSYBOX}" 2>/dev/null |
        sed -n 's/.*Requesting program interpreter: \(.*\)]/\1/p' | sed -n '1p')
    if [[ -n "${BUSYBOX_INTERPRETER}" ]]; then
        [[ -n "${MUSL_LOADER}" ]] ||
            die "Dynamic BusyBox requires --musl-loader"
        [[ "${BUSYBOX_INTERPRETER}" == /lib/ld-musl-aarch64.so.1 ]] ||
            die "Unsupported BusyBox interpreter: ${BUSYBOX_INTERPRETER}"
    fi
}

resolve_tgoskits() {
    [[ "${BUILD_ROOT}" != / ]] || die "Refusing to use / as build root"
    mkdir -p "${BUILD_ROOT}"
    BUILD_ROOT=$(cd "${BUILD_ROOT}" && pwd -P)
    TGOSKITS_SRC_DIR="${BUILD_ROOT}/tgoskits"
    WORK_DIR="${BUILD_ROOT}/work"

    if [[ -d "${TGOSKITS_REPO_URL}" ]]; then
        TGOSKITS_REPO_URL=$(realpath -- "${TGOSKITS_REPO_URL}")
    fi
    clone_repository "${TGOSKITS_REPO_URL}" "${TGOSKITS_SRC_DIR}"
    if git -C "${TGOSKITS_SRC_DIR}" remote get-url origin >/dev/null 2>&1; then
        git -C "${TGOSKITS_SRC_DIR}" remote set-url origin "${TGOSKITS_REPO_URL}"
    else
        git -C "${TGOSKITS_SRC_DIR}" remote add origin "${TGOSKITS_REPO_URL}"
    fi
    prepare_patched_source "${TGOSKITS_SRC_DIR}" "${TGOSKITS_REF}" /nonexistent-tgos-patches
    TGOSKITS_SRC_DIR=$(cd "$(git -C "${TGOSKITS_SRC_DIR}" rev-parse --show-toplevel)" &&
        pwd -P)
    TGOSKITS_COMMIT=$(git -C "${TGOSKITS_SRC_DIR}" rev-parse HEAD)
    if [[ ${TGOSKITS_REF} =~ ^[[:xdigit:]]{40}$ && ${TGOSKITS_COMMIT} != "${TGOSKITS_REF,,}" ]]; then
        die "Managed TGOSKits HEAD ${TGOSKITS_COMMIT} does not match ${TGOSKITS_REF}"
    fi
    FUNCTIONAL_DIR="${TGOSKITS_SRC_DIR}/apps/axvisor/normal/board-ballpick-robot/ivshmem/functional"
    BENCHMARK_DIR="${TGOSKITS_SRC_DIR}/benchmarks/axvisor/board-orangepi-5-plus/ivshmem-benchmark"
    POSIX_CLIENT_DIR="${FUNCTIONAL_DIR}/client"
    ZEPHYR_BENCHMARK_DIR="${TGOSKITS_SRC_DIR}/apps/zephyr/ivshmem/samples/benchmark"
    ZEPHYR_MODULE_DIR="${TGOSKITS_SRC_DIR}/apps/zephyr/ivshmem"
    [[ -z "$(git -C "${TGOSKITS_SRC_DIR}" status --short --untracked-files=normal -- \
        . ':(exclude).patch_stamps')" ]] ||
        die "Managed TGOSKits checkout is dirty"
}

validate_tgoskits() {
    local required
    for required in \
        "${TGOSKITS_SRC_DIR}/apps/common/ivshmem/include/ivshmem.h" \
        "${TGOSKITS_SRC_DIR}/apps/linux/ivshmem/message-peer/Cargo.toml" \
        "${TGOSKITS_SRC_DIR}/apps/linux/ivshmem/bar2-wb/ivshmem.c" \
        "${TGOSKITS_SRC_DIR}/apps/starry/ivshmem/Makefile" \
        "${TGOSKITS_SRC_DIR}/apps/starry/ivshmem/board-orangepi-5-plus.toml" \
        "${ZEPHYR_MODULE_DIR}/zephyr/module.yml" \
        "${FUNCTIONAL_DIR}/guest-init.c" \
        "${FUNCTIONAL_DIR}/guest-job.sh" \
        "${FUNCTIONAL_DIR}/linux-init.sh" \
        "${POSIX_CLIENT_DIR}/roundtrip.c" \
        "${POSIX_CLIENT_DIR}/zephyr/CMakeLists.txt" \
        "${BENCHMARK_DIR}/guest-linux.toml" \
        "${BENCHMARK_DIR}/linux-init.sh" \
        "${TGOSKITS_SRC_DIR}/apps/linux/ivshmem/benchmark/main.c" \
        "${ZEPHYR_BENCHMARK_DIR}/CMakeLists.txt"; do
        [[ -s "${required}" ]] || die "Required TGOSkits input missing: ${required}"
    done
}

prepare_work() {
    case "${WORK_DIR}" in "${BUILD_ROOT}"/*) ;; *) die "Bad work directory" ;; esac
    rm -rf "${WORK_DIR}"
    mkdir -p "${WORK_DIR}/bin" "${WORK_DIR}/cargo-target" "${WORK_DIR}/module"
}

musl_compile() {
    "${MUSL_CC}" -std=c11 -O2 -Wall -Wextra -Wpedantic -fno-common "$@"
}

build_posix_clients() {
    local client="${POSIX_CLIENT_DIR}"
    local target="${WORK_DIR}/cargo-target"
    (
        cd "${TGOSKITS_SRC_DIR}"
        CARGO_NET_OFFLINE=true \
        CARGO_TARGET_AARCH64_UNKNOWN_LINUX_MUSL_LINKER="${MUSL_CC}" \
        CC_aarch64_unknown_linux_musl="${MUSL_CC}" \
        AR_aarch64_unknown_linux_musl="${MUSL_AR}" \
        RUSTFLAGS="-C target-feature=+crt-static" \
            cargo build --release --package linux-ivshmem-subscriber --lib \
                --target aarch64-unknown-linux-musl --target-dir "${target}"
    )
    local linux_lib="${target}/aarch64-unknown-linux-musl/release/liblinux_ivshmem.a"
    [[ -s "${linux_lib}" ]] || die "Linux C ABI library was not built"

    musl_compile -D_POSIX_C_SOURCE=200809L -DBALLPICK_LOCAL_PEER_ID=0 \
        -I"${TGOSKITS_SRC_DIR}/apps/common/ivshmem/include" \
        -I"${TGOSKITS_SRC_DIR}/apps/linux/ivshmem/lib" \
        "${client}/roundtrip.c" "${client}/posix.c" "${linux_lib}" \
        -static -no-pie -Wl,--gc-sections \
        -o "${WORK_DIR}/bin/ivshmem-roundtrip-linux"
    musl_compile -D_POSIX_C_SOURCE=200809L -DIVSHMEM_BENCH_PREPARED=1 \
        -DIVSHMEM_BENCH_ITERATIONS=100 \
        -I"${TGOSKITS_SRC_DIR}/apps/common/ivshmem/include" \
        "${TGOSKITS_SRC_DIR}/apps/linux/ivshmem/benchmark/main.c" "${linux_lib}" \
        -static -no-pie -Wl,--gc-sections -o "${WORK_DIR}/bin/ivshmem-linux-bench"
    musl_compile -D_POSIX_C_SOURCE=200809L -DBALLPICK_LOCAL_PEER_ID=1 \
        -I"${TGOSKITS_SRC_DIR}/apps/common/ivshmem/include" \
        -I"${TGOSKITS_SRC_DIR}/apps/zephyr/ivshmem/samples/common" \
        -I"${TGOSKITS_SRC_DIR}/apps/starry/ivshmem/src" \
        "${client}/roundtrip.c" "${client}/posix.c" \
        "${TGOSKITS_SRC_DIR}/apps/starry/ivshmem/src/starry_ivshmem.c" \
        -static -no-pie -Wl,--gc-sections \
        -o "${WORK_DIR}/bin/ivshmem-roundtrip-starry"
}

compile_init() {
    local source="$1" output="$2"
    "${CLANG}" --target=aarch64-unknown-linux-musl -std=gnu11 -O2 \
        -Wall -Wextra -Werror -ffreestanding -fno-builtin \
        -fno-stack-protector -fno-pic -fno-pie \
        -fno-asynchronous-unwind-tables -fno-unwind-tables -nostdlib \
        -c "${source}" -o "${output}.o"
    "${RUST_LLD}" -flavor gnu -static -e _start "${output}.o" -o "${output}"
}

build_inits() {
    compile_init "${FUNCTIONAL_DIR}/guest-init.c" "${WORK_DIR}/bin/ballpick-starry-init"
}

build_zephyr() {
    IVSHMEM_BENCH_ITERATIONS=100 IVSHMEM_BENCH_PREPARED=1 \
        "${TGOSIMAGES_ROOT}/scripts/os/zephyr.sh" orangepi-5-plus \
            --app "${POSIX_CLIENT_DIR}/zephyr" --extra-module "${ZEPHYR_MODULE_DIR}" \
            --images-dir "${WORK_DIR}/zephyr/ballpick" --image-name zephyr \
            --build-subdir objects/zephyr/ivshmem-rk3588-ballpick
    IVSHMEM_BENCH_ITERATIONS=100 IVSHMEM_BENCH_PREPARED=1 \
        "${TGOSIMAGES_ROOT}/scripts/os/zephyr.sh" orangepi-5-plus \
            --app "${ZEPHYR_BENCHMARK_DIR}" --extra-module "${ZEPHYR_MODULE_DIR}" \
            --images-dir "${WORK_DIR}/zephyr/benchmark" --image-name zephyr \
            --build-subdir objects/zephyr/ivshmem-rk3588-benchmark
}

build_starry() {
    if [[ -n "${STARRY_IMAGE_OVERRIDE}" ]]; then
        [[ "${STARRY_SOURCE_COMMIT}" == "${TGOSKITS_COMMIT}" ]] ||
            die "--starry-source-commit does not match ${TGOSKITS_COMMIT}"
        [[ -s "${STARRY_IMAGE_OVERRIDE}" ]] ||
            die "Starry image not found: ${STARRY_IMAGE_OVERRIDE}"
        STARRY_IMAGE="${STARRY_IMAGE_OVERRIDE}"
        return 0
    fi
    "${TGOSIMAGES_ROOT}/scripts/os/starry.sh" orangepi-5-plus \
        --repo-url "${TGOSKITS_REPO_URL}" --ref "${TGOSKITS_REF}" \
        --src-dir "${TGOSKITS_SRC_DIR}" --source-mode local \
        --target-dir "${BUILD_ROOT}/starry-target" \
        --config apps/starry/ivshmem/board-orangepi-5-plus.toml \
        --log Error --images-dir "${WORK_DIR}/starry-kernel" \
        --release-images-dir "${WORK_DIR}/starry-release" \
        --image-name orangepi-5-plus
    STARRY_IMAGE="${WORK_DIR}/starry-kernel/orangepi-5-plus"
}

build_module() {
    "${TGOSIMAGES_ROOT}/scripts/apps/ivshmem-linux-module.sh" \
        --tgoskits-src-dir "${TGOSKITS_SRC_DIR}" --mode writeback \
        --kernel-build-dir "${LINUX_KDIR}" \
        --output-dir "${WORK_DIR}/module" \
        --arch arm64 --cross-compile "${LINUX_CROSS_COMPILE}"
}

make_root() {
    local root="$1" host="$2"
    mkdir -p \
        "${root}/bin" "${root}/dev" "${root}/etc/modules-load.d" \
        "${root}/lib/modules" "${root}/proc" "${root}/root" \
        "${root}/run" "${root}/sbin" "${root}/sys" "${root}/tmp" \
        "${root}/usr/bin" "${root}/usr/sbin" "${root}/var"
    printf '%s\n' \
        'export HOME=/root' 'export LOGNAME=root' 'export USER=root' \
        "export HOSTNAME=${host}" \
        'export PATH=/bin:/sbin:/usr/bin:/usr/sbin' 'export TERM=dumb' \
        'export ENV=/etc/profile' "export PS1='root@${host}:~# '" \
        >"${root}/etc/profile"
}

install_busybox() {
    local root="$1" applet
    install -m 0755 "${BUSYBOX}" "${root}/bin/busybox"
    for applet in ash sh awk cat grep mkdir mktemp modprobe insmod mount \
        umount mv rm ln sleep usleep uname dmesg env test; do
        ln -sf busybox "${root}/bin/${applet}"
    done
    if [[ -n "${BUSYBOX_INTERPRETER}" ]]; then
        install -m 0755 "${MUSL_LOADER}" "${root}/lib/ld-musl-aarch64.so.1"
    fi
}

pack_initramfs() {
    local root="$1" output="$2"
    (
        cd "${TGOSKITS_SRC_DIR}"
        CARGO_NET_OFFLINE=true CARGO_TARGET_DIR="${WORK_DIR}/cargo-target" \
            cargo xtask image pack-initramfs "${root}" "${output}" --gzip
    )
    [[ -s "${output}" ]] || die "Initramfs was not created: ${output}"
}

build_initramfs() {
    local linux_root="${WORK_DIR}/roots/ballpick-linux"
    local starry_root="${WORK_DIR}/roots/ballpick-starry"
    local bench_root="${WORK_DIR}/roots/benchmark-linux"

    make_root "${linux_root}" linux-ivshmem
    install_busybox "${linux_root}"
    install -m 0755 "${WORK_DIR}/bin/ivshmem-roundtrip-linux" \
        "${linux_root}/usr/bin/ivshmem-roundtrip"
    install -m 0755 "${FUNCTIONAL_DIR}/guest-job.sh" \
        "${linux_root}/usr/bin/ballpick-ivshmem-job"
    install -m 0644 "${WORK_DIR}/module/ivshmem.ko" \
        "${linux_root}/lib/modules/ivshmem.ko"
    install -m 0755 "${FUNCTIONAL_DIR}/linux-init.sh" "${linux_root}/init"
    printf '%s\n' "${LINUX_RELEASE}" >"${linux_root}/etc/ivshmem-release"
    printf '%s\n' ivshmem >"${linux_root}/etc/modules-load.d/ivshmem.conf"
    BALLPICK_LINUX_INITRAMFS="${WORK_DIR}/ballpick-linux.cpio.gz"
    pack_initramfs "${linux_root}" "${BALLPICK_LINUX_INITRAMFS}"

    make_root "${starry_root}" starry-ivshmem
    install_busybox "${starry_root}"
    install -m 0755 "${WORK_DIR}/bin/ballpick-starry-init" "${starry_root}/init"
    install -m 0755 "${WORK_DIR}/bin/ivshmem-roundtrip-starry" \
        "${starry_root}/usr/bin/ivshmem-roundtrip"
    install -m 0755 "${FUNCTIONAL_DIR}/guest-job.sh" \
        "${starry_root}/usr/bin/ballpick-ivshmem-job"
    BALLPICK_STARRY_INITRAMFS="${WORK_DIR}/ballpick-starry.cpio.gz"
    pack_initramfs "${starry_root}" "${BALLPICK_STARRY_INITRAMFS}"

    make_root "${bench_root}" linux-ivshmem-benchmark
    install_busybox "${bench_root}"
    install -m 0755 "${BENCHMARK_DIR}/linux-init.sh" "${bench_root}/init"
    install -m 0755 "${WORK_DIR}/bin/ivshmem-linux-bench" \
        "${bench_root}/usr/bin/ivshmem-linux-bench"
    install -m 0644 "${WORK_DIR}/module/ivshmem.ko" \
        "${bench_root}/lib/modules/ivshmem.ko"
    printf '%s\n' "${LINUX_RELEASE}" >"${bench_root}/etc/ivshmem-linux-release"
    BENCHMARK_LINUX_INITRAMFS="${WORK_DIR}/benchmark-linux.cpio.gz"
    pack_initramfs "${bench_root}" "${BENCHMARK_LINUX_INITRAMFS}"
}

validate_zephyr() {
    local case_name="$1" dir="$2" first_word magic vaddr paddr
    first_word=$(od -An -N4 -tx4 "${dir}/zephyr" | tr -d '[:space:]')
    [[ "${first_word}" =~ ^[0-9a-fA-F]{8}$ ]] ||
        die "Cannot read ${case_name} Zephyr first instruction"
    (( (16#${first_word} & 0xfc000000) == 0x14000000 )) ||
        die "${case_name} Zephyr BIN does not start with ARM64 B"
    magic=$(dd if="${dir}/zephyr" bs=1 skip=56 count=4 status=none)
    [[ "${magic}" == ARMd ]] ||
        die "${case_name} Zephyr BIN lacks ARMd magic at 0x38"
    vaddr=$("${READELF}" -lW "${dir}/zephyr.elf" |
        awk '$1 == "LOAD" {print $3; exit}')
    paddr=$("${READELF}" -lW "${dir}/zephyr.elf" |
        awk '$1 == "LOAD" {print $4; exit}')
    (( vaddr == 0x40000000 && paddr == 0x40000000 )) ||
        die "${case_name} Zephyr first LOAD is not 0x40000000: ${vaddr}/${paddr}"
}

remove_node() {
    if fdtget -p "$1" "$2" >/dev/null 2>&1; then fdtput -r "$1" "$2"; fi
}

clean_dtb() {
    local case_name="$1" source="$2" output="$3" pci=0 node property
    cp "${source}" "${output}"
    if [[ "${case_name}" == ballpick ]]; then
        fdtget -p "${output}" /serial@9000000 >/dev/null 2>&1 ||
            die "BallPick DTB lacks compile-time virtual PL011"
    fi
    remove_node "${output}" /serial@9000000
    for node in /pci@b000000 /soc/pci@b000000 /pcie@b000000 /soc/pcie@b000000; do
        if fdtget -p "${output}" "${node}" >/dev/null 2>&1; then
            fdtput -r "${output}" "${node}"
            pci=1
        fi
    done
    [[ "${pci}" -eq 1 ]] || die "${case_name} DTB lacks compile-time PCI host"
    fdtget -p "${output}" /serial@9000000 >/dev/null 2>&1 &&
        die "${case_name} DTB retains virtual PL011"
    for node in /pci@b000000 /soc/pci@b000000 /pcie@b000000 /soc/pcie@b000000; do
        fdtget -p "${output}" "${node}" >/dev/null 2>&1 &&
            die "${case_name} DTB retains ${node}"
    done
    if fdtget -p "${output}" /chosen >/dev/null 2>&1; then
        for property in $(fdtget -p "${output}" /chosen); do
            case "${property}" in zephyr,*) fdtput -d "${output}" /chosen "${property}" ;; esac
        done
    fi
    fdtget -p "${output}" /chosen 2>/dev/null | grep -Eq '^zephyr,' &&
        die "${case_name} DTB retains zephyr,* chosen properties"
    for node in /interrupt-controller@fe600000 /memory@40000000; do
        fdtget -p "${output}" "${node}" >/dev/null 2>&1 ||
            die "${case_name} DTB lacks ${node}"
    done
}

validate_benchmark_linux_boot() {
    python3 - "${LINUX_KDIR}/arch/arm64/boot/Image" "${BENCHMARK_LINUX_INITRAMFS}" \
        "${BENCHMARK_DIR}/guest-linux.toml" <<'PY'
import pathlib
import struct
import sys
import tomllib

image, initramfs, vm = map(pathlib.Path, sys.argv[1:])
with image.open("rb") as stream:
    header = stream.read(64)
if len(header) != 64 or header[56:60] != b"ARMd":
    sys.exit(f"Expected an ARM64 Linux Image: {image}")
text_offset, image_size = struct.unpack_from("<QQ", header, 8)
config = tomllib.loads(vm.read_text())["kernel"]
load = config["kernel_load_addr"]
dtb = config["dtb_load_addr"]
initrd = config["ramdisk_load_addr"]
if (
    text_offset != 0
    or image_size == 0
    or load != config["entry_point"]
    or load % (2 * 1024**2) != 0
    or dtb % 8 != 0
    or not dtb < load < initrd
    or load + max(image_size, image.stat().st_size) > initrd
    or not any(
        start <= dtb and initrd + initramfs.stat().st_size <= start + size
        for start, size, *_ in config["memory_regions"]
    )
):
    sys.exit(f"Linux Image, DTB and initramfs do not fit the benchmark VM layout: {vm}")
print(f"Benchmark Linux boot layout verified: Image {load:#x}, DTB {dtb:#x}, initramfs {initrd:#x}")
PY
}

validate_outputs() {
    validate_benchmark_linux_boot
    validate_zephyr ballpick "${WORK_DIR}/zephyr/ballpick" >/dev/null
    validate_zephyr benchmark "${WORK_DIR}/zephyr/benchmark" >/dev/null
    ZEPHYR_BALLPICK_DTB="${WORK_DIR}/zephyr/ballpick/zephyr-runtime.dtb"
    ZEPHYR_BENCHMARK_DTB="${WORK_DIR}/zephyr/benchmark/zephyr-runtime.dtb"
    clean_dtb ballpick "${WORK_DIR}/zephyr/ballpick/zephyr.dtb" "${ZEPHYR_BALLPICK_DTB}"
    clean_dtb benchmark "${WORK_DIR}/zephyr/benchmark/zephyr.dtb" "${ZEPHYR_BENCHMARK_DTB}"
    fdtget -p "${ZEPHYR_BALLPICK_DTB}" /serial@feb90000 >/dev/null 2>&1 ||
        die "BallPick DTB lacks UART6"
    fdtget "${ZEPHYR_BALLPICK_DTB}" /aliases robot-uart >/dev/null 2>&1 ||
        die "BallPick DTB lacks the robot UART alias"
    fdtget -p "${ZEPHYR_BENCHMARK_DTB}" /serial@feb50000 >/dev/null 2>&1 ||
        die "Benchmark DTB lacks the board console UART"
    [[ -z "$(git -C "${TGOSKITS_SRC_DIR}" status --short --untracked-files=normal -- \
        . ':(exclude).patch_stamps')" ]] ||
        die "TGOSKits checkout changed during the build"
}

reject_unsafe_destination() {
    local kind="$1" path="$2" protected safe_images safe_build

    [[ "${path}" != / ]] || die "${kind} must not resolve to /"
    for protected in \
        "${TGOSIMAGES_ROOT}" "${BUILD_ROOT}" "${TGOSKITS_SRC_DIR}" \
        "${WORK_DIR}" "${BUILD_ROOT}/cargo-target" "${BUILD_ROOT}/starry-target"; do
        [[ "${path}" != "${protected}" && "${protected}" != "${path}"/* ]] ||
            die "${kind} must not equal or contain ${protected}"
    done

    safe_images="${TGOSIMAGES_ROOT}/IMAGES"
    safe_build="${BUILD_DIR}"
    if [[ "${path}" == "${TGOSIMAGES_ROOT}"/* ]] &&
        [[ "${path}" != "${safe_images}" && "${path}" != "${safe_images}"/* ]] &&
        [[ "${path}" != "${safe_build}" && "${path}" != "${safe_build}"/* ]]; then
        die "${kind} inside the workspace must be under IMAGES or build"
    fi
    for protected in \
        "${TGOSKITS_SRC_DIR}" "${WORK_DIR}" \
        "${BUILD_ROOT}/cargo-target" "${BUILD_ROOT}/starry-target"; do
        [[ "${path}" != "${protected}" && "${path}" != "${protected}"/* ]] ||
            die "${kind} must not be inside ${protected}"
    done
}

output_is_empty_directory() {
    [[ -d "$1" && ! -L "$1" ]] &&
        [[ -z "$(find "$1" -mindepth 1 -print -quit)" ]]
}

package_file_is_expected() {
    local relative="$1" artifact
    [[ "${relative}" == manifest.toml || "${relative}" == SHA256SUMS ]] && return 0
    for artifact in "${PACKAGE_ARTIFACTS[@]}"; do
        [[ "${relative}" == "${artifact}" ]] && return 0
    done
    return 1
}

package_dir_is_expected() {
    local relative="$1" artifact
    for artifact in "${PACKAGE_ARTIFACTS[@]}"; do
        [[ "${artifact}" == "${relative}"/* ]] && return 0
    done
    return 1
}

output_is_previous_package() {
    local root="$1" relative
    local manifest="${root}/manifest.toml"

    [[ -d "${root}" && ! -L "${root}" ]] || return 1
    for relative in "${PACKAGE_ARTIFACTS[@]}" manifest.toml SHA256SUMS; do
        [[ -f "${root}/${relative}" && ! -L "${root}/${relative}" ]] || return 1
    done
    [[ -z "$(find "${root}" -mindepth 1 ! -type f ! -type d -print -quit)" ]] ||
        return 1
    while IFS= read -r relative; do
        package_file_is_expected "${relative}" || return 1
    done < <(find "${root}" -type f -printf '%P\n')
    while IFS= read -r relative; do
        package_dir_is_expected "${relative}" || return 1
    done < <(find "${root}" -mindepth 1 -type d -printf '%P\n')

    grep -qx 'schema_version = 1' "${manifest}" &&
        grep -qx 'platform = "orangepi-5-plus"' "${manifest}" &&
        grep -qx 'arch = "aarch64"' "${manifest}" &&
        grep -Eq '^linux_release = "[^"]+"$' "${manifest}" &&
        grep -qx 'benchmark_iterations = 100' "${manifest}" &&
        grep -Eq '^tgosimages_commit = "[0-9a-f]{40}"$' "${manifest}" &&
        grep -Eq '^tgoskits_ref = ".*"$' "${manifest}" &&
        grep -Eq '^tgoskits_commit = "[0-9a-f]{40}"$' "${manifest}" &&
        grep -qx 'zephyr_image_base = "0x40000000"' "${manifest}" &&
        grep -qx 'checksums = "SHA256SUMS"' "${manifest}" ||
        return 1
    (cd "${root}" && sha256sum -c SHA256SUMS >/dev/null 2>&1)
}

archive_is_previous_package() {
    local archive="$1"
    local checksum="${archive}.sha256"
    local parent basename
    [[ -f "${archive}" && ! -L "${archive}" ]] || return 1
    [[ -f "${checksum}" && ! -L "${checksum}" ]] || return 1
    parent=$(dirname "${archive}")
    basename=$(basename "${checksum}")
    (cd "${parent}" && sha256sum -c "${basename}" >/dev/null 2>&1)
}

validate_output_destination() {
    [[ ! -L "${OUTPUT_DIR}" ]] || die "Output path must not be a symlink: ${OUTPUT_DIR}"
    if [[ -e "${OUTPUT_DIR}" ]]; then
        [[ -d "${OUTPUT_DIR}" ]] ||
            die "Existing output path is not a directory: ${OUTPUT_DIR}"
        output_is_empty_directory "${OUTPUT_DIR}" ||
            output_is_previous_package "${OUTPUT_DIR}" ||
            die "Existing output is not empty or a verified prior package; choose a new path"
    fi
}

validate_archive_destination() {
    local checksum="${ARCHIVE_PATH}.sha256"

    reject_unsafe_destination "Archive" "${ARCHIVE_PATH}"
    [[ "${ARCHIVE_PATH}" != "${OUTPUT_DIR}" && "${ARCHIVE_PATH}" != "${OUTPUT_DIR}"/* ]] ||
        die "Archive path must be outside the output directory"
    [[ "${OUTPUT_DIR}" != "${ARCHIVE_PATH}"/* ]] ||
        die "Archive path must not contain the output directory"
    [[ "${checksum}" != "${OUTPUT_DIR}" && "${checksum}" != "${OUTPUT_DIR}"/* ]] ||
        die "Archive checksum path collides with the output directory"
    [[ "${OUTPUT_DIR}" != "${checksum}"/* ]] ||
        die "Output directory must not be inside the archive checksum path"
    [[ ! -L "${ARCHIVE_PATH}" && ! -L "${checksum}" ]] ||
        die "Archive and checksum paths must not be symlinks"
    if [[ -e "${ARCHIVE_PATH}" ]]; then
        archive_is_previous_package "${ARCHIVE_PATH}" ||
            die "Existing archive is not a verified prior package; choose a new path"
    elif [[ -e "${checksum}" ]]; then
        die "Orphan archive checksum exists; choose a new archive path"
    fi
}

set_packaging_paths() {
    local raw_output="${OUTPUT_DIR}" raw_archive

    [[ ! -L "${raw_output}" ]] ||
        die "Output path must not be a symlink: ${raw_output}"
    OUTPUT_DIR=$(realpath -m "${raw_output}")
    reject_unsafe_destination "Output directory" "${OUTPUT_DIR}"
    OUTPUT_PARENT=$(dirname "${OUTPUT_DIR}")
    OUTPUT_BASENAME=$(basename "${OUTPUT_DIR}")

    [[ -n "${ARCHIVE_PATH}" ]] || ARCHIVE_PATH="${OUTPUT_DIR}.tar.gz"
    raw_archive="${ARCHIVE_PATH}"
    [[ ! -L "${raw_archive}" ]] ||
        die "Archive path must not be a symlink: ${raw_archive}"
    ARCHIVE_PATH=$(realpath -m "${raw_archive}")
    validate_output_destination
    validate_archive_destination
    mkdir -p "${OUTPUT_PARENT}" "$(dirname "${ARCHIVE_PATH}")"
}

stage_package() {
    local manifest
    STAGE_DIR=$(mktemp -d "${OUTPUT_PARENT}/.${OUTPUT_BASENAME}.XXXXXX")
    copy_artifact() { install -D -m 0644 "$1" "${STAGE_DIR}/$2"; }
    copy_artifact "${LINUX_KDIR}/arch/arm64/boot/Image" guest/ivshmem/ballpick/linux/Image
    copy_artifact "${BALLPICK_LINUX_INITRAMFS}" guest/ivshmem/ballpick/linux/initramfs.cpio.gz
    copy_artifact "${STARRY_IMAGE}" guest/ivshmem/ballpick/starry/orangepi-5-plus
    copy_artifact "${BALLPICK_STARRY_INITRAMFS}" guest/ivshmem/ballpick/starry/initramfs.cpio.gz
    copy_artifact "${WORK_DIR}/zephyr/ballpick/zephyr" guest/ivshmem/ballpick/zephyr/zephyr.bin
    copy_artifact "${ZEPHYR_BALLPICK_DTB}" guest/ivshmem/ballpick/zephyr/zephyr.dtb
    copy_artifact "${LINUX_KDIR}/arch/arm64/boot/Image" guest/ivshmem/benchmark/linux/Image
    copy_artifact "${BENCHMARK_LINUX_INITRAMFS}" guest/ivshmem/benchmark/linux/initramfs.cpio.gz
    copy_artifact "${WORK_DIR}/zephyr/benchmark/zephyr" guest/ivshmem/benchmark/zephyr/zephyr.bin
    copy_artifact "${ZEPHYR_BENCHMARK_DTB}" guest/ivshmem/benchmark/zephyr/zephyr.dtb

    manifest="${STAGE_DIR}/manifest.toml"
    cat >"${manifest}" <<EOF
schema_version = 1
platform = "orangepi-5-plus"
arch = "aarch64"
linux_release = "${LINUX_RELEASE}"
benchmark_iterations = 100
tgosimages_commit = "${TGOSIMAGES_COMMIT}"
tgoskits_ref = "${TGOSKITS_REF}"
tgoskits_commit = "${TGOSKITS_COMMIT}"
zephyr_image_base = "0x40000000"
checksums = "SHA256SUMS"
EOF
    for path in "${PACKAGE_ARTIFACTS[@]}"; do
        cat >>"${manifest}" <<EOF

[[artifacts]]
path = "${path}"
sha256 = "$(sha256sum "${STAGE_DIR}/${path}" | awk '{print $1}')"
EOF
    done
    (
        cd "${STAGE_DIR}"
        sha256sum "${PACKAGE_ARTIFACTS[@]}" manifest.toml >SHA256SUMS
    )
}

publish_package() {
    local archive_parent archive_basename backup=""

    validate_output_destination
    validate_archive_destination
    archive_parent=$(dirname "${ARCHIVE_PATH}")
    archive_basename=$(basename "${ARCHIVE_PATH}")
    ARCHIVE_TMP=$(mktemp "${archive_parent}/.${archive_basename}.tmp.XXXXXX")
    ARCHIVE_SHA_TMP=$(mktemp "${ARCHIVE_PATH}.sha256.tmp.XXXXXX")
    if [[ -e "${OUTPUT_DIR}" ]]; then
        if output_is_empty_directory "${OUTPUT_DIR}"; then
            rmdir "${OUTPUT_DIR}"
        else
            backup=$(mktemp -d "${OUTPUT_PARENT}/.${OUTPUT_BASENAME}.previous.XXXXXX")
            rmdir "${backup}"
            mv "${OUTPUT_DIR}" "${backup}"
            if ! output_is_previous_package "${backup}"; then
                mv "${backup}" "${OUTPUT_DIR}"
                die "Existing output changed during publication; choose a new path"
            fi
        fi
    fi
    [[ ! -e "${OUTPUT_DIR}" && ! -L "${OUTPUT_DIR}" ]] ||
        die "Output path changed during publication; choose a new path"
    if ! mv "${STAGE_DIR}" "${OUTPUT_DIR}"; then
        [[ -z "${backup}" ]] || mv "${backup}" "${OUTPUT_DIR}"
        die "Cannot publish artifact tree to ${OUTPUT_DIR}"
    fi
    STAGE_DIR=""
    [[ -z "${backup}" ]] || rm -rf "${backup}"

    tar --sort=name --mtime='UTC 1970-01-01' --owner=0 --group=0 \
        --numeric-owner -czf "${ARCHIVE_TMP}" \
        -C "${OUTPUT_PARENT}" "${OUTPUT_BASENAME}"
    validate_archive_destination
    mv "${ARCHIVE_TMP}" "${ARCHIVE_PATH}"
    ARCHIVE_TMP=""
    (
        cd "${archive_parent}"
        sha256sum "${archive_basename}" >"${ARCHIVE_SHA_TMP}"
    )
    mv "${ARCHIVE_SHA_TMP}" "${ARCHIVE_PATH}.sha256"
    ARCHIVE_SHA_TMP=""
}

cleanup() {
    local status=$?
    trap - EXIT HUP INT TERM
    [[ -z "${STAGE_DIR}" ]] || rm -rf "${STAGE_DIR}"
    [[ -z "${ARCHIVE_TMP}" ]] || rm -f "${ARCHIVE_TMP}"
    [[ -z "${ARCHIVE_SHA_TMP}" ]] || rm -f "${ARCHIVE_SHA_TMP}"
    exit "${status}"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM

for command in awk basename cargo clang cp dd dirname fdtget fdtput find git grep \
    install ln make mkdir mktemp mv od python3 readelf realpath rm rust-lld sed sha256sum \
    tar tr; do
    command -v "${command}" >/dev/null 2>&1 || die "Required command not found: ${command}"
done

resolve_inputs
resolve_tgoskits
validate_tgoskits
set_packaging_paths
TGOSIMAGES_COMMIT=$(git -C "${TGOSIMAGES_ROOT}" rev-parse HEAD)
prepare_work

build_posix_clients
build_inits
build_zephyr
build_starry
build_module
build_initramfs
validate_outputs
stage_package
publish_package

success "Guest artifact tree: ${OUTPUT_DIR}"
success "Manual extraction package: ${ARCHIVE_PATH}"
