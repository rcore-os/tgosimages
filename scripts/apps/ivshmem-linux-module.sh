#!/usr/bin/env bash

set -euo pipefail

SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" >/dev/null 2>&1 && pwd -P)
TGOSIMAGES_ROOT=$(cd "${SCRIPT_DIR}/../.." && pwd -P)
source "${TGOSIMAGES_ROOT}/scripts/lib/build-paths.sh"
build_paths_init "$TGOSIMAGES_ROOT"

source "${TGOSIMAGES_ROOT}/scripts/lib/utils.sh"

TGOSKITS_SRC_DIR=""
KERNEL_BUILD_DIR="${KDIR:-}"
OUTPUT_DIR="${IVSHMEM_OUTPUT_DIR:-}"
ARCH="${ARCH:-}"
CROSS_COMPILE="${CROSS_COMPILE:-}"

WORK_DIR=""
PUBLISH_TEMP=""

usage() {
    cat <<'EOF'
Build the independent AxVisor IVSHMEM Write-Back Linux kernel module from an
explicit local TGOSKits checkout.

Usage:
  scripts/apps/ivshmem-linux-module.sh \
      --tgoskits-src-dir <tgoskits-checkout> \
      --kernel-build-dir <linux-kdir> \
      --output-dir <directory> [options]

Source:
  --tgoskits-src-dir <path>  Exact local TGOSKits checkout; reads only
                             apps/linux/ivshmem/bar2-wb/ivshmem.c and
                             apps/linux/ivshmem/bar2-wb/Kbuild

Required paths:
  --kernel-build-dir <path>  Prepared Linux build tree or installed headers
                             matching the target kernel; KDIR is also accepted
  --output-dir <path>        Directory for the one output module;
                             IVSHMEM_OUTPUT_DIR is also accepted

Optional variables and overrides:
  --arch <arch>              Kernel ARCH value (default: ARCH environment,
                             otherwise arm64); only arm64 is accepted
  --cross-compile <prefix>   Kernel CROSS_COMPILE value
                             (default: CROSS_COMPILE environment)
  -h, --help                 Show this help

The script never fetches source or inspects the host's default kernel. It reads
the two Write-Back files, builds only ivshmem.ko in an isolated temporary
directory, and atomically publishes that one local module.
EOF
}

cleanup() {
    local status=$?
    if [[ -n "${PUBLISH_TEMP}" ]]; then
        rm -f -- "${PUBLISH_TEMP}"
    fi
    if [[ -n "${WORK_DIR}" ]]; then
        rm -rf -- "${WORK_DIR}"
    fi
    exit "${status}"
}
trap cleanup EXIT

while [[ $# -gt 0 ]]; do
    case "$1" in
        --tgoskits-src-dir)
            [[ $# -ge 2 ]] || die "--tgoskits-src-dir needs a path"
            TGOSKITS_SRC_DIR="$2"
            shift 2
            ;;
        --kernel-build-dir)
            [[ $# -ge 2 ]] || die "--kernel-build-dir needs a path"
            KERNEL_BUILD_DIR="$2"
            shift 2
            ;;
        --output-dir)
            [[ $# -ge 2 ]] || die "--output-dir needs a path"
            OUTPUT_DIR="$2"
            shift 2
            ;;
        --arch)
            [[ $# -ge 2 ]] || die "--arch needs a value"
            ARCH="$2"
            shift 2
            ;;
        --cross-compile)
            [[ $# -ge 2 ]] || die "--cross-compile needs a value"
            CROSS_COMPILE="$2"
            shift 2
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        *)
            die "Unknown option: $1"
            ;;
    esac
done

[[ -n "${TGOSKITS_SRC_DIR}" ]] ||
    die "--tgoskits-src-dir is required"
[[ -n "${KERNEL_BUILD_DIR}" ]] ||
    die "--kernel-build-dir or KDIR is required"
[[ -n "${OUTPUT_DIR}" ]] ||
    die "--output-dir or IVSHMEM_OUTPUT_DIR is required"

resolved_kernel_build_dir=$(cd -- "${KERNEL_BUILD_DIR}" >/dev/null 2>&1 && pwd -P) ||
    die "Linux kernel build directory not found: ${KERNEL_BUILD_DIR}"
KERNEL_BUILD_DIR="${resolved_kernel_build_dir}"
[[ -f "${KERNEL_BUILD_DIR}/Makefile" ]] ||
    die "Kernel build directory has no Makefile: ${KERNEL_BUILD_DIR}"

sha256_file() {
    sha256sum "$1" | awk '{print $1}'
}

resolved_tgoskits_src_dir=$(cd -- "${TGOSKITS_SRC_DIR}" >/dev/null 2>&1 && pwd -P) ||
    die "TGOSKits checkout not found: ${TGOSKITS_SRC_DIR}"
TGOSKITS_SRC_DIR="${resolved_tgoskits_src_dir}"

WRITEBACK_SRC_DIR="${TGOSKITS_SRC_DIR}/apps/linux/ivshmem/bar2-wb"
WRITEBACK_DRIVER_SRC="${WRITEBACK_SRC_DIR}/ivshmem.c"
WRITEBACK_KBUILD="${WRITEBACK_SRC_DIR}/Kbuild"
[[ -f "${WRITEBACK_DRIVER_SRC}" ]] ||
    die "Write-Back module source not found: ${WRITEBACK_DRIVER_SRC}"
[[ -f "${WRITEBACK_KBUILD}" ]] ||
    die "Write-Back Kbuild not found: ${WRITEBACK_KBUILD}"

if [[ -z "${ARCH}" ]]; then
    ARCH="arm64"
fi
[[ "${ARCH}" == "arm64" ]] ||
    die "Write-Back module supports only ARCH=arm64, got: ${ARCH}"

writeback_driver_sha256=$(sha256_file "${WRITEBACK_DRIVER_SRC}")
writeback_kbuild_sha256=$(sha256_file "${WRITEBACK_KBUILD}")
tgoskits_commit="unversioned"
if git_commit=$(git -C "${TGOSKITS_SRC_DIR}" rev-parse HEAD 2>/dev/null); then
    tgoskits_commit="${git_commit}"
fi

mkdir -p -- "${OUTPUT_DIR}" || die "Cannot create output directory: ${OUTPUT_DIR}"
resolved_output_dir=$(cd -- "${OUTPUT_DIR}" >/dev/null 2>&1 && pwd -P) ||
    die "Cannot resolve output directory: ${OUTPUT_DIR}"
OUTPUT_DIR="${resolved_output_dir}"

WORK_DIR=$(mktemp -d "${TMPDIR:-/tmp}/ivshmem.XXXXXX") ||
    die "Cannot create isolated build directory"
BUILD_SRC_DIR="${WORK_DIR}/src"
mkdir -p -- "${BUILD_SRC_DIR}"

cp -- "${WRITEBACK_DRIVER_SRC}" "${BUILD_SRC_DIR}/ivshmem.c"
cp -- "${WRITEBACK_KBUILD}" "${BUILD_SRC_DIR}/Kbuild"

info "TGOSKITS_SRC_DIR=${TGOSKITS_SRC_DIR}"
info "TGOSKITS_COMMIT=${tgoskits_commit}"
info "WRITEBACK_SRC_DIR=${WRITEBACK_SRC_DIR}"
info "IVSHMEM_C_SHA256=${writeback_driver_sha256}"
info "IVSHMEM_KBUILD_SHA256=${writeback_kbuild_sha256}"
info "KERNEL_BUILD_DIR=${KERNEL_BUILD_DIR}"
info "ARCH=${ARCH}"
info "CROSS_COMPILE=${CROSS_COMPILE:-(kernel default)}"
info "OUTPUT_DIR=${OUTPUT_DIR}"

make_args=(-C "${KERNEL_BUILD_DIR}" M="${BUILD_SRC_DIR}" "ARCH=${ARCH}")
[[ -z "${CROSS_COMPILE}" ]] || make_args+=("CROSS_COMPILE=${CROSS_COMPILE}")
make_args+=(modules)

info "Building independent ivshmem.ko (AArch64 Write-Back)"
build_make "${make_args[@]}"

BUILT_MODULE="${BUILD_SRC_DIR}/ivshmem.ko"
[[ -f "${BUILT_MODULE}" && -s "${BUILT_MODULE}" && ! -L "${BUILT_MODULE}" ]] ||
    die "Kbuild did not produce a complete ivshmem.ko: ${BUILT_MODULE}"

module_sha256=$(sha256_file "${BUILT_MODULE}")
PUBLISH_TEMP=$(mktemp "${OUTPUT_DIR}/.ivshmem.ko.publish.XXXXXX") ||
    die "Cannot create a temporary publication file in ${OUTPUT_DIR}"
cp -- "${BUILT_MODULE}" "${PUBLISH_TEMP}"
chmod 0644 "${PUBLISH_TEMP}"
published_sha256=$(sha256_file "${PUBLISH_TEMP}")
[[ "${published_sha256}" == "${module_sha256}" ]] ||
    die "Published copy checksum does not match the built module"

TARGET_MODULE="${OUTPUT_DIR}/ivshmem.ko"
mv -f -- "${PUBLISH_TEMP}" "${TARGET_MODULE}"
PUBLISH_TEMP=""

success "Published ${TARGET_MODULE}"
info "MODULE_SHA256=${module_sha256}"
