#!/usr/bin/env bash

set -euo pipefail

SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" >/dev/null 2>&1 && pwd -P)
TGOSIMAGES_ROOT=$(cd "${SCRIPT_DIR}/../.." && pwd -P)
source "${TGOSIMAGES_ROOT}/scripts/lib/build-paths.sh"
build_paths_init "${TGOSIMAGES_ROOT}"
source "${TGOSIMAGES_ROOT}/scripts/lib/utils.sh"

TGOSKITS_REPO_URL="${TGOSKITS_REPO_URL:-https://github.com/rcore-os/tgoskits.git}"
TGOSKITS_REF_WAS_SET=0
[[ -z "${TGOSKITS_REF+x}" ]] || TGOSKITS_REF_WAS_SET=1
TGOSKITS_REF="${TGOSKITS_REF:-dev}"
TGOSKITS_SRC_DIR_WAS_SET=0
[[ -z "${TGOSKITS_SRC_DIR+x}" ]] || TGOSKITS_SRC_DIR_WAS_SET=1
TGOSKITS_SRC_DIR="${TGOSKITS_SRC_DIR:-}"
PACKAGE_MODE=all
OUTPUT_DIR="${OUTPUT_DIR:-}"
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

BALLPICK_PACKAGE_ARTIFACTS=(
    ballpick/linux/Image
    ballpick/linux/initramfs.cpio.gz
    ballpick/starry/orangepi-5-plus
    ballpick/starry/initramfs.cpio.gz
    ballpick/zephyr/zephyr.bin
    ballpick/zephyr/zephyr.dtb
)
BENCHMARK_PACKAGE_ARTIFACTS=(
    benchmark/linux/Image
    benchmark/linux/ivshmem-linux-bench
    benchmark/linux/ivshmem.ko
    benchmark/zephyr/zephyr.bin
    benchmark/zephyr/zephyr.dtb
)
LATENCY_PACKAGE_ARTIFACTS=(
    latency/linux/ivshmem-linux-latency
    latency/zephyr/zephyr.bin
    latency/zephyr/zephyr.dtb
)
PACKAGE_ARTIFACTS=()

BENCHMARK_TGOSKITS_INPUTS=(
    Cargo.lock
    rust-toolchain.toml
    apps/common/ivshmem/include/ivshmem.h
    apps/common/ivshmem/include/tgos_ivshmem_app.h
    apps/linux/ivshmem/message-peer/Cargo.toml
    apps/linux/ivshmem/message-peer/build.rs
    apps/linux/ivshmem/message-peer/src/ffi.rs
    apps/linux/ivshmem/message-peer/src/ivshmem.rs
    apps/linux/ivshmem/message-peer/src/lib.rs
    apps/linux/ivshmem/message-peer/src/record.rs
    apps/linux/ivshmem/benchmark/main.c
    apps/linux/ivshmem/bar2-wb/Kbuild
    apps/linux/ivshmem/bar2-wb/ivshmem.c
    apps/zephyr/ivshmem/CMakeLists.txt
    apps/zephyr/ivshmem/rust/Cargo.toml
    apps/zephyr/ivshmem/rust/src/lib.rs
    apps/zephyr/ivshmem/zephyr/module.yml
    apps/zephyr/ivshmem/samples/benchmark/CMakeLists.txt
    apps/zephyr/ivshmem/samples/benchmark/prj.conf
    apps/zephyr/ivshmem/samples/benchmark/prepared.conf
    apps/zephyr/ivshmem/samples/benchmark/src/main.c
    apps/zephyr/ivshmem/samples/benchmark/boards/orangepi_5_plus_rk3588.overlay
    benchmarks/axvisor/board-orangepi-5-plus/ivshmem-benchmark/README.md
    benchmarks/axvisor/board-orangepi-5-plus/ivshmem-benchmark/guest-linux.toml
    benchmarks/axvisor/board-orangepi-5-plus/ivshmem-benchmark/guest-zephyr.toml
    benchmarks/axvisor/board-orangepi-5-plus/ivshmem-benchmark/board-orangepi-5-plus-ivshmem-benchmark.toml
)

LATENCY_TGOSKITS_INPUTS=(
    Cargo.lock
    rust-toolchain.toml
    apps/common/ivshmem/include/ivshmem.h
    apps/common/ivshmem/include/tgos_ivshmem_app.h
    apps/linux/ivshmem/message-peer/Cargo.toml
    apps/linux/ivshmem/message-peer/build.rs
    apps/linux/ivshmem/message-peer/src/lib.rs
    apps/linux/ivshmem/latency/main.c
    apps/zephyr/ivshmem/CMakeLists.txt
    apps/zephyr/ivshmem/zephyr/module.yml
    apps/zephyr/ivshmem/samples/common/boards/orangepi_5_plus_rk3588_axvisor.dtsi
    apps/zephyr/ivshmem/samples/latency/CMakeLists.txt
)

# Every file under these trees is recorded in manifest.toml, so the latency
# sample and its benchmark case can add sources without updating this script.
LATENCY_CASE_SOURCE_TREE="benchmarks/axvisor/board-orangepi-5-plus/ivshmem-latency"
LATENCY_TGOSKITS_SOURCE_TREES=(
    apps/linux/ivshmem/latency
    apps/zephyr/ivshmem/samples/latency
    "${LATENCY_CASE_SOURCE_TREE}"
)
LATENCY_ZEPHYR_SAMPLE="apps/zephyr/ivshmem/samples/latency"
LATENCY_ZEPHYR_BUILD_SUBDIR="objects/zephyr/ivshmem-rk3588-latency"
SOURCE_INPUTS=()

TGOSKITS_COMMIT=""
TGOSIMAGES_COMMIT=""
TGOSKITS_SOURCE_MODE=""
TGOSKITS_WORKTREE=""
TGOSKITS_STATUS_BEFORE=""
WORK_DIR=""
FUNCTIONAL_DIR=""
BENCHMARK_DIR=""
POSIX_CLIENT_DIR=""
ZEPHYR_BENCHMARK_DIR=""
ZEPHYR_MODULE_DIR=""
BALLPICK_LINUX_INITRAMFS=""
BALLPICK_STARRY_INITRAMFS=""
ZEPHYR_BALLPICK_DTB=""
ZEPHYR_BENCHMARK_DTB=""
ZEPHYR_LATENCY_DTB=""
LINUX_IVSHMEM_LIB=""
LINUX_MODULE=""
LINUX_LATENCY_BIN=""
ZEPHYR_SRC=""
ZEPHYR_COMMIT=""

usage() {
    cat <<'EOF'
Build an Orange Pi 5 Plus RK3588 IVSHMEM guest artifact package.

Usage:
  scripts/apps/ivshmem-board-artifacts.sh \
    --linux-kdir <prepared-Linux-KDIR> \
    [--busybox <AArch64-BusyBox>] \
    [--tgoskits-ref <ref> | --tgoskits-src <path>] \
    [options]

Required:
  --linux-kdir <dir>              Matching arm64 Linux KDIR
  --busybox <path>                Matching AArch64 BusyBox; required for the
                                  default package, optional with
                                  --benchmark-only

Options:
  --tgoskits-ref <ref>            Managed TGOSKits ref (default: dev); with
                                  --tgoskits-src, require matching HEAD; managed
                                  dev follows the current remote branch tip
  --tgoskits-src <path>           Use this TGOSKits checkout without fetch,
                                  reset, checkout, or patch; dirty is allowed
  --tgoskits-repo-url <url|path>  Default: rcore-os/tgoskits
  --benchmark-only                Build only the Linux initiator + Zephyr echo
                                  pair, without StarryOS, BallPick, latency,
                                  BusyBox, clang, or rust-lld
  --linux-cross-compile <prefix>  Default: CROSS_COMPILE or aarch64-linux-gnu-
  --musl-cc <path|name>           Default: aarch64-linux-musl-gcc
  --musl-ar <path|name>           Default: aarch64-linux-musl-ar
  --musl-loader <path>            Needed for dynamic BusyBox
  --starry-image <path>           Reuse exact-source StarryOS
  --starry-source-commit <sha>    Must equal the managed TGOSKits commit
  --output-dir <path>             Default: IMAGES/orangepi/ivshmem for the
                                  default package; --benchmark-only defaults to
                                  <build-root>/benchmark-only
  --archive <path>                Default: <output-dir>.tar.gz, except an output
                                  under IMAGES/orangepi uses
                                  <build-root>/<output-basename>.tar.gz; --archive
                                  overrides either default
  -h, --help

Example:
  ./scripts/apps/ivshmem-board-artifacts.sh \
    --tgoskits-ref <sha-or-branch> \
    --linux-kdir /path/to/linux-kdir \
    --busybox /path/to/aarch64-busybox \
    --linux-cross-compile aarch64-linux-gnu- \
    --musl-cc /path/to/aarch64-linux-musl-gcc \
    --musl-ar /path/to/aarch64-linux-musl-ar

The default package places ballpick/, benchmark/ and latency/ directly under
IMAGES/orangepi/ivshmem. It contains fourteen guest files: six BallPick files,
five flat Linux/Zephyr benchmark files and three IVSHMEM guest-to-guest latency
runtime files (latency/linux/ivshmem-linux-latency plus the latency sample
zephyr.bin and runtime zephyr.dtb). --benchmark-only contains only those five
benchmark files and does not require BusyBox, clang, rust-lld or the latency
inputs. Both include manifest.toml and SHA256SUMS.

Zephyr caches follow scripts/os/zephyr.sh: set ZEPHYR_SRC_DIR, ZEPHYR_SDK_DIR,
ZEPHYR_PYENV, ZEPHYR_PYTHON or ZEPHYR_CROSS_COMPILE in the environment to
reuse prepared trees for the BallPick, benchmark and latency samples.
EOF
}

need_arg() {
    [[ $# -ge 2 ]] || die "$1 needs a value"
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --tgoskits-repo-url) need_arg "$@"; TGOSKITS_REPO_URL="$2"; shift 2 ;;
        --tgoskits-ref)
            need_arg "$@"
            TGOSKITS_REF="$2"
            TGOSKITS_REF_WAS_SET=1
            shift 2
            ;;
        --tgoskits-src|--tgoskits-src-dir)
            need_arg "$@"
            TGOSKITS_SRC_DIR="$2"
            TGOSKITS_SRC_DIR_WAS_SET=1
            shift 2
            ;;
        --benchmark-only) PACKAGE_MODE=benchmark; shift ;;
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

case "${PACKAGE_MODE}" in
    all)
        [[ -n "${OUTPUT_DIR}" ]] ||
            OUTPUT_DIR="${TGOSIMAGES_ROOT}/IMAGES/orangepi/ivshmem"
        PACKAGE_ARTIFACTS=(
            "${BALLPICK_PACKAGE_ARTIFACTS[@]}"
            "${BENCHMARK_PACKAGE_ARTIFACTS[@]}"
            "${LATENCY_PACKAGE_ARTIFACTS[@]}"
        )
        ;;
    benchmark)
        PACKAGE_ARTIFACTS=("${BENCHMARK_PACKAGE_ARTIFACTS[@]}")
        [[ -z "${STARRY_IMAGE_OVERRIDE}${STARRY_SOURCE_COMMIT}" ]] ||
            die "--starry-image/--starry-source-commit are unavailable with --benchmark-only"
        ;;
    *) die "Unknown package mode: ${PACKAGE_MODE}" ;;
esac

if [[ ${TGOSKITS_SRC_DIR_WAS_SET} -eq 0 ]]; then
    [[ -n "${TGOSKITS_REPO_URL}" ]] || die "TGOSKITS repository must not be empty"
    [[ -n "${TGOSKITS_REF}" ]] || die "TGOSKITS ref must not be empty"
fi
[[ -n "${LINUX_KDIR}" ]] || die "--linux-kdir is required"
if [[ "${PACKAGE_MODE}" == all ]]; then
    [[ -n "${BUSYBOX}" ]] || die "--busybox is required for the default package"
fi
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

    if [[ "${PACKAGE_MODE}" == all ]]; then
        [[ "${BUSYBOX}" == /* ]] || BUSYBOX=$(cd "$(dirname "${BUSYBOX}")" &&
            pwd -P)/$(basename "${BUSYBOX}")
        [[ -x "${BUSYBOX}" ]] || die "BusyBox not found or not executable: ${BUSYBOX}"
    fi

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
    if [[ "${PACKAGE_MODE}" == all ]]; then
        CLANG=$(resolve_executable "clang" "${CLANG}")
        RUST_LLD=$(resolve_executable "rust-lld" "${RUST_LLD}")
    fi
    if [[ -n "${MUSL_LOADER}" ]]; then
        [[ "${MUSL_LOADER}" == /* ]] || die "--musl-loader must be absolute"
        [[ -s "${MUSL_LOADER}" ]] || die "musl loader not found: ${MUSL_LOADER}"
    fi

    if [[ "${PACKAGE_MODE}" == all ]]; then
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
    fi
}

resolve_managed_tgoskits_ref() {
    local ref="$1" resolved

    [[ "${ref}" == dev ]] || {
        printf '%s\n' "${ref}"
        return 0
    }
    if [[ -n "${BUILD_SOURCE_CACHE_DIR:-}" ]]; then
        resolved=$(bash "${TGOS_BUILD_LIB_DIR}/git-source-cache.sh" ref \
            "${TGOSKITS_SRC_DIR}" dev) || return 1
    else
        git -C "${TGOSKITS_SRC_DIR}" fetch --quiet --no-tags --depth=1 \
            origin dev || return 1
        resolved=$(git -C "${TGOSKITS_SRC_DIR}" rev-parse \
            'FETCH_HEAD^{commit}') || return 1
    fi
    printf '%s\n' "${resolved}"
}

resolve_tgoskits() {
    local source_top actual_commit expected_commit managed_ref

    [[ "${BUILD_ROOT}" != / ]] || die "Refusing to use / as build root"
    mkdir -p "${BUILD_ROOT}"
    BUILD_ROOT=$(cd "${BUILD_ROOT}" && pwd -P)
    WORK_DIR="${BUILD_ROOT}/work"

    if [[ ${TGOSKITS_SRC_DIR_WAS_SET} -eq 1 ]]; then
        source_top=$(git -C "${TGOSKITS_SRC_DIR}" rev-parse --show-toplevel 2>/dev/null) ||
            die "Explicit TGOSKits source is not a Git checkout: ${TGOSKITS_SRC_DIR}"
        TGOSKITS_SRC_DIR=$(cd "${source_top}" && pwd -P)
        TGOSKITS_SOURCE_MODE=local
        actual_commit=$(git -C "${TGOSKITS_SRC_DIR}" rev-parse HEAD)
        if [[ ${TGOSKITS_REF_WAS_SET} -eq 1 ]]; then
            expected_commit=$(git -C "${TGOSKITS_SRC_DIR}" rev-parse --verify \
                "${TGOSKITS_REF}^{commit}" 2>/dev/null) ||
                die "TGOSKits ref is not available in the explicit checkout: ${TGOSKITS_REF}"
            [[ "${actual_commit}" == "${expected_commit}" ]] ||
                die "Explicit TGOSKits HEAD ${actual_commit} does not match ${TGOSKITS_REF} (${expected_commit})"
        else
            TGOSKITS_REF=local
        fi
    else
        TGOSKITS_SOURCE_MODE=managed
        TGOSKITS_SRC_DIR="${BUILD_ROOT}/tgoskits"
        clone_repository "${TGOSKITS_REPO_URL}" "${TGOSKITS_SRC_DIR}"
        if git -C "${TGOSKITS_SRC_DIR}" remote get-url origin >/dev/null 2>&1; then
            git -C "${TGOSKITS_SRC_DIR}" remote set-url origin "${TGOSKITS_REPO_URL}"
        else
            git -C "${TGOSKITS_SRC_DIR}" remote add origin "${TGOSKITS_REPO_URL}"
        fi
        managed_ref=$(resolve_managed_tgoskits_ref "${TGOSKITS_REF}") ||
            die "Cannot resolve managed TGOSKits ref: ${TGOSKITS_REF}"
        prepare_patched_source "${TGOSKITS_SRC_DIR}" "${managed_ref}" \
            /nonexistent-tgos-patches
        TGOSKITS_SRC_DIR=$(cd "$(git -C "${TGOSKITS_SRC_DIR}" rev-parse --show-toplevel)" &&
            pwd -P)
    fi
    TGOSKITS_COMMIT=$(git -C "${TGOSKITS_SRC_DIR}" rev-parse HEAD)
    FUNCTIONAL_DIR="${TGOSKITS_SRC_DIR}/apps/axvisor/normal/board-ballpick-robot/ivshmem/functional"
    if [[ ! -d "${FUNCTIONAL_DIR}" &&
        -d "${TGOSKITS_SRC_DIR}/test-suit/axvisor/board/orangepi-5-plus/ivshmem-functional" ]]; then
        FUNCTIONAL_DIR="${TGOSKITS_SRC_DIR}/test-suit/axvisor/board/orangepi-5-plus/ivshmem-functional"
    fi
    BENCHMARK_DIR="${TGOSKITS_SRC_DIR}/benchmarks/axvisor/board-orangepi-5-plus/ivshmem-benchmark"
    POSIX_CLIENT_DIR="${FUNCTIONAL_DIR}/client"
    ZEPHYR_BENCHMARK_DIR="${TGOSKITS_SRC_DIR}/apps/zephyr/ivshmem/samples/benchmark"
    ZEPHYR_MODULE_DIR="${TGOSKITS_SRC_DIR}/apps/zephyr/ivshmem"
    TGOSKITS_STATUS_BEFORE=$(git -C "${TGOSKITS_SRC_DIR}" status --short \
        --untracked-files=normal -- . ':(exclude).patch_stamps')
    if [[ -n "${TGOSKITS_STATUS_BEFORE}" ]]; then
        [[ "${TGOSKITS_SOURCE_MODE}" == local ]] ||
            die "Managed TGOSKits checkout is dirty"
        TGOSKITS_WORKTREE=dirty
        warn "Building the exact dirty TGOSKits checkout at ${TGOSKITS_SRC_DIR}"
    else
        TGOSKITS_WORKTREE=clean
    fi
    if [[ "${PACKAGE_MODE}" == benchmark && -z "${OUTPUT_DIR}" ]]; then
        OUTPUT_DIR="${BUILD_ROOT}/benchmark-only"
    fi
}

validate_tgoskits() {
    local input required
    for required in \
        "${TGOSKITS_SRC_DIR}/apps/common/ivshmem/include/ivshmem.h" \
        "${TGOSKITS_SRC_DIR}/apps/common/ivshmem/include/tgos_ivshmem_app.h" \
        "${TGOSKITS_SRC_DIR}/apps/linux/ivshmem/message-peer/Cargo.toml" \
        "${TGOSKITS_SRC_DIR}/apps/linux/ivshmem/bar2-wb/ivshmem.c" \
        "${ZEPHYR_MODULE_DIR}/zephyr/module.yml" \
        "${TGOSKITS_SRC_DIR}/apps/linux/ivshmem/benchmark/main.c" \
        "${BENCHMARK_DIR}/guest-linux.toml" \
        "${BENCHMARK_DIR}/guest-zephyr.toml" \
        "${BENCHMARK_DIR}/board-orangepi-5-plus-ivshmem-benchmark.toml" \
        "${ZEPHYR_BENCHMARK_DIR}/CMakeLists.txt" \
        "${ZEPHYR_BENCHMARK_DIR}/prepared.conf" \
        "${ZEPHYR_BENCHMARK_DIR}/src/main.c" \
        "${ZEPHYR_BENCHMARK_DIR}/boards/orangepi_5_plus_rk3588.overlay"; do
        [[ -s "${required}" ]] || die "Required TGOSkits input missing: ${required}"
    done
    if [[ "${PACKAGE_MODE}" == all ]]; then
        for required in \
            "${TGOSKITS_SRC_DIR}/apps/starry/ivshmem/board-orangepi-5-plus.toml" \
            "${TGOSKITS_SRC_DIR}/apps/starry/ivshmem/src/starry_ivshmem.c" \
            "${FUNCTIONAL_DIR}/guest-init.c" \
            "${FUNCTIONAL_DIR}/guest-job.sh" \
            "${FUNCTIONAL_DIR}/linux-init.sh" \
            "${POSIX_CLIENT_DIR}/roundtrip.c" \
            "${POSIX_CLIENT_DIR}/zephyr/CMakeLists.txt"; do
            [[ -s "${required}" ]] ||
                die "Required TGOSkits input missing: ${required}"
        done
        for input in "${LATENCY_TGOSKITS_INPUTS[@]}"; do
            [[ -s "${TGOSKITS_SRC_DIR}/${input}" ]] ||
                die "Required latency source input missing: ${TGOSKITS_SRC_DIR}/${input}"
        done
        if [[ ! -d "${TGOSKITS_SRC_DIR}/${LATENCY_CASE_SOURCE_TREE}" ]]; then
            warn "Latency benchmark case directory not found: ${TGOSKITS_SRC_DIR}/${LATENCY_CASE_SOURCE_TREE}"
        fi
    fi

    for input in "${BENCHMARK_TGOSKITS_INPUTS[@]}"; do
        [[ -s "${TGOSKITS_SRC_DIR}/${input}" ]] ||
            die "Required benchmark source input missing: ${TGOSKITS_SRC_DIR}/${input}"
    done
}

collect_source_inputs() {
    local tree
    local -a inputs=("${BENCHMARK_TGOSKITS_INPUTS[@]}")

    if [[ "${PACKAGE_MODE}" == all ]]; then
        inputs+=("${LATENCY_TGOSKITS_INPUTS[@]}")
        for tree in "${LATENCY_TGOSKITS_SOURCE_TREES[@]}"; do
            [[ -d "${TGOSKITS_SRC_DIR}/${tree}" ]] || continue
            mapfile -t -O "${#inputs[@]}" inputs < <(cd "${TGOSKITS_SRC_DIR}" && find "${tree}" -type f)
        done
    fi
    mapfile -t SOURCE_INPUTS < <(printf '%s\n' "${inputs[@]}" | LC_ALL=C sort -u)
}

prepare_work() {
    case "${WORK_DIR}" in "${BUILD_ROOT}"/*) ;; *) die "Bad work directory" ;; esac
    rm -rf "${WORK_DIR}"
    mkdir -p "${WORK_DIR}/bin" "${WORK_DIR}/cargo-target" "${WORK_DIR}/module"
}

musl_compile() {
    "${MUSL_CC}" -std=c11 -O2 -Wall -Wextra -Wpedantic -fno-common "$@"
}

build_linux_c_lib() {
    local target="${WORK_DIR}/cargo-target"
    (
        cd "${TGOSKITS_SRC_DIR}"
        CARGO_NET_OFFLINE=true \
        CARGO_TARGET_AARCH64_UNKNOWN_LINUX_MUSL_LINKER="${MUSL_CC}" \
        CC_aarch64_unknown_linux_musl="${MUSL_CC}" \
        AR_aarch64_unknown_linux_musl="${MUSL_AR}" \
        RUSTFLAGS="-C target-feature=+crt-static" \
            cargo build --locked --release --package linux-ivshmem-subscriber --lib \
                --target aarch64-unknown-linux-musl --target-dir "${target}"
    )
    LINUX_IVSHMEM_LIB="${target}/aarch64-unknown-linux-musl/release/liblinux_ivshmem.a"
    [[ -s "${LINUX_IVSHMEM_LIB}" ]] ||
        die "Linux C ABI library was not built: ${LINUX_IVSHMEM_LIB}"
}

build_ballpick_clients() {
    local client="${POSIX_CLIENT_DIR}"
    musl_compile -D_POSIX_C_SOURCE=200809L -DBALLPICK_LOCAL_PEER_ID=0 \
        -I"${TGOSKITS_SRC_DIR}/apps/common/ivshmem/include" \
        -I"${TGOSKITS_SRC_DIR}/apps/linux/ivshmem/lib" \
        "${client}/roundtrip.c" "${client}/posix.c" "${LINUX_IVSHMEM_LIB}" \
        -static -no-pie -Wl,--gc-sections \
        -o "${WORK_DIR}/bin/ivshmem-roundtrip-linux"
    musl_compile -D_POSIX_C_SOURCE=200809L -DBALLPICK_LOCAL_PEER_ID=1 \
        -I"${TGOSKITS_SRC_DIR}/apps/common/ivshmem/include" \
        -I"${TGOSKITS_SRC_DIR}/apps/linux/ivshmem/lib" \
        -I"${TGOSKITS_SRC_DIR}/apps/starry/ivshmem/src" \
        "${client}/roundtrip.c" "${client}/posix.c" \
        "${TGOSKITS_SRC_DIR}/apps/starry/ivshmem/src/starry_ivshmem.c" \
        -static -no-pie -Wl,--gc-sections \
        -o "${WORK_DIR}/bin/ivshmem-roundtrip-starry"
}

build_linux_benchmark() {
    musl_compile \
        -O0 -g \
        -D_POSIX_C_SOURCE=200809L \
        -DIVSHMEM_BENCH_PREPARED=1 \
        -DIVSHMEM_BENCH_ITERATIONS=100 \
        -I"${TGOSKITS_SRC_DIR}/apps/common/ivshmem/include" \
        "${TGOSKITS_SRC_DIR}/apps/linux/ivshmem/benchmark/main.c" \
        "${LINUX_IVSHMEM_LIB}" \
        -static -no-pie -Wl,--gc-sections \
        -o "${WORK_DIR}/bin/ivshmem-linux-bench"
}

validate_linux_program() {
    local binary="$1" header layout

    [[ -s "${binary}" ]] || die "Linux latency program was not built: ${binary}"
    header=$("${READELF}" -h "${binary}")
    grep -q 'Machine:.*AArch64' <<<"${header}" ||
        die "Linux latency program is not an AArch64 ELF: ${binary}"
    grep -q 'Type:.*EXEC' <<<"${header}" ||
        die "Linux latency program is not a non-PIE executable: ${binary}"
    layout=$("${READELF}" -lW "${binary}")
    if grep -q 'INTERP' <<<"${layout}"; then
        die "Linux latency program is not statically linked: ${binary}"
    fi
}

build_linux_latency() {
    musl_compile \
        -D_POSIX_C_SOURCE=200809L \
        -I"${TGOSKITS_SRC_DIR}/apps/common/ivshmem/include" \
        -I"${TGOSKITS_SRC_DIR}/apps/linux/ivshmem/lib" \
        "${TGOSKITS_SRC_DIR}/apps/linux/ivshmem/latency/main.c" \
        "${LINUX_IVSHMEM_LIB}" \
        -static -no-pie -Wl,--gc-sections \
        -o "${WORK_DIR}/bin/ivshmem-linux-latency"
    LINUX_LATENCY_BIN="${WORK_DIR}/bin/ivshmem-linux-latency"
    validate_linux_program "${LINUX_LATENCY_BIN}"
}

build_zephyr_latency() {
    "${TGOSIMAGES_ROOT}/scripts/os/zephyr.sh" orangepi-5-plus \
        --app "${TGOSKITS_SRC_DIR}/${LATENCY_ZEPHYR_SAMPLE}" \
        --extra-module "${ZEPHYR_MODULE_DIR}" \
        --images-dir "${WORK_DIR}/zephyr/latency" --image-name zephyr \
        --build-subdir "${LATENCY_ZEPHYR_BUILD_SUBDIR}"
    [[ -s "${WORK_DIR}/zephyr/latency/zephyr" ]] ||
        die "Zephyr latency BIN was not built: ${WORK_DIR}/zephyr/latency/zephyr"
    [[ -s "${WORK_DIR}/zephyr/latency/zephyr.dtb" ]] ||
        die "Zephyr latency DTB was not built: ${WORK_DIR}/zephyr/latency/zephyr.dtb"
}

resolve_zephyr_commit() {
    ZEPHYR_SRC="${ZEPHYR_SRC_DIR:-${BUILD_DIR}/zephyr}"
    ZEPHYR_COMMIT=$(git -C "${ZEPHYR_SRC}" rev-parse HEAD 2>/dev/null) ||
        die "Cannot read the Zephyr source commit from ${ZEPHYR_SRC}"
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

build_ballpick_inits() {
    compile_init "${FUNCTIONAL_DIR}/guest-init.c" "${WORK_DIR}/bin/ballpick-starry-init"
}

build_zephyr_ballpick() {
    "${TGOSIMAGES_ROOT}/scripts/os/zephyr.sh" orangepi-5-plus \
        --app "${POSIX_CLIENT_DIR}/zephyr" --extra-module "${ZEPHYR_MODULE_DIR}" \
        --images-dir "${WORK_DIR}/zephyr/ballpick" --image-name zephyr \
        --build-subdir objects/zephyr/ivshmem-rk3588-ballpick
}

build_zephyr_benchmark() {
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
        --tgoskits-src-dir "${TGOSKITS_SRC_DIR}" \
        --kernel-build-dir "${LINUX_KDIR}" \
        --output-dir "${WORK_DIR}/module" \
        --arch arm64 --cross-compile "${LINUX_CROSS_COMPILE}"
    LINUX_MODULE="${WORK_DIR}/module/ivshmem.ko"
    [[ -s "${LINUX_MODULE}" ]] ||
        die "Linux KDIR did not produce ${LINUX_MODULE}"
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

build_ballpick_initramfs() {
    local linux_root="${WORK_DIR}/roots/ballpick-linux"
    local starry_root="${WORK_DIR}/roots/ballpick-starry"

    make_root "${linux_root}" linux-ivshmem
    install_busybox "${linux_root}"
    install -m 0755 "${WORK_DIR}/bin/ivshmem-roundtrip-linux" \
        "${linux_root}/usr/bin/ivshmem-roundtrip"
    install -m 0755 "${FUNCTIONAL_DIR}/guest-job.sh" \
        "${linux_root}/usr/bin/ballpick-ivshmem-job"
    install -m 0644 "${LINUX_MODULE}" \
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

validate_benchmark_contract() {
    grep -Fqx 'kernel_path = "/guest/ivshmem/benchmark/linux/Image"' \
        "${BENCHMARK_DIR}/guest-linux.toml" ||
        die "Benchmark Linux VM does not consume /guest/ivshmem/benchmark/linux/Image"
    grep -Fqx 'kernel_path = "/guest/ivshmem/benchmark/zephyr/zephyr.bin"' \
        "${BENCHMARK_DIR}/guest-zephyr.toml" ||
        die "Benchmark Zephyr VM does not consume /guest/ivshmem/benchmark/zephyr/zephyr.bin"
    grep -Fqx 'dtb_path = "/guest/ivshmem/benchmark/zephyr/zephyr.dtb"' \
        "${BENCHMARK_DIR}/guest-zephyr.toml" ||
        die "Benchmark Zephyr VM DTB path does not match the package"
    grep -Fq 'IVSHMEM_BENCH_PREPARED=1' \
        "${ZEPHYR_BENCHMARK_DIR}/CMakeLists.txt" ||
        die "Benchmark Zephyr CMake does not require the prepared profile"
    grep -Fq 'prepared.conf' "${ZEPHYR_BENCHMARK_DIR}/CMakeLists.txt" ||
        die "Benchmark Zephyr CMake does not include prepared.conf"
}

validate_tgoskits_unchanged() {
    local status_after
    status_after=$(git -C "${TGOSKITS_SRC_DIR}" status --short \
        --untracked-files=normal -- . ':(exclude).patch_stamps')
    [[ "${status_after}" == "${TGOSKITS_STATUS_BEFORE}" ]] ||
        die "TGOSKits checkout changed during the build"
}

validate_outputs() {
    validate_zephyr benchmark "${WORK_DIR}/zephyr/benchmark" >/dev/null
    ZEPHYR_BENCHMARK_DTB="${WORK_DIR}/zephyr/benchmark/zephyr-runtime.dtb"
    clean_dtb benchmark "${WORK_DIR}/zephyr/benchmark/zephyr.dtb" "${ZEPHYR_BENCHMARK_DTB}"
    fdtget -p "${ZEPHYR_BENCHMARK_DTB}" /serial@feb50000 >/dev/null 2>&1 ||
        die "Benchmark DTB lacks the board console UART"
    validate_benchmark_contract
    if [[ "${PACKAGE_MODE}" == all ]]; then
        validate_linux_program "${LINUX_LATENCY_BIN}"
        validate_zephyr latency "${WORK_DIR}/zephyr/latency" >/dev/null
        ZEPHYR_LATENCY_DTB="${WORK_DIR}/zephyr/latency/zephyr-runtime.dtb"
        clean_dtb latency "${WORK_DIR}/zephyr/latency/zephyr.dtb" \
            "${ZEPHYR_LATENCY_DTB}"
        validate_zephyr ballpick "${WORK_DIR}/zephyr/ballpick" >/dev/null
        ZEPHYR_BALLPICK_DTB="${WORK_DIR}/zephyr/ballpick/zephyr-runtime.dtb"
        clean_dtb ballpick "${WORK_DIR}/zephyr/ballpick/zephyr.dtb" \
            "${ZEPHYR_BALLPICK_DTB}"
        fdtget -p "${ZEPHYR_BALLPICK_DTB}" /serial@feb90000 >/dev/null 2>&1 ||
            die "BallPick DTB lacks UART6"
        fdtget "${ZEPHYR_BALLPICK_DTB}" /aliases robot-uart >/dev/null 2>&1 ||
            die "BallPick DTB lacks the robot UART alias"
    fi
    validate_tgoskits_unchanged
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

manifest_common_is_expected() {
    local manifest="$1"

    grep -qx 'schema_version = 1' <<<"${manifest}" &&
        grep -qx 'platform = "orangepi-5-plus"' <<<"${manifest}" &&
        grep -qx 'arch = "aarch64"' <<<"${manifest}" &&
        grep -Eq '^linux_release = "[^"]+"$' <<<"${manifest}" &&
        grep -qx 'benchmark_iterations = 100' <<<"${manifest}" &&
        grep -Eq '^tgosimages_commit = "[0-9a-f]{40}"$' <<<"${manifest}" &&
        grep -Eq '^tgoskits_ref = ".*"$' <<<"${manifest}" &&
        grep -Eq '^tgoskits_commit = "[0-9a-f]{40}"$' <<<"${manifest}" &&
        grep -qx 'zephyr_image_base = "0x40000000"' <<<"${manifest}" &&
        grep -qx 'checksums = "SHA256SUMS"' <<<"${manifest}"
}

manifest_artifacts_are_expected() {
    local manifest="$1" artifact
    shift

    [[ $(grep -c '^\[\[artifacts\]\]$' <<<"${manifest}") -eq $# ]] || return 1
    [[ $(grep -c '^bytes = [0-9][0-9]*$' <<<"${manifest}") -eq $# ]] || return 1
    for artifact in "$@"; do
        grep -Fqx "path = \"${artifact}\"" <<<"${manifest}" || return 1
    done
}

manifest_sources_are_expected() {
    local manifest="$1" input
    shift

    [[ $(grep -c '^\[\[tgoskits_sources\]\]$' <<<"${manifest}") -eq $# ]] ||
        return 1
    for input in "$@"; do
        grep -Fqx "path = \"${input}\"" <<<"${manifest}" || return 1
    done
}

manifest_text_is_expected() {
    local manifest="$1"

    grep -qx "artifact_set = \"${PACKAGE_MODE}\"" <<<"${manifest}" &&
        grep -qx 'benchmark_kind = "linux-zephyr-ivshmem-roundtrip"' <<<"${manifest}" &&
        grep -qx 'benchmark_prepared = true' <<<"${manifest}" &&
        grep -qx 'benchmark_linux_kernel = "/guest/ivshmem/benchmark/linux/Image"' \
            <<<"${manifest}" &&
        grep -qx 'benchmark_linux_program = "/guest/ivshmem/benchmark/linux/ivshmem-linux-bench"' \
            <<<"${manifest}" &&
        grep -qx 'benchmark_linux_module = "/guest/ivshmem/benchmark/linux/ivshmem.ko"' \
            <<<"${manifest}" &&
        grep -qx 'benchmark_zephyr_kernel = "/guest/ivshmem/benchmark/zephyr/zephyr.bin"' \
            <<<"${manifest}" &&
        grep -qx 'benchmark_zephyr_dtb = "/guest/ivshmem/benchmark/zephyr/zephyr.dtb"' \
            <<<"${manifest}" &&
        grep -Eq '^linux_module_sha256 = "[0-9a-f]{64}"$' <<<"${manifest}" &&
        grep -Eq '^tgoskits_source_mode = "(local|managed)"$' <<<"${manifest}" &&
        grep -Eq '^tgoskits_worktree = "(clean|dirty)"$' <<<"${manifest}" &&
        grep -Eq '^zephyr_ref = ".+"$' <<<"${manifest}" &&
        grep -Eq '^zephyr_commit = "[0-9a-f]{40}"$' <<<"${manifest}" &&
        manifest_latency_is_expected "${manifest}" &&
        manifest_common_is_expected "${manifest}" &&
        manifest_artifacts_are_expected "${manifest}" "${PACKAGE_ARTIFACTS[@]}" &&
        manifest_sources_are_expected "${manifest}" "${SOURCE_INPUTS[@]}"
}

manifest_latency_is_expected() {
    local manifest="$1"

    if [[ "${PACKAGE_MODE}" != all ]]; then
        ! grep -q '^latency' <<<"${manifest}"
        return
    fi
    grep -qx 'latency_kind = "ivshmem-guest-to-guest-latency"' <<<"${manifest}" &&
        grep -qx 'latency_linux_program_format = "static-non-pie-aarch64"' <<<"${manifest}" &&
        grep -qx 'latency_linux_program = "/guest/ivshmem/latency/linux/ivshmem-linux-latency"' \
            <<<"${manifest}" &&
        grep -qx 'latency_linux_kernel = "/guest/ivshmem/benchmark/linux/Image"' \
            <<<"${manifest}" &&
        grep -qx 'latency_linux_module = "/guest/ivshmem/benchmark/linux/ivshmem.ko"' \
            <<<"${manifest}" &&
        grep -qx 'latency_zephyr_kernel = "/guest/ivshmem/latency/zephyr/zephyr.bin"' \
            <<<"${manifest}" &&
        grep -qx 'latency_zephyr_dtb = "/guest/ivshmem/latency/zephyr/zephyr.dtb"' \
            <<<"${manifest}" &&
        grep -qx 'latency_zephyr_dtb_runtime_cleanup = true' <<<"${manifest}"
}

output_is_previous_package() {
    local root="$1" relative manifest_contents artifact expected
    local manifest="${root}/manifest.toml"

    [[ -d "${root}" && ! -L "${root}" ]] || return 1
    [[ -f "${manifest}" && ! -L "${manifest}" ]] || return 1
    manifest_contents=$(<"${manifest}") || return 1
    manifest_text_is_expected "${manifest_contents}" || return 1

    for relative in "${PACKAGE_ARTIFACTS[@]}" manifest.toml SHA256SUMS; do
        [[ -f "${root}/${relative}" && ! -L "${root}/${relative}" ]] || return 1
    done
    [[ -z "$(find "${root}" -mindepth 1 ! -type f ! -type d -print -quit)" ]] ||
        return 1
    while IFS= read -r relative; do
        case "${relative}" in
            manifest.toml|SHA256SUMS) continue ;;
        esac
        expected=0
        for artifact in "${PACKAGE_ARTIFACTS[@]}"; do
            if [[ "${relative}" == "${artifact}" ]]; then
                expected=1
                break
            fi
        done
        [[ ${expected} -eq 1 ]] || return 1
    done < <(find "${root}" -type f -printf '%P\n')
    while IFS= read -r relative; do
        expected=0
        for artifact in "${PACKAGE_ARTIFACTS[@]}"; do
            if [[ "${artifact}" == "${relative}"/* ]]; then
                expected=1
                break
            fi
        done
        [[ ${expected} -eq 1 ]] || return 1
    done < <(find "${root}" -mindepth 1 -type d -printf '%P\n')

    (cd "${root}" && sha256sum -c SHA256SUMS >/dev/null 2>&1)
}

archive_is_previous_package() {
    local archive="$1"
    local checksum="${archive}.sha256"
    local parent basename manifest
    [[ -f "${archive}" && ! -L "${archive}" ]] || return 1
    [[ -f "${checksum}" && ! -L "${checksum}" ]] || return 1
    parent=$(dirname "${archive}")
    basename=$(basename "${checksum}")
    (cd "${parent}" && sha256sum -c "${basename}" >/dev/null 2>&1) || return 1
    manifest=$(tar -xOzf "${archive}" --wildcards '*/manifest.toml' 2>/dev/null) ||
        return 1
    manifest_text_is_expected "${manifest}"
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
    local raw_output="${OUTPUT_DIR}" raw_archive platform_images

    [[ ! -L "${raw_output}" ]] ||
        die "Output path must not be a symlink: ${raw_output}"
    OUTPUT_DIR=$(realpath -m "${raw_output}")
    reject_unsafe_destination "Output directory" "${OUTPUT_DIR}"
    OUTPUT_PARENT=$(dirname "${OUTPUT_DIR}")
    OUTPUT_BASENAME=$(basename "${OUTPUT_DIR}")

    if [[ -z "${ARCHIVE_PATH}" ]]; then
        platform_images="${TGOSIMAGES_ROOT}/IMAGES/orangepi"
        if [[ "${OUTPUT_DIR}" == "${platform_images}" ||
            "${OUTPUT_DIR}" == "${platform_images}"/* ]]; then
            ARCHIVE_PATH="${BUILD_ROOT}/${OUTPUT_BASENAME}.tar.gz"
        else
            ARCHIVE_PATH="${OUTPUT_DIR}.tar.gz"
        fi
    fi
    raw_archive="${ARCHIVE_PATH}"
    [[ ! -L "${raw_archive}" ]] ||
        die "Archive path must not be a symlink: ${raw_archive}"
    ARCHIVE_PATH=$(realpath -m "${raw_archive}")
    validate_output_destination
    validate_archive_destination
    mkdir -p "${OUTPUT_PARENT}" "$(dirname "${ARCHIVE_PATH}")"
}

stage_package() {
    local manifest input artifact module_sha
    STAGE_DIR=$(mktemp -d "${OUTPUT_PARENT}/.${OUTPUT_BASENAME}.XXXXXX")
    copy_artifact() { install -D -m 0644 "$1" "${STAGE_DIR}/$2"; }

    if [[ "${PACKAGE_MODE}" == all ]]; then
        copy_artifact "${LINUX_KDIR}/arch/arm64/boot/Image" \
            ballpick/linux/Image
        copy_artifact "${BALLPICK_LINUX_INITRAMFS}" \
            ballpick/linux/initramfs.cpio.gz
        copy_artifact "${STARRY_IMAGE}" \
            ballpick/starry/orangepi-5-plus
        copy_artifact "${BALLPICK_STARRY_INITRAMFS}" \
            ballpick/starry/initramfs.cpio.gz
        copy_artifact "${WORK_DIR}/zephyr/ballpick/zephyr" \
            ballpick/zephyr/zephyr.bin
        copy_artifact "${ZEPHYR_BALLPICK_DTB}" \
            ballpick/zephyr/zephyr.dtb
    fi
    copy_artifact "${LINUX_KDIR}/arch/arm64/boot/Image" \
        benchmark/linux/Image
    install -D -m 0755 "${WORK_DIR}/bin/ivshmem-linux-bench" \
        "${STAGE_DIR}/benchmark/linux/ivshmem-linux-bench"
    copy_artifact "${LINUX_MODULE}" benchmark/linux/ivshmem.ko
    copy_artifact "${WORK_DIR}/zephyr/benchmark/zephyr" benchmark/zephyr/zephyr.bin
    copy_artifact "${ZEPHYR_BENCHMARK_DTB}" benchmark/zephyr/zephyr.dtb
    if [[ "${PACKAGE_MODE}" == all ]]; then
        install -D -m 0755 "${LINUX_LATENCY_BIN}" \
            "${STAGE_DIR}/latency/linux/ivshmem-linux-latency"
        copy_artifact "${WORK_DIR}/zephyr/latency/zephyr" latency/zephyr/zephyr.bin
        copy_artifact "${ZEPHYR_LATENCY_DTB}" latency/zephyr/zephyr.dtb
    fi

    module_sha=$(sha256sum "${LINUX_MODULE}" | awk '{print $1}')
    manifest="${STAGE_DIR}/manifest.toml"
    cat >"${manifest}" <<EOF
schema_version = 1
artifact_set = "${PACKAGE_MODE}"
platform = "orangepi-5-plus"
arch = "aarch64"
benchmark_kind = "linux-zephyr-ivshmem-roundtrip"
benchmark_prepared = true
benchmark_iterations = 100
benchmark_linux_kernel = "/guest/ivshmem/benchmark/linux/Image"
benchmark_linux_program = "/guest/ivshmem/benchmark/linux/ivshmem-linux-bench"
benchmark_linux_module = "/guest/ivshmem/benchmark/linux/ivshmem.ko"
benchmark_zephyr_kernel = "/guest/ivshmem/benchmark/zephyr/zephyr.bin"
benchmark_zephyr_dtb = "/guest/ivshmem/benchmark/zephyr/zephyr.dtb"
EOF
    if [[ "${PACKAGE_MODE}" == all ]]; then
        cat >>"${manifest}" <<EOF
latency_kind = "ivshmem-guest-to-guest-latency"
latency_linux_program_format = "static-non-pie-aarch64"
latency_linux_program = "/guest/ivshmem/latency/linux/ivshmem-linux-latency"
# The latency case reuses the Linux kernel and module installed by the
# roundtrip benchmark artifacts of this same package.
latency_linux_kernel = "/guest/ivshmem/benchmark/linux/Image"
latency_linux_module = "/guest/ivshmem/benchmark/linux/ivshmem.ko"
latency_zephyr_kernel = "/guest/ivshmem/latency/zephyr/zephyr.bin"
latency_zephyr_dtb = "/guest/ivshmem/latency/zephyr/zephyr.dtb"
latency_zephyr_dtb_runtime_cleanup = true
EOF
    fi
    cat >>"${manifest}" <<EOF
linux_release = "${LINUX_RELEASE}"
linux_module_sha256 = "${module_sha}"
tgosimages_commit = "${TGOSIMAGES_COMMIT}"
tgoskits_source_mode = "${TGOSKITS_SOURCE_MODE}"
tgoskits_worktree = "${TGOSKITS_WORKTREE}"
tgoskits_ref = "${TGOSKITS_REF}"
tgoskits_commit = "${TGOSKITS_COMMIT}"
zephyr_ref = "${ZEPHYR_REF:-pinned-by-zephyr.sh}"
zephyr_commit = "${ZEPHYR_COMMIT}"
zephyr_image_base = "0x40000000"
checksums = "SHA256SUMS"
EOF
    for input in "${SOURCE_INPUTS[@]}"; do
        cat >>"${manifest}" <<EOF

[[tgoskits_sources]]
path = "${input}"
sha256 = "$(sha256sum "${TGOSKITS_SRC_DIR}/${input}" | awk '{print $1}')"
EOF
    done
    for artifact in "${PACKAGE_ARTIFACTS[@]}"; do
        cat >>"${manifest}" <<EOF

[[artifacts]]
path = "${artifact}"
bytes = $(stat -c %s "${STAGE_DIR}/${artifact}")
sha256 = "$(sha256sum "${STAGE_DIR}/${artifact}" | awk '{print $1}')"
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

for command in awk basename cargo cp dd dirname fdtget fdtput find git grep \
    install ln make mkdir mktemp mv od readelf realpath rm sed sha256sum \
    stat tar tr; do
    command -v "${command}" >/dev/null 2>&1 || die "Required command not found: ${command}"
done

resolve_inputs
resolve_tgoskits
validate_tgoskits
collect_source_inputs
set_packaging_paths
TGOSIMAGES_COMMIT=$(git -C "${TGOSIMAGES_ROOT}" rev-parse HEAD)
prepare_work

info "PACKAGE_MODE=${PACKAGE_MODE}"
info "TGOSKITS_SOURCE_MODE=${TGOSKITS_SOURCE_MODE}"
info "TGOSKITS_SRC_DIR=${TGOSKITS_SRC_DIR}"
info "TGOSKITS_COMMIT=${TGOSKITS_COMMIT}"
info "TGOSKITS_WORKTREE=${TGOSKITS_WORKTREE}"
info "LINUX_RELEASE=${LINUX_RELEASE}"
info "OUTPUT_DIR=${OUTPUT_DIR}"

build_linux_c_lib
if [[ "${PACKAGE_MODE}" == all ]]; then
    build_ballpick_clients
    build_ballpick_inits
    build_zephyr_ballpick
    build_starry
    build_linux_latency
    build_zephyr_latency
fi
build_zephyr_benchmark
build_linux_benchmark
build_module
if [[ "${PACKAGE_MODE}" == all ]]; then
    build_ballpick_initramfs
fi
resolve_zephyr_commit
validate_outputs
stage_package
publish_package

success "Guest artifact tree: ${OUTPUT_DIR}"
success "Manual extraction package: ${ARCHIVE_PATH}"
