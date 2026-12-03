#!/usr/bin/env bash

set -euo pipefail

SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" >/dev/null 2>&1 && pwd -P)
TGOSIMAGES_ROOT=$(cd "${SCRIPT_DIR}/../.." && pwd -P)
source "${TGOSIMAGES_ROOT}/scripts/lib/build-paths.sh"
build_paths_init "$TGOSIMAGES_ROOT"

source "${TGOSIMAGES_ROOT}/scripts/lib/utils.sh"

AXVISOR_TOOLS_REPOSITORY="https://github.com/arceos-hypervisor/axvisor-tools.git"
AXVISOR_TOOLS_COMMIT="f8233ca9fb5bc915d7d19976073d651b1d792bee"
UIO_IVSHMEM_C_SHA256="e527407f3b9bf1a9d0377cd002bf3f1e5c48b02a9eee7ab606acba09b19d2d7e"
AXVISOR_IVSHMEM_H_SHA256="e375753400341780d74f81d0e59b2027e21562df738c60e3ebd84f4a86f6cb6c"

DRIVER_SRC_DIR="${AXVISOR_TOOLS_SRC_DIR:-}"
TGOSKITS_SRC_DIR=""
KERNEL_BUILD_DIR="${KDIR:-}"
OUTPUT_DIR="${IVSHMEM_OUTPUT_DIR:-}"
ARCH="${ARCH:-}"
CROSS_COMPILE="${CROSS_COMPILE:-}"

WORK_DIR=""
PUBLISH_TEMP=""
BUILD_MODE=""
MODULE_FILENAME=""

usage() {
    cat <<'EOF'
Build one independent AxVisor IVSHMEM Linux kernel module from an explicit
source mode.

Usage:
  scripts/apps/ivshmem-linux-module.sh \
      {--driver-src-dir <axvisor-tools-checkout> |
       --tgoskits-src-dir <tgoskits-checkout>} \
      --kernel-build-dir <linux-kdir> \
      --output-dir <directory> [options]

Source mode (choose exactly one):
  --driver-src-dir <path>    Legacy NC mode: axvisor-tools checkout at the
                             pinned upstream commit;
                             AXVISOR_TOOLS_SRC_DIR is also accepted
  --tgoskits-src-dir <path>  Write-Back mode: exact local TGOSKits checkout;
                             reads only apps/linux/ivshmem/bar2-wb/
                             ivshmem.c and Kbuild

Required paths:
  --kernel-build-dir <path>  Prepared Linux build tree or installed headers
                             matching the target kernel; KDIR is also accepted
  --output-dir <path>        Directory for the one output module;
                             IVSHMEM_OUTPUT_DIR is also accepted

Optional variables and overrides:
  --arch <arch>              Kernel ARCH value (default: ARCH environment)
                             Write-Back defaults to arm64 and accepts only arm64
  --cross-compile <prefix>   Kernel CROSS_COMPILE value
                             (default: CROSS_COMPILE environment)
  -h, --help                 Show this help

The script never fetches source or inspects the host's default kernel. It reads
the two files selected by the source mode, builds only that mode's module in an
isolated temporary directory, and atomically publishes that one local module:
uio_ivshmem.ko for legacy NC, or ivshmem.ko for Write-Back.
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
        --driver-src-dir)
            [[ $# -ge 2 ]] || die "--driver-src-dir needs a path"
            DRIVER_SRC_DIR="$2"
            shift 2
            ;;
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

if [[ -n "${DRIVER_SRC_DIR}" && -n "${TGOSKITS_SRC_DIR}" ]]; then
    die "--driver-src-dir and --tgoskits-src-dir are mutually exclusive"
elif [[ -n "${TGOSKITS_SRC_DIR}" ]]; then
    BUILD_MODE="writeback"
elif [[ -n "${DRIVER_SRC_DIR}" ]]; then
    BUILD_MODE="legacy-nc"
else
    die "--driver-src-dir/AXVISOR_TOOLS_SRC_DIR or --tgoskits-src-dir is required"
fi
[[ -n "${KERNEL_BUILD_DIR}" ]] ||
    die "--kernel-build-dir or KDIR is required"
[[ -n "${OUTPUT_DIR}" ]] ||
    die "--output-dir or IVSHMEM_OUTPUT_DIR is required"

KERNEL_BUILD_DIR=$(cd -- "${KERNEL_BUILD_DIR}" >/dev/null 2>&1 && pwd -P) ||
    die "Linux kernel build directory not found: ${KERNEL_BUILD_DIR}"
[[ -f "${KERNEL_BUILD_DIR}/Makefile" ]] ||
    die "Kernel build directory has no Makefile: ${KERNEL_BUILD_DIR}"

sha256_file() {
    sha256sum "$1" | awk '{print $1}'
}

if [[ "${BUILD_MODE}" == "legacy-nc" ]]; then
    DRIVER_SRC_DIR=$(cd -- "${DRIVER_SRC_DIR}" >/dev/null 2>&1 && pwd -P) ||
        die "axvisor-tools checkout not found: ${DRIVER_SRC_DIR}"

    UIO_DRIVER_SRC="${DRIVER_SRC_DIR}/uio_ivshmem/uio_ivshmem.c"
    UIO_DRIVER_HEADER="${DRIVER_SRC_DIR}/uio_ivshmem/axvisor_ivshmem.h"
    [[ -f "${UIO_DRIVER_SRC}" ]] ||
        die "Pinned uio_ivshmem source not found: ${UIO_DRIVER_SRC}"
    [[ -f "${UIO_DRIVER_HEADER}" ]] ||
        die "Pinned uio_ivshmem header not found: ${UIO_DRIVER_HEADER}"

    actual_c_sha256=$(sha256_file "${UIO_DRIVER_SRC}")
    actual_header_sha256=$(sha256_file "${UIO_DRIVER_HEADER}")
    [[ "${actual_c_sha256}" == "${UIO_IVSHMEM_C_SHA256}" ]] ||
        die "uio_ivshmem.c does not match axvisor-tools ${AXVISOR_TOOLS_COMMIT}"
    [[ "${actual_header_sha256}" == "${AXVISOR_IVSHMEM_H_SHA256}" ]] ||
        die "axvisor_ivshmem.h does not match axvisor-tools ${AXVISOR_TOOLS_COMMIT}"

    source_commit="unversioned"
    if git_commit=$(git -C "${DRIVER_SRC_DIR}" rev-parse HEAD 2>/dev/null); then
        source_commit="${git_commit}"
        [[ "${source_commit}" == "${AXVISOR_TOOLS_COMMIT}" ]] ||
            die "axvisor-tools HEAD is ${source_commit}, expected ${AXVISOR_TOOLS_COMMIT}"
    else
        warn "axvisor-tools checkout has no readable Git HEAD; using exact source hashes"
    fi

    MODULE_FILENAME="uio_ivshmem.ko"
else
    TGOSKITS_SRC_DIR=$(cd -- "${TGOSKITS_SRC_DIR}" >/dev/null 2>&1 && pwd -P) ||
        die "TGOSKits checkout not found: ${TGOSKITS_SRC_DIR}"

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
        die "Write-Back mode supports only ARCH=arm64, got: ${ARCH}"

    writeback_driver_sha256=$(sha256_file "${WRITEBACK_DRIVER_SRC}")
    writeback_kbuild_sha256=$(sha256_file "${WRITEBACK_KBUILD}")
    tgoskits_commit="unversioned"
    if git_commit=$(git -C "${TGOSKITS_SRC_DIR}" rev-parse HEAD 2>/dev/null); then
        tgoskits_commit="${git_commit}"
    fi

    MODULE_FILENAME="ivshmem.ko"
fi

mkdir -p -- "${OUTPUT_DIR}" || die "Cannot create output directory: ${OUTPUT_DIR}"
OUTPUT_DIR=$(cd -- "${OUTPUT_DIR}" >/dev/null 2>&1 && pwd -P) ||
    die "Cannot resolve output directory: ${OUTPUT_DIR}"

if [[ "${BUILD_MODE}" == "legacy-nc" ]]; then
    work_prefix="uio-ivshmem"
else
    work_prefix="ivshmem"
fi
WORK_DIR=$(mktemp -d "${TMPDIR:-/tmp}/${work_prefix}.XXXXXX") ||
    die "Cannot create isolated build directory"
BUILD_SRC_DIR="${WORK_DIR}/src"
mkdir -p -- "${BUILD_SRC_DIR}"

if [[ "${BUILD_MODE}" == "legacy-nc" ]]; then
    # Rename the copied core object to avoid colliding with the module target name.
    cp -- "${UIO_DRIVER_SRC}" "${BUILD_SRC_DIR}/ivshmem_uio_core.c"
    cp -- "${UIO_DRIVER_HEADER}" "${BUILD_SRC_DIR}/axvisor_ivshmem.h"

    cat >"${BUILD_SRC_DIR}/uio_ivshmem_module.c" <<'EOF'
#include <linux/init.h>
#include <linux/module.h>

#include "axvisor_ivshmem.h"

static int __init uio_ivshmem_module_init(void)
{
	return axvisor_ivshmem_register();
}

static void __exit uio_ivshmem_module_exit(void)
{
	axvisor_ivshmem_unregister();
}

module_init(uio_ivshmem_module_init);
module_exit(uio_ivshmem_module_exit);

MODULE_LICENSE("GPL");
MODULE_DESCRIPTION("AxVisor IVSHMEM PCI/UIO driver");
EOF

    cat >"${BUILD_SRC_DIR}/Kbuild" <<'EOF'
obj-m := uio_ivshmem.o
uio_ivshmem-objs := ivshmem_uio_core.o uio_ivshmem_module.o
ccflags-y += -I$(src)
EOF
else
    cp -- "${WRITEBACK_DRIVER_SRC}" "${BUILD_SRC_DIR}/ivshmem.c"
    cp -- "${WRITEBACK_KBUILD}" "${BUILD_SRC_DIR}/Kbuild"
fi

if [[ "${BUILD_MODE}" == "legacy-nc" ]]; then
    info "AXVISOR_TOOLS_REPOSITORY=${AXVISOR_TOOLS_REPOSITORY}"
    info "AXVISOR_TOOLS_COMMIT=${source_commit}"
    info "DRIVER_SRC_DIR=${DRIVER_SRC_DIR}"
else
    info "TGOSKITS_SRC_DIR=${TGOSKITS_SRC_DIR}"
    info "TGOSKITS_COMMIT=${tgoskits_commit}"
    info "WRITEBACK_SRC_DIR=${WRITEBACK_SRC_DIR}"
    info "IVSHMEM_C_SHA256=${writeback_driver_sha256}"
    info "IVSHMEM_KBUILD_SHA256=${writeback_kbuild_sha256}"
fi
info "KERNEL_BUILD_DIR=${KERNEL_BUILD_DIR}"
info "ARCH=${ARCH:-(kernel default)}"
info "CROSS_COMPILE=${CROSS_COMPILE:-(kernel default)}"
info "OUTPUT_DIR=${OUTPUT_DIR}"

make_args=(-C "${KERNEL_BUILD_DIR}" M="${BUILD_SRC_DIR}")
[[ -z "${ARCH}" ]] || make_args+=("ARCH=${ARCH}")
[[ -z "${CROSS_COMPILE}" ]] || make_args+=("CROSS_COMPILE=${CROSS_COMPILE}")
make_args+=(modules)

if [[ "${BUILD_MODE}" == "legacy-nc" ]]; then
    info "Building independent uio_ivshmem.ko (no IVC or axvisor.ko)"
else
    info "Building independent ivshmem.ko (AArch64 Write-Back; no IVC or axvisor.ko)"
fi
build_make "${make_args[@]}"

BUILT_MODULE="${BUILD_SRC_DIR}/${MODULE_FILENAME}"
[[ -f "${BUILT_MODULE}" && -s "${BUILT_MODULE}" && ! -L "${BUILT_MODULE}" ]] ||
    die "Kbuild did not produce a complete ${MODULE_FILENAME}: ${BUILT_MODULE}"
[[ ! -e "${BUILD_SRC_DIR}/axvisor.ko" ]] ||
    die "Unexpected axvisor.ko was produced by the isolated build"

module_sha256=$(sha256_file "${BUILT_MODULE}")
PUBLISH_TEMP=$(mktemp "${OUTPUT_DIR}/.${MODULE_FILENAME}.publish.XXXXXX") ||
    die "Cannot create a temporary publication file in ${OUTPUT_DIR}"
cp -- "${BUILT_MODULE}" "${PUBLISH_TEMP}"
chmod 0644 "${PUBLISH_TEMP}"
published_sha256=$(sha256_file "${PUBLISH_TEMP}")
[[ "${published_sha256}" == "${module_sha256}" ]] ||
    die "Published copy checksum does not match the built module"

TARGET_MODULE="${OUTPUT_DIR}/${MODULE_FILENAME}"
mv -f -- "${PUBLISH_TEMP}" "${TARGET_MODULE}"
PUBLISH_TEMP=""

success "Published ${TARGET_MODULE}"
info "MODULE_SHA256=${module_sha256}"
