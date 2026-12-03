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
BUILD_MODE="writeback"
WORK_DIR=""
PUBLISH_TEMP=""

usage() {
    cat <<'EOF'
Build one IVSHMEM Linux kernel module from a local TGOSKits checkout.

Usage:
  scripts/apps/ivshmem-linux-module.sh \
      --tgoskits-src-dir <tgoskits-checkout> \
      --kernel-build-dir <linux-kdir> \
      --output-dir <directory> [options]

Required paths:
  --tgoskits-src-dir <path>  Local TGOSKits checkout containing the module sources
  --kernel-build-dir <path>  Prepared build tree or installed headers matching
                             the target Linux kernel (or KDIR)
  --output-dir <path>        Directory for the selected module (or IVSHMEM_OUTPUT_DIR)

Options:
  --mode <uio|writeback>      uio builds uio_ivshmem.ko for the NC IRQ profile;
                             writeback builds ivshmem.ko for the WB profile (default)
  --arch <arch>              Kernel ARCH value (default: ARCH environment)
                             Write-Back defaults to arm64 and accepts only arm64
  --cross-compile <prefix>   Kernel CROSS_COMPILE value
                             (default: CROSS_COMPILE environment)
  -h, --help                 Show this help

The script uses the selected module's Kbuild in an isolated directory and
atomically publishes the resulting module. The checkout stays read-only.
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
        --mode)
            [[ $# -ge 2 ]] || die "--mode needs uio or writeback"
            BUILD_MODE="$2"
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

case "${BUILD_MODE}" in
    uio)
        module_subdir=uio
        MODULE_FILENAME=uio_ivshmem.ko
        ;;
    writeback)
        module_subdir=bar2-wb
        MODULE_FILENAME=ivshmem.ko
        ARCH="${ARCH:-arm64}"
        [[ "${ARCH}" == arm64 ]] ||
            die "Write-Back mode supports only ARCH=arm64, got: ${ARCH}"
        ;;
    *)
        die "Unknown module mode: ${BUILD_MODE}; expected uio or writeback"
        ;;
esac
[[ -n "${TGOSKITS_SRC_DIR}" ]] || die "--tgoskits-src-dir is required"
[[ -n "${KERNEL_BUILD_DIR}" ]] || die "--kernel-build-dir or KDIR is required"
[[ -n "${OUTPUT_DIR}" ]] || die "--output-dir or IVSHMEM_OUTPUT_DIR is required"

TGOSKITS_SRC_DIR=$(cd -- "${TGOSKITS_SRC_DIR}" >/dev/null 2>&1 && pwd -P) ||
    die "TGOSKits checkout not found: ${TGOSKITS_SRC_DIR}"
MODULE_SRC_DIR="${TGOSKITS_SRC_DIR}/apps/linux/ivshmem/${module_subdir}"
[[ -f "${MODULE_SRC_DIR}/Kbuild" ]] || die "Module Kbuild not found: ${MODULE_SRC_DIR}/Kbuild"
shopt -s nullglob
module_sources=("${MODULE_SRC_DIR}"/*.c)
module_headers=("${MODULE_SRC_DIR}"/*.h)
shopt -u nullglob
(( ${#module_sources[@]} > 0 )) || die "No module C sources found: ${MODULE_SRC_DIR}"

KERNEL_BUILD_DIR=$(cd -- "${KERNEL_BUILD_DIR}" >/dev/null 2>&1 && pwd -P) ||
    die "Linux kernel build directory not found: ${KERNEL_BUILD_DIR}"
[[ -f "${KERNEL_BUILD_DIR}/Makefile" ]] ||
    die "Kernel build directory has no Makefile: ${KERNEL_BUILD_DIR}"
mkdir -p -- "${OUTPUT_DIR}" || die "Cannot create output directory: ${OUTPUT_DIR}"
OUTPUT_DIR=$(cd -- "${OUTPUT_DIR}" >/dev/null 2>&1 && pwd -P) ||
    die "Cannot resolve output directory: ${OUTPUT_DIR}"

WORK_DIR=$(mktemp -d "${TMPDIR:-/tmp}/${MODULE_FILENAME%.ko}.XXXXXX") ||
    die "Cannot create isolated build directory"
cp -- "${MODULE_SRC_DIR}/Kbuild" "${module_sources[@]}" "${module_headers[@]}" "${WORK_DIR}/"

info "TGOSKITS_SRC_DIR=${TGOSKITS_SRC_DIR}"
if [[ -e "${TGOSKITS_SRC_DIR}/.git" ]]; then
    info "TGOSKITS_COMMIT=$(git -C "${TGOSKITS_SRC_DIR}" rev-parse HEAD)"
fi
info "MODULE_SRC_DIR=${MODULE_SRC_DIR}"
info "KERNEL_BUILD_DIR=${KERNEL_BUILD_DIR}"
info "ARCH=${ARCH:-(kernel default)}"
info "CROSS_COMPILE=${CROSS_COMPILE:-(kernel default)}"
info "OUTPUT_DIR=${OUTPUT_DIR}"
(
    cd -- "${WORK_DIR}"
    shopt -s nullglob
    sha256sum -- Kbuild ./*.c ./*.h
)

make_args=(-C "${KERNEL_BUILD_DIR}" M="${WORK_DIR}")
[[ -z "${ARCH}" ]] || make_args+=("ARCH=${ARCH}")
[[ -z "${CROSS_COMPILE}" ]] || make_args+=("CROSS_COMPILE=${CROSS_COMPILE}")
make_args+=(modules)

info "Building ${MODULE_FILENAME} (mode=${BUILD_MODE})"
build_make "${make_args[@]}"

BUILT_MODULE="${WORK_DIR}/${MODULE_FILENAME}"
[[ -f "${BUILT_MODULE}" && -s "${BUILT_MODULE}" && ! -L "${BUILT_MODULE}" ]] ||
    die "Kbuild did not produce a complete ${MODULE_FILENAME}: ${BUILT_MODULE}"

module_sha256=$(sha256sum -- "${BUILT_MODULE}")
module_sha256=${module_sha256%% *}
PUBLISH_TEMP=$(mktemp "${OUTPUT_DIR}/.${MODULE_FILENAME}.publish.XXXXXX") ||
    die "Cannot create a temporary publication file in ${OUTPUT_DIR}"
install -m 0644 -- "${BUILT_MODULE}" "${PUBLISH_TEMP}"
published_sha256=$(sha256sum -- "${PUBLISH_TEMP}")
[[ "${published_sha256%% *}" == "${module_sha256}" ]] ||
    die "Published copy checksum does not match the built module"

TARGET_MODULE="${OUTPUT_DIR}/${MODULE_FILENAME}"
mv -fT -- "${PUBLISH_TEMP}" "${TARGET_MODULE}"
PUBLISH_TEMP=""

success "Published ${TARGET_MODULE}"
info "MODULE_SHA256=${module_sha256}"
