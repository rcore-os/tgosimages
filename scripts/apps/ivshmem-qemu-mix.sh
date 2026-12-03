#!/usr/bin/env bash

set -euo pipefail

SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" >/dev/null 2>&1 && pwd -P)
TGOSIMAGES_ROOT=$(cd "${SCRIPT_DIR}/../.." && pwd -P)
source "${TGOSIMAGES_ROOT}/scripts/lib/build-paths.sh"
build_paths_init "${TGOSIMAGES_ROOT}"

source "${TGOSIMAGES_ROOT}/scripts/lib/utils.sh"

PARENT_IMAGE=qemu-aarch64
SUITE=ivshmem-mix
CASE_REL=test-suit/axvisor/qemu/aarch64/ivshmem-mix
ZEPHYR_RELEASE_COMMIT=30bef2a126198f73ecc1f8a90590579e03379b18

TGOSKITS_REPO_URL="${TGOSKITS_REPO_URL:-https://github.com/rcore-os/tgoskits.git}"
TGOSKITS_REF_WAS_SET=0
[[ -z "${TGOSKITS_REF+x}" ]] || TGOSKITS_REF_WAS_SET=1
TGOSKITS_REF="${TGOSKITS_REF:-dev}"
TGOSKITS_SRC_DIR_WAS_SET=0
[[ -z "${TGOSKITS_SRC_DIR+x}" ]] || TGOSKITS_SRC_DIR_WAS_SET=1
TGOSKITS_SRC_DIR="${TGOSKITS_SRC_DIR:-}"
TGOSKITS_SOURCE_MODE=""
TGOSKITS_COMMIT=""
TGOSKITS_WORKTREE=""

QEMU_MIX_BUILD_DIR="${BUILD_DIR}/${PARENT_IMAGE}-${SUITE}"
AXBUILD_TARGET_DIR="${AXBUILD_TARGET_DIR:-${QEMU_MIX_BUILD_DIR}/axbuild}"
OUTPUT_DIR="${OUTPUT_DIR:-${TGOSIMAGES_ROOT}/IMAGES/${PARENT_IMAGE}/${SUITE}}"

LINUX_KDIR="${AXVISOR_IVSHMEM_LINUX_KDIR:-}"
LINUX_IMAGE="${AXVISOR_IVSHMEM_LINUX_IMAGE:-}"
LINUX_RELEASE_EXPECTED="${AXVISOR_IVSHMEM_LINUX_RELEASE:-}"
LINUX_CROSS_COMPILE="${AXVISOR_IVSHMEM_LINUX_CROSS_COMPILE:-}"
BUSYBOX="${AXVISOR_IVSHMEM_BUSYBOX:-}"
MUSL_LOADER="${AXVISOR_IVSHMEM_MUSL_LOADER:-}"
MUSL_CC="${AXVISOR_IVSHMEM_MUSL_CC:-}"
MUSL_AR="${AXVISOR_IVSHMEM_MUSL_AR:-}"
ZEPHYR_BASE="${ZEPHYR_BASE:-}"
ZEPHYR_CROSS_COMPILE="${AXVISOR_IVSHMEM_ZEPHYR_CROSS_COMPILE:-}"
READELF="${READELF:-readelf}"

LINUX_RELEASE=""
BUSYBOX_INTERPRETER=""
ZEPHYR_ENTRY=""
ZEPHYR_LOAD=""
ZEPHYR_EXPECTED_LOAD=""
ZEPHYR_EXPECTED_ENTRY=""
ZEPHYR_COMMIT=""
WORK_DIR=""
BACKUP_DIR=""
STAGE_PACKAGE=""

PAYLOAD_FILES=(
    linux/Image
    linux/initramfs.cpio.gz
    starry/starryos.bin
    starry/initramfs.cpio.gz
    zephyr/zephyr.bin
    zephyr/zephyr-runtime.dtb
)

usage() {
    cat <<'EOF'
Build the ivshmem-mix guest assets for the qemu-aarch64 platform image.

Usage:
  scripts/apps/ivshmem-qemu-mix.sh [options]

Options:
  --tgoskits-repo-url <url|path>  TGOSKits repository for managed checkout
  --tgoskits-ref <ref>            Managed ref (default: dev), or require the
                                  explicit checkout to match this ref
  --tgoskits-src <path>           Use this TGOSKits checkout without fetch,
                                  reset, checkout, or patch
  --output-dir <path>             Custom ivshmem-mix release subdirectory in a
                                  qemu-aarch64 image tree
                                  (default: IMAGES/qemu-aarch64/ivshmem-mix)
  -h, --help                      Show this help

Host inputs:
  AXBUILD_TARGET_DIR                    Cargo target directory
  AXVISOR_IVSHMEM_LINUX_KDIR                Matching prepared arm64 Linux KDIR
  AXVISOR_IVSHMEM_LINUX_IMAGE               Image built from that KDIR
  AXVISOR_IVSHMEM_LINUX_RELEASE             KDIR include/config/kernel.release
  AXVISOR_IVSHMEM_LINUX_CROSS_COMPILE       arm64 Linux GCC prefix
  AXVISOR_IVSHMEM_BUSYBOX                   AArch64 BusyBox binary
  AXVISOR_IVSHMEM_MUSL_LOADER               Optional musl loader for dynamic BusyBox
  AXVISOR_IVSHMEM_MUSL_CC                   aarch64-linux-musl-gcc
  AXVISOR_IVSHMEM_MUSL_AR                   aarch64-linux-musl-ar
  ZEPHYR_BASE                           Zephyr 30bef2a126198f73ecc1f8a90590579e03379b18 tree
  AXVISOR_IVSHMEM_ZEPHYR_CROSS_COMPILE      Zephyr GCC prefix

Output:
  <output-dir>/{linux,starry,zephyr}/...
  <output-dir>/metadata.toml

The default tree is an app-owned subtree of the existing qemu-aarch64 platform
image. The existing release packer includes it in qemu-aarch64.tar.xz.
EOF
}

need_arg() {
    [[ $# -ge 2 ]] || die "$1 needs a value"
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --tgoskits-repo-url)
            need_arg "$@"
            TGOSKITS_REPO_URL="$2"
            shift 2
            ;;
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
        --output-dir)
            need_arg "$@"
            OUTPUT_DIR="$2"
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

require_absolute_dir() {
    local label="$1" path="$2"
    [[ "${path}" == /* ]] || die "${label} must be absolute: ${path}"
    [[ -d "${path}" ]] || die "${label} is not a directory: ${path}"
}

require_absolute_file() {
    local label="$1" path="$2"
    [[ "${path}" == /* ]] || die "${label} must be absolute: ${path}"
    [[ -s "${path}" ]] || die "${label} is missing or empty: ${path}"
}

require_absolute_executable() {
    local label="$1" path="$2"
    [[ "${path}" == /* ]] || die "${label} must be absolute: ${path}"
    [[ -x "${path}" ]] || die "${label} is not executable: ${path}"
}

resolve_prefix_gcc() {
    local label="$1" prefix="$2" gcc
    if [[ "${prefix}" == */* ]]; then
        gcc="${prefix}gcc"
    else
        gcc=$(command -v "${prefix}gcc" 2>/dev/null || true)
    fi
    [[ -n "${gcc}" && -x "${gcc}" ]] ||
        die "${label} does not resolve to GCC: ${prefix}"
    printf '%s\n' "${gcc}"
}

resolve_source() {
    local source_top actual_commit expected_commit source_status

    if [[ ${TGOSKITS_SRC_DIR_WAS_SET} -eq 1 ]]; then
        source_top=$(git -C "${TGOSKITS_SRC_DIR}" rev-parse --show-toplevel 2>/dev/null) ||
            die "Explicit TGOSKits source is not a Git checkout: ${TGOSKITS_SRC_DIR}"
        TGOSKITS_SRC_DIR=$(cd "${source_top}" && pwd -P)
        TGOSKITS_SOURCE_MODE=local
        if [[ ${TGOSKITS_REF_WAS_SET} -eq 1 ]]; then
            actual_commit=$(git -C "${TGOSKITS_SRC_DIR}" rev-parse HEAD)
            expected_commit=$(git -C "${TGOSKITS_SRC_DIR}" rev-parse --verify \
                "${TGOSKITS_REF}^{commit}" 2>/dev/null) ||
                die "TGOSKits ref is not available in the explicit checkout: ${TGOSKITS_REF}"
            [[ "${actual_commit}" == "${expected_commit}" ]] ||
                die "Explicit TGOSKits HEAD ${actual_commit} does not match ${TGOSKITS_REF} (${expected_commit})"
        else
            TGOSKITS_REF=local
        fi
    else
        [[ -n "${TGOSKITS_REF}" ]] || die "TGOSKits ref must not be empty"
        [[ -n "${TGOSKITS_REPO_URL}" ]] || die "TGOSKits repository must not be empty"
        TGOSKITS_SOURCE_MODE=managed
        mkdir -p "${QEMU_MIX_BUILD_DIR}"
        TGOSKITS_SRC_DIR="${QEMU_MIX_BUILD_DIR}/tgoskits"
        if [[ -d "${TGOSKITS_REPO_URL}" ]]; then
            TGOSKITS_REPO_URL=$(realpath -- "${TGOSKITS_REPO_URL}")
        fi
        clone_repository "${TGOSKITS_REPO_URL}" "${TGOSKITS_SRC_DIR}"
        if git -C "${TGOSKITS_SRC_DIR}" remote get-url origin >/dev/null 2>&1; then
            git -C "${TGOSKITS_SRC_DIR}" remote set-url origin "${TGOSKITS_REPO_URL}"
        else
            git -C "${TGOSKITS_SRC_DIR}" remote add origin "${TGOSKITS_REPO_URL}"
        fi
        prepare_patched_source "${TGOSKITS_SRC_DIR}" "${TGOSKITS_REF}" \
            /nonexistent-tgos-patches
    fi

    TGOSKITS_SRC_DIR=$(cd "${TGOSKITS_SRC_DIR}" && pwd -P)
    TGOSKITS_COMMIT=$(git -C "${TGOSKITS_SRC_DIR}" rev-parse HEAD)
    if [[ ${TGOSKITS_REF} =~ ^[[:xdigit:]]{40}$ && ${TGOSKITS_COMMIT} != "${TGOSKITS_REF,,}" ]]; then
        die "TGOSKits HEAD ${TGOSKITS_COMMIT} does not match ${TGOSKITS_REF}"
    fi
    source_status=$(git -C "${TGOSKITS_SRC_DIR}" status --short --untracked-files=normal -- \
        . ':(exclude).patch_stamps') || return 1
    if [[ -n "${source_status}" ]]; then
        if [[ ${TGOSKITS_REF} =~ ^[[:xdigit:]]{40}$ ]]; then
            die "A fixed TGOSKits commit requires a clean checkout: ${TGOSKITS_SRC_DIR}"
        fi
        TGOSKITS_WORKTREE=dirty
        warn "Building the exact dirty TGOSKits checkout at ${TGOSKITS_SRC_DIR}"
    else
        TGOSKITS_WORKTREE=clean
    fi
}

validate_host_inputs() {
    local command_name

    require_absolute_dir AXVISOR_IVSHMEM_LINUX_KDIR "${LINUX_KDIR}"
    require_absolute_file AXVISOR_IVSHMEM_LINUX_IMAGE "${LINUX_IMAGE}"
    require_absolute_file AXVISOR_IVSHMEM_BUSYBOX "${BUSYBOX}"
    require_absolute_executable AXVISOR_IVSHMEM_MUSL_CC "${MUSL_CC}"
    require_absolute_executable AXVISOR_IVSHMEM_MUSL_AR "${MUSL_AR}"
    require_absolute_dir ZEPHYR_BASE "${ZEPHYR_BASE}"
    [[ -n "${LINUX_RELEASE_EXPECTED}" ]] ||
        die "AXVISOR_IVSHMEM_LINUX_RELEASE must not be empty"
    [[ -n "${LINUX_CROSS_COMPILE}" ]] ||
        die "AXVISOR_IVSHMEM_LINUX_CROSS_COMPILE must not be empty"
    [[ -n "${ZEPHYR_CROSS_COMPILE}" ]] ||
        die "AXVISOR_IVSHMEM_ZEPHYR_CROSS_COMPILE must not be empty"
    [[ "${AXBUILD_TARGET_DIR}" == /* ]] ||
        die "AXBUILD_TARGET_DIR must be absolute: ${AXBUILD_TARGET_DIR}"

    resolve_prefix_gcc AXVISOR_IVSHMEM_LINUX_CROSS_COMPILE \
        "${LINUX_CROSS_COMPILE}" >/dev/null
    resolve_prefix_gcc AXVISOR_IVSHMEM_ZEPHYR_CROSS_COMPILE \
        "${ZEPHYR_CROSS_COMPILE}" >/dev/null

    for command_name in awk basename cargo cat cmp cp dirname dtc fdtget fdtput find \
        git grep head install ln make mkdir mktemp mv od python3 readelf realpath rm \
        rmdir sed sha256sum tar tr wc west; do
        command -v "${command_name}" >/dev/null 2>&1 ||
            die "Required command not found: ${command_name}"
    done

    for path in \
        "${LINUX_KDIR}/.config" \
        "${LINUX_KDIR}/Module.symvers" \
        "${LINUX_KDIR}/include/config/kernel.release" \
        "${LINUX_KDIR}/arch/arm64/boot/Image"; do
        [[ -s "${path}" ]] || die "Required Linux KDIR input missing: ${path}"
    done

    LINUX_RELEASE=$(sed -n '1p' "${LINUX_KDIR}/include/config/kernel.release")
    [[ -n "${LINUX_RELEASE}" ]] || die "Linux KDIR has an empty kernel release"
    [[ "${LINUX_RELEASE}" == "${LINUX_RELEASE_EXPECTED}" ]] ||
        die "Linux release mismatch: KDIR=${LINUX_RELEASE} AXVISOR_IVSHMEM_LINUX_RELEASE=${LINUX_RELEASE_EXPECTED}"
    cmp -s "${LINUX_IMAGE}" "${LINUX_KDIR}/arch/arm64/boot/Image" ||
        die "AXVISOR_IVSHMEM_LINUX_IMAGE does not match ${LINUX_KDIR}/arch/arm64/boot/Image"

    for symbol in \
        CONFIG_ARM64=y \
        CONFIG_MODULES=y \
        CONFIG_PCI=y \
        CONFIG_PCI_HOST_GENERIC=y \
        CONFIG_PCI_MSI=y \
        CONFIG_DEVTMPFS=y; do
        grep -qx "${symbol}" "${LINUX_KDIR}/.config" ||
            die "Linux KDIR is missing required config ${symbol}"
    done

    "${READELF}" -h "${BUSYBOX}" | grep -q 'Machine:.*AArch64' ||
        die "AXVISOR_IVSHMEM_BUSYBOX is not an AArch64 ELF"
    BUSYBOX_INTERPRETER=$("${READELF}" -W -l "${BUSYBOX}" 2>/dev/null |
        sed -n 's/.*Requesting program interpreter: \(.*\)]/\1/p' | sed -n '1p')
    if [[ -n "${BUSYBOX_INTERPRETER}" ]]; then
        [[ -n "${MUSL_LOADER}" ]] ||
            die "Dynamic BusyBox requires AXVISOR_IVSHMEM_MUSL_LOADER"
        require_absolute_file AXVISOR_IVSHMEM_MUSL_LOADER "${MUSL_LOADER}"
        [[ "${BUSYBOX_INTERPRETER}" == /lib/ld-musl-aarch64.so.1 ]] ||
            die "Unsupported BusyBox interpreter: ${BUSYBOX_INTERPRETER}"
    fi

    if [[ -d "${ZEPHYR_BASE}/.west" ]]; then
        WEST_WORKSPACE="${ZEPHYR_BASE}"
    elif [[ -d "$(dirname "${ZEPHYR_BASE}")/.west" ]]; then
        WEST_WORKSPACE=$(dirname "${ZEPHYR_BASE}")
    else
        die "ZEPHYR_BASE is not inside a west workspace: ${ZEPHYR_BASE}"
    fi
    [[ -s "${ZEPHYR_BASE}/VERSION" ]] ||
        die "ZEPHYR_BASE has no VERSION file: ${ZEPHYR_BASE}"
    ZEPHYR_COMMIT=$(git -C "${ZEPHYR_BASE}" rev-parse --verify HEAD 2>/dev/null) ||
        die "ZEPHYR_BASE is not a readable Zephyr Git checkout: ${ZEPHYR_BASE}"
    [[ "${ZEPHYR_COMMIT}" == "${ZEPHYR_RELEASE_COMMIT}" ]] ||
        die "Zephyr HEAD ${ZEPHYR_COMMIT} does not match required pin ${ZEPHYR_RELEASE_COMMIT}: ${ZEPHYR_BASE}"
    [[ -z "$(git -C "${ZEPHYR_BASE}" status --short --untracked-files=normal)" ]] ||
        die "Zephyr worktree must be clean for provenance: ${ZEPHYR_BASE}"
}

read_zephyr_boot_config() {
    local addresses
    addresses=$(python3 - "$1" <<'PY'
import sys
import tomllib

path = sys.argv[1]
with open(path, "rb") as config:
    kernel = tomllib.load(config)["kernel"]
addresses = []
for key in ("kernel_load_addr", "entry_point"):
    address = kernel[key]
    if type(address) is not int or not 0 < address < 2**64 or address % 4 != 0:
        raise SystemExit(f"{path}: kernel.{key} must be a positive, aligned 64-bit address")
    addresses.append(hex(address))
print(*addresses)
PY
    ) || die "Cannot read Zephyr boot addresses from $1 (requires Python 3.11 or newer)"
    read -r ZEPHYR_EXPECTED_LOAD ZEPHYR_EXPECTED_ENTRY <<< "${addresses}"
}

validate_tgoskits_inputs() {
    local required
    CASE_DIR="${TGOSKITS_SRC_DIR}/${CASE_REL}"
    CLIENT_DIR="${CASE_DIR}/client"
    read_zephyr_boot_config "${CASE_DIR}/configs/peer-1-zephyr.toml"

    for required in \
        "${CLIENT_DIR}/pairwise.c" \
        "${CLIENT_DIR}/CMakeLists.txt" \
        "${CLIENT_DIR}/prj.conf" \
        "${CASE_DIR}/guest-build.toml" \
        "${CASE_DIR}/linux-init.sh" \
        "${CASE_DIR}/zephyr/qemu_cortex_a53_axvisor.overlay" \
        "${CASE_DIR}/zephyr/qemu_cortex_a53_axvisor.conf" \
        "${TGOSKITS_SRC_DIR}/apps/common/ivshmem/include/ivshmem.h" \
        "${TGOSKITS_SRC_DIR}/apps/starry/ivshmem/src/starry_ivshmem.c" \
        "${TGOSKITS_SRC_DIR}/apps/linux/ivshmem/bar2-wb/Kbuild" \
        "${TGOSKITS_SRC_DIR}/apps/linux/ivshmem/bar2-wb/ivshmem.c" \
        "${TGOSKITS_SRC_DIR}/apps/linux/ivshmem/message-peer/Cargo.toml" \
        "${TGOSKITS_SRC_DIR}/apps/zephyr/ivshmem/zephyr/module.yml"; do
        [[ -s "${required}" ]] || die "Required TGOSKits input missing: ${required}"
    done
    [[ -d "${TGOSKITS_SRC_DIR}/apps/zephyr/ivshmem/samples/common" ]] ||
        die "Required TGOSKits Zephyr sample include directory is missing"
}

resolve_output_dir() {
    local raw_output="${OUTPUT_DIR}" source_path

    [[ ! -L "${raw_output}" ]] ||
        die "Output directory must not be a symlink: ${raw_output}"
    OUTPUT_DIR=$(realpath -m "${raw_output}")
    [[ "${OUTPUT_DIR}" != / ]] || die "Output directory must not be /"

    for source_path in "${TGOSKITS_SRC_DIR}" "${QEMU_MIX_BUILD_DIR}"; do
        [[ "${OUTPUT_DIR}" != "${source_path}" &&
            "${OUTPUT_DIR}" != "${source_path}/"* ]] ||
            die "Output directory must not be inside ${source_path}: ${OUTPUT_DIR}"
    done
    if [[ "${OUTPUT_DIR}" == "${TGOSIMAGES_ROOT}/"* &&
        "${OUTPUT_DIR}" != "${TGOSIMAGES_ROOT}/IMAGES/"* &&
        "${OUTPUT_DIR}" != "${BUILD_DIR}/"* ]]; then
        die "Output inside the workspace must be under IMAGES or build: ${OUTPUT_DIR}"
    fi
}

prepare_work_dir() {
    mkdir -p "${QEMU_MIX_BUILD_DIR}" "$(dirname "${OUTPUT_DIR}")"
    WORK_DIR=$(mktemp -d "${QEMU_MIX_BUILD_DIR}/work.XXXXXX")
    mkdir -p "${WORK_DIR}/linux" "${WORK_DIR}/starry" "${WORK_DIR}/zephyr"
}

build_starry() {
    local starry_kernel="$AXBUILD_TARGET_DIR/aarch64-unknown-none-softfloat/release/starryos.bin"
    local starry_stage="${WORK_DIR}/starry/initramfs"

    (
        cd "${TGOSKITS_SRC_DIR}"
        CARGO_TARGET_DIR="${AXBUILD_TARGET_DIR}" \
            cargo xtask starry build \
                --config "${CASE_REL}/guest-build.toml" \
                --smp 1
    )
    [[ -s "${starry_kernel}" ]] ||
        die "StarryOS build did not produce ${starry_kernel}"

    "${MUSL_CC}" \
        -std=c11 \
        -O2 \
        -Wall \
        -Wextra \
        -Wpedantic \
        -fno-common \
        -D_POSIX_C_SOURCE=200809L \
        -DIVSHMEM_LOCAL_PEER_ID=2 \
        -I"${TGOSKITS_SRC_DIR}/apps/common/ivshmem/include" \
        -I"${TGOSKITS_SRC_DIR}/apps/zephyr/ivshmem/samples/common" \
        -I"${TGOSKITS_SRC_DIR}/apps/starry/ivshmem/src" \
        "${CLIENT_DIR}/pairwise.c" \
        "${TGOSKITS_SRC_DIR}/apps/starry/ivshmem/src/starry_ivshmem.c" \
        -static \
        -no-pie \
        -Wl,--gc-sections \
        -o "${WORK_DIR}/starry/init"

    mkdir -p "${starry_stage}/dev"
    install -m 0755 "${WORK_DIR}/starry/init" "${starry_stage}/init"
    (
        cd "${TGOSKITS_SRC_DIR}"
        CARGO_TARGET_DIR="${AXBUILD_TARGET_DIR}" \
            cargo xtask image pack-initramfs \
                "${starry_stage}" \
                "${WORK_DIR}/starry/initramfs.cpio.gz" \
                --gzip
    )
    [[ -s "${WORK_DIR}/starry/initramfs.cpio.gz" ]] ||
        die "StarryOS initramfs was not created"
}

build_zephyr() {
    local build_dir="${WORK_DIR}/zephyr/build"
    local runtime_dtb="${WORK_DIR}/zephyr/zephyr-runtime.dtb"
    local node property pcie_node_found=0

    mkdir -p "${build_dir}"
    (
        cd "${WEST_WORKSPACE}"
        unset ZEPHYR_SDK_INSTALL_DIR
        ZEPHYR_BASE="${ZEPHYR_BASE}" \
        ZEPHYR_TOOLCHAIN_VARIANT=cross-compile \
        CROSS_COMPILE="${ZEPHYR_CROSS_COMPILE}" \
            west build \
                -p always \
                -b qemu_cortex_a53 \
                -d "${build_dir}" \
                "${CLIENT_DIR}" \
                -- \
                -DDTC_OVERLAY_FILE="${CASE_DIR}/zephyr/qemu_cortex_a53_axvisor.overlay" \
                -DEXTRA_CONF_FILE="${CASE_DIR}/zephyr/qemu_cortex_a53_axvisor.conf"
    )

    for path in \
        "${build_dir}/zephyr/zephyr.elf" \
        "${build_dir}/zephyr/zephyr.bin" \
        "${build_dir}/zephyr/zephyr.dts"; do
        [[ -s "${path}" ]] || die "Missing Zephyr build artifact: ${path}"
    done

    ZEPHYR_ENTRY=$("${READELF}" -h "${build_dir}/zephyr/zephyr.elf" |
        sed -n 's/^ *Entry point address: *//p' | sed -n '1p')
    ZEPHYR_LOAD=$("${READELF}" -W -l "${build_dir}/zephyr/zephyr.elf" |
        awk '$1 == "LOAD" {print $4; exit}')
    local zephyr_vaddr
    zephyr_vaddr=$("${READELF}" -W -l "${build_dir}/zephyr/zephyr.elf" |
        awk '$1 == "LOAD" {print $3; exit}')
    [[ -n "${ZEPHYR_ENTRY}" && -n "${ZEPHYR_LOAD}" && -n "${zephyr_vaddr}" ]] ||
        die "Cannot parse Zephyr ELF entry/load address"
    (( ZEPHYR_LOAD == zephyr_vaddr )) ||
        die "Zephyr first LOAD physical/virtual addresses differ: ${ZEPHYR_LOAD}/${zephyr_vaddr}"

    ZEPHYR_ENTRY=$(printf '0x%x' "$((ZEPHYR_ENTRY))")
    ZEPHYR_LOAD=$(printf '0x%x' "$((ZEPHYR_LOAD))")
    [[ "${ZEPHYR_LOAD}" == "${ZEPHYR_EXPECTED_LOAD}" ]] ||
        die "Zephyr load ${ZEPHYR_LOAD} does not match consumer contract ${ZEPHYR_EXPECTED_LOAD}; synchronized TGOSKits VM config is required"
    [[ "${ZEPHYR_ENTRY}" == "${ZEPHYR_EXPECTED_ENTRY}" ]] ||
        die "Zephyr entry ${ZEPHYR_ENTRY} does not match consumer contract ${ZEPHYR_EXPECTED_ENTRY}; synchronized TGOSKits VM config is required"

    install -m 0644 "${build_dir}/zephyr/zephyr.bin" \
        "${WORK_DIR}/zephyr/zephyr.bin"
    dtc -I dts -O dtb -o "${runtime_dtb}" "${build_dir}/zephyr/zephyr.dts"

    for node in \
        /soc/pcie@4010000000 \
        /soc/pcie@b000000 \
        /pcie@b000000; do
        if fdtget -p "${runtime_dtb}" "${node}" >/dev/null 2>&1; then
            fdtput -r "${runtime_dtb}" "${node}"
            pcie_node_found=1
        fi
    done
    [[ ${pcie_node_found} -eq 1 ]] ||
        die "Zephyr runtime DTB has no expected QEMU PCI node"

    fdtget -p "${runtime_dtb}" /chosen >/dev/null 2>&1 ||
        die "Zephyr runtime DTB has no /chosen node"
    for property in $(fdtget -p "${runtime_dtb}" /chosen); do
        case "${property}" in
            zephyr,*) fdtput -d "${runtime_dtb}" /chosen "${property}" ;;
        esac
    done
    for property in $(fdtget -p "${runtime_dtb}" /chosen); do
        case "${property}" in
            zephyr,*) die "Failed to remove Zephyr chosen property ${property}" ;;
        esac
    done
    fdtput -t s "${runtime_dtb}" /chosen stdout-path "/soc/uart@9000000"

    for node in \
        /soc/interrupt-controller@8000000 \
        /soc/interrupt-controller@8000000/its@8080000 \
        /soc/uart@9000000 \
        /soc/memory@40000000; do
        fdtget -p "${runtime_dtb}" "${node}" >/dev/null 2>&1 ||
            die "Zephyr runtime DTB lacks required QEMU node ${node}"
    done
}

build_linux() {
    local linux_target="${WORK_DIR}/linux-target"
    local module_build="${WORK_DIR}/linux-module"
    local linux_lib="${linux_target}/aarch64-unknown-linux-musl/release/liblinux_ivshmem.a"
    local linux_stage="${WORK_DIR}/linux/initramfs"
    local applet

    mkdir -p "${linux_target}" "${module_build}"
    (
        cd "${TGOSKITS_SRC_DIR}"
        CARGO_TARGET_AARCH64_UNKNOWN_LINUX_MUSL_LINKER="${MUSL_CC}" \
        CC_aarch64_unknown_linux_musl="${MUSL_CC}" \
        AR_aarch64_unknown_linux_musl="${MUSL_AR}" \
        RUSTFLAGS="-C target-feature=+crt-static" \
            cargo build \
                --release \
                --package linux-ivshmem-subscriber \
                --lib \
                --target aarch64-unknown-linux-musl \
                --target-dir "${linux_target}"
    )
    [[ -s "${linux_lib}" ]] ||
        die "Missing matching Linux C ABI static library: ${linux_lib}"

    "${MUSL_CC}" \
        -std=c11 \
        -O2 \
        -Wall \
        -Wextra \
        -Wpedantic \
        -fno-common \
        -D_POSIX_C_SOURCE=200809L \
        -DIVSHMEM_LOCAL_PEER_ID=3 \
        -I"${TGOSKITS_SRC_DIR}/apps/common/ivshmem/include" \
        "${CLIENT_DIR}/pairwise.c" \
        "${linux_lib}" \
        -static \
        -no-pie \
        -Wl,--gc-sections \
        -o "${WORK_DIR}/linux/ivshmem-pairwise-linux"

    "${TGOSIMAGES_ROOT}/scripts/apps/ivshmem-linux-module.sh" \
        --tgoskits-src-dir "${TGOSKITS_SRC_DIR}" --mode writeback \
        --kernel-build-dir "${LINUX_KDIR}" --output-dir "${module_build}" \
        --arch arm64 --cross-compile "${LINUX_CROSS_COMPILE}"
    [[ -s "${module_build}/ivshmem.ko" ]] ||
        die "Linux KDIR did not produce a matching ivshmem.ko"

    mkdir -p \
        "${linux_stage}/bin" \
        "${linux_stage}/dev" \
        "${linux_stage}/etc" \
        "${linux_stage}/lib/modules" \
        "${linux_stage}/proc" \
        "${linux_stage}/root" \
        "${linux_stage}/sys" \
        "${linux_stage}/tmp"
    install -m 0755 "${BUSYBOX}" "${linux_stage}/bin/busybox"
    for applet in \
        ash sh awk cat grep mkdir mktemp mount umount mv rm ln sleep usleep \
        uname dmesg env test; do
        ln -sf busybox "${linux_stage}/bin/${applet}"
    done
    if [[ -n "${BUSYBOX_INTERPRETER}" ]]; then
        install -m 0755 "${MUSL_LOADER}" \
            "${linux_stage}/lib/ld-musl-aarch64.so.1"
    fi
    install -m 0644 "${module_build}/ivshmem.ko" \
        "${linux_stage}/lib/modules/ivshmem.ko"
    install -m 0755 "${WORK_DIR}/linux/ivshmem-pairwise-linux" \
        "${linux_stage}/bin/ivshmem-pairwise-linux"
    install -m 0755 "${CASE_DIR}/linux-init.sh" "${linux_stage}/init"
    printf '%s\n' "${LINUX_RELEASE}" >"${linux_stage}/etc/ivshmem-linux-release"

    (
        cd "${TGOSKITS_SRC_DIR}"
        CARGO_TARGET_DIR="${AXBUILD_TARGET_DIR}" \
            cargo xtask image pack-initramfs \
                "${linux_stage}" \
                "${WORK_DIR}/linux/initramfs.cpio.gz" \
                --gzip
    )
    [[ -s "${WORK_DIR}/linux/initramfs.cpio.gz" ]] ||
        die "Linux initramfs was not created"
}

stage_package() {
    local stage="${WORK_DIR}/package"
    local metadata="${stage}/metadata.toml"

    mkdir -p "${stage}/linux" "${stage}/starry" "${stage}/zephyr"
    install -m 0644 "${LINUX_IMAGE}" "${stage}/linux/Image"
    install -m 0644 "${WORK_DIR}/linux/initramfs.cpio.gz" \
        "${stage}/linux/initramfs.cpio.gz"
    install -m 0644 \
        "${AXBUILD_TARGET_DIR}/aarch64-unknown-none-softfloat/release/starryos.bin" \
        "${stage}/starry/starryos.bin"
    install -m 0644 "${WORK_DIR}/starry/initramfs.cpio.gz" \
        "${stage}/starry/initramfs.cpio.gz"
    install -m 0644 "${WORK_DIR}/zephyr/zephyr.bin" "${stage}/zephyr/zephyr.bin"
    install -m 0644 "${WORK_DIR}/zephyr/zephyr-runtime.dtb" \
        "${stage}/zephyr/zephyr-runtime.dtb"

    cat >"${metadata}" <<EOF
schema_version = 1
image = "${PARENT_IMAGE}"
suite = "${SUITE}"
arch = "aarch64"
tgoskits_commit = "${TGOSKITS_COMMIT}"
tgoskits_worktree = "${TGOSKITS_WORKTREE}"
linux_release = "${LINUX_RELEASE}"
zephyr_commit = "${ZEPHYR_COMMIT}"
zephyr_load = "${ZEPHYR_LOAD}"
zephyr_entry = "${ZEPHYR_ENTRY}"
EOF

    STAGE_PACKAGE="${stage}"
}

package_path_is_expected() {
    local relative="$1" expected
    [[ "${relative}" == metadata.toml ]] && return 0
    for expected in "${PAYLOAD_FILES[@]}"; do
        [[ "${relative}" == "${expected}" ]] && return 0
    done
    return 1
}

output_is_previous_package() {
    local relative directory_count file_count

    [[ -d "${OUTPUT_DIR}" && ! -L "${OUTPUT_DIR}" ]] || return 1
    grep -qx "image = \"${PARENT_IMAGE}\"" "${OUTPUT_DIR}/metadata.toml" 2>/dev/null ||
        return 1
    grep -qx "suite = \"${SUITE}\"" "${OUTPUT_DIR}/metadata.toml" 2>/dev/null ||
        return 1
    for relative in "${PAYLOAD_FILES[@]}" metadata.toml; do
        [[ -s "${OUTPUT_DIR}/${relative}" && ! -L "${OUTPUT_DIR}/${relative}" ]] ||
            return 1
    done
    [[ -z "$(find "${OUTPUT_DIR}" -mindepth 1 ! -type f ! -type d -print -quit)" ]] ||
        return 1
    file_count=$(find "${OUTPUT_DIR}" -type f | wc -l)
    [[ ${file_count} -eq 7 ]] || return 1
    directory_count=$(find "${OUTPUT_DIR}" -mindepth 1 -type d | wc -l)
    [[ ${directory_count} -eq 3 ]] || return 1
    for relative in linux starry zephyr; do
        [[ -d "${OUTPUT_DIR}/${relative}" && ! -L "${OUTPUT_DIR}/${relative}" ]] ||
            return 1
    done
    while IFS= read -r relative; do
        package_path_is_expected "${relative}" || return 1
    done < <(find "${OUTPUT_DIR}" -type f -printf '%P\n')
}

publish_package() {
    local stage="${STAGE_PACKAGE}"

    for relative in "${PAYLOAD_FILES[@]}" metadata.toml; do
        [[ -s "${stage}/${relative}" ]] ||
            die "Staged output missing: ${stage}/${relative}"
    done

    if [[ -e "${OUTPUT_DIR}" ]]; then
        [[ -d "${OUTPUT_DIR}" ]] ||
            die "Existing output is not a directory: ${OUTPUT_DIR}"
        if [[ -z "$(find "${OUTPUT_DIR}" -mindepth 1 -print -quit)" ]]; then
            rmdir "${OUTPUT_DIR}"
        elif output_is_previous_package; then
            BACKUP_DIR="${OUTPUT_DIR}.previous.$$"
            [[ ! -e "${BACKUP_DIR}" ]] ||
                die "Previous-output backup already exists: ${BACKUP_DIR}"
            mv "${OUTPUT_DIR}" "${BACKUP_DIR}"
        else
            die "Existing output is not an empty or prior ${PARENT_IMAGE}/${SUITE} tree: ${OUTPUT_DIR}"
        fi
    fi

    if ! mv "${stage}" "${OUTPUT_DIR}"; then
        [[ -z "${BACKUP_DIR}" || ! -e "${BACKUP_DIR}" ]] ||
            mv "${BACKUP_DIR}" "${OUTPUT_DIR}"
        die "Cannot publish ${PARENT_IMAGE}/${SUITE} artifact tree to ${OUTPUT_DIR}"
    fi
    STAGE_PACKAGE=""
    if [[ -n "${BACKUP_DIR}" ]]; then
        rm -rf -- "${BACKUP_DIR}"
        BACKUP_DIR=""
    fi
}

cleanup() {
    local status=$?
    trap - EXIT HUP INT TERM
    if [[ ${status} -ne 0 && -n "${BACKUP_DIR}" &&
        -e "${BACKUP_DIR}" && ! -e "${OUTPUT_DIR}" ]]; then
        mv "${BACKUP_DIR}" "${OUTPUT_DIR}" || true
    fi
    [[ -z "${WORK_DIR}" ]] || rm -rf -- "${WORK_DIR}"
    exit "${status}"
}

trap cleanup EXIT
trap 'exit 1' HUP INT TERM

validate_host_inputs
resolve_source
validate_tgoskits_inputs
resolve_output_dir
prepare_work_dir

info "TGOSKITS_SOURCE_MODE=${TGOSKITS_SOURCE_MODE}"
info "TGOSKITS_SRC_DIR=${TGOSKITS_SRC_DIR}"
info "TGOSKITS_COMMIT=${TGOSKITS_COMMIT}"
info "TGOSKITS_WORKTREE=${TGOSKITS_WORKTREE}"
info "AXBUILD_TARGET_DIR=${AXBUILD_TARGET_DIR}"
info "LINUX_RELEASE=${LINUX_RELEASE}"
info "OUTPUT_DIR=${OUTPUT_DIR}"

build_starry
build_zephyr
build_linux
stage_package
publish_package

success "${PARENT_IMAGE}/${SUITE} artifact tree is ready in ${OUTPUT_DIR}"
info "Pack with: scripts/tools/pack.sh --in_dir IMAGES --out_dir release"
