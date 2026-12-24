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
OUTPUT_DIR="${OUTPUT_DIR:-}"
BUILD_ROOT="${IVSHMEM_LATENCY_BUILD_DIR:-${BUILD_DIR}/ivshmem-latency}"

MUSL_CC="${MUSL_CC:-}"
MUSL_AR="${MUSL_AR:-}"
READELF="${READELF:-readelf}"

# Reused Zephyr caches. Empty means "let scripts/os/zephyr.sh use its default".
ZEPHYR_SRC_DIR_OPT="${ZEPHYR_SRC_DIR:-}"
ZEPHYR_SDK_DIR_OPT="${ZEPHYR_SDK_DIR:-}"
ZEPHYR_PYENV_OPT="${ZEPHYR_PYENV:-}"
ZEPHYR_REF_OPT="${ZEPHYR_REF:-}"

LATENCY_PACKAGE_ARTIFACTS=(
    linux/ivshmem-linux-latency
    zephyr/zephyr.bin
    zephyr/zephyr.dtb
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

# Every file under these trees is recorded in manifest.toml, so the sample and
# the benchmark case can add sources without updating this script.
LATENCY_CASE_SOURCE_TREE="benchmarks/axvisor/board-orangepi-5-plus/ivshmem-latency"
LATENCY_TGOSKITS_SOURCE_TREES=(
    apps/linux/ivshmem/latency
    apps/zephyr/ivshmem/samples/latency
    "${LATENCY_CASE_SOURCE_TREE}"
)

LATENCY_ZEPHYR_SAMPLE="apps/zephyr/ivshmem/samples/latency"
LATENCY_ZEPHYR_MODULE="apps/zephyr/ivshmem"
LATENCY_ZEPHYR_BUILD_SUBDIR="objects/zephyr/ivshmem-rk3588-latency"

TGOSKITS_COMMIT=""
TGOSIMAGES_COMMIT=""
TGOSKITS_SOURCE_MODE=""
TGOSKITS_WORKTREE=""
TGOSKITS_STATUS_BEFORE=""
WORK_DIR=""
LINUX_IVSHMEM_LIB=""
LINUX_LATENCY_BIN=""
ZEPHYR_LATENCY_SRC=""
ZEPHYR_LATENCY_IMAGES=""
ZEPHYR_LATENCY_DTB=""
ZEPHYR_COMMIT=""
STAGE_DIR=""
OUTPUT_PARENT=""
OUTPUT_BASENAME=""
SOURCE_INPUTS=()

usage() {
    cat <<'EOF'
Build the Orange Pi 5 Plus RK3588 IVSHMEM guest-to-guest latency package.

Usage:
  scripts/apps/ivshmem-latency-artifacts.sh [options]

Inputs:
  --tgoskits-src <path>           Use this TGOSKits checkout without fetch,
                                  reset, checkout, or patch; dirty is allowed.
                                  Default: the sibling ../tgoskits checkout when
                                  it exists, otherwise the managed checkout
  --tgoskits-ref <ref>            Managed TGOSKits ref (default: dev); with
                                  --tgoskits-src, require matching HEAD
  --tgoskits-repo-url <url|path>  Default: rcore-os/tgoskits
  --musl-cc <path|name>           Default: aarch64-linux-musl-gcc
  --musl-ar <path|name>           Default: aarch64-linux-musl-ar

Output:
  --out-dir <path>                Default: IMAGES/orangepi/ivshmem-latency
                                  (--output-dir is accepted as an alias)
  --build-dir <path>              Default: build/ivshmem-latency

Zephyr cache overrides (also readable from the environment):
  --zephyr-src-dir <dir>          Zephyr checkout; default build/zephyr
  --zephyr-sdk-dir <dir>          Unpacked Zephyr SDK; default build/zephyr-sdk
  --zephyr-pyenv <dir>            Python venv with west; default /tmp/zephyr-pyenv
  --zephyr-ref <ref>              Pinned Zephyr commit (default: zephyr.sh default)
  -h, --help

The package holds the runtime files this case installs on the Orange Pi board
root filesystem: a musl-static Linux user program that links
linux-ivshmem-subscriber, and the Zephyr latency sample rendered for AxVisor.
The Linux Image and ivshmem.ko are not part of it; the board keeps using the
ones the roundtrip benchmark package installs under
/guest/ivshmem/benchmark/linux.

  linux/ivshmem-linux-latency
  zephyr/zephyr.bin
  zephyr/zephyr.dtb
  manifest.toml
  SHA256SUMS

The Zephyr DTB is reduced to its runtime form: compile-time PCI host nodes, the
compile-time virtual PL011 and zephyr,* chosen properties are removed, because
AxVisor inserts its own PCI host into the guest FDT.

Example:
  ./scripts/apps/ivshmem-latency-artifacts.sh \
    --tgoskits-src /path/to/tgoskits-checkout \
    --musl-cc /path/to/aarch64-linux-musl-gcc \
    --musl-ar /path/to/aarch64-linux-musl-ar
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
        --musl-cc) need_arg "$@"; MUSL_CC="$2"; shift 2 ;;
        --musl-ar) need_arg "$@"; MUSL_AR="$2"; shift 2 ;;
        --out-dir|--output-dir) need_arg "$@"; OUTPUT_DIR="$2"; shift 2 ;;
        --build-dir) need_arg "$@"; BUILD_ROOT="$2"; shift 2 ;;
        --zephyr-src-dir) need_arg "$@"; ZEPHYR_SRC_DIR_OPT="$2"; shift 2 ;;
        --zephyr-sdk-dir) need_arg "$@"; ZEPHYR_SDK_DIR_OPT="$2"; shift 2 ;;
        --zephyr-pyenv) need_arg "$@"; ZEPHYR_PYENV_OPT="$2"; shift 2 ;;
        --zephyr-ref) need_arg "$@"; ZEPHYR_REF_OPT="$2"; shift 2 ;;
        -h|--help) usage; exit 0 ;;
        *) die "Unknown option: $1" ;;
    esac
done

[[ -n "${OUTPUT_DIR}" ]] || OUTPUT_DIR="${TGOSIMAGES_ROOT}/IMAGES/orangepi/ivshmem-latency"

if [[ ${TGOSKITS_SRC_DIR_WAS_SET} -eq 0 ]]; then
    [[ -n "${TGOSKITS_REPO_URL}" ]] || die "TGOSKITS repository must not be empty"
    [[ -n "${TGOSKITS_REF}" ]] || die "TGOSKITS ref must not be empty"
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
    local path

    for path in "${ZEPHYR_SRC_DIR_OPT}" "${ZEPHYR_SDK_DIR_OPT}" "${ZEPHYR_PYENV_OPT}"; do
        [[ -z "${path}" || "${path}" == /* ]] ||
            die "Zephyr cache overrides must be absolute: ${path}"
    done
    ZEPHYR_LATENCY_SRC="${ZEPHYR_SRC_DIR_OPT:-${BUILD_DIR}/zephyr}"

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
    local source_top actual_commit expected_commit managed_ref sibling mode

    [[ "${BUILD_ROOT}" != / ]] || die "Refusing to use / as build root"
    mkdir -p "${BUILD_ROOT}"
    BUILD_ROOT=$(cd "${BUILD_ROOT}" && pwd -P)
    WORK_DIR="${BUILD_ROOT}/work"

    if [[ ${TGOSKITS_SRC_DIR_WAS_SET} -eq 1 ]]; then
        mode=local
    else
        sibling=$(realpath -m -- "${TGOSIMAGES_ROOT}/../tgoskits")
        if [[ -d "${sibling}/.git" && ! -L "${sibling}" ]]; then
            TGOSKITS_SRC_DIR="${sibling}"
            mode=local
            info "Using sibling TGOSKits checkout ${TGOSKITS_SRC_DIR}"
        else
            mode=managed
        fi
    fi

    if [[ "${mode}" == local ]]; then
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
}

validate_tgoskits() {
    local input case_dir

    for input in "${LATENCY_TGOSKITS_INPUTS[@]}"; do
        [[ -s "${TGOSKITS_SRC_DIR}/${input}" ]] ||
            die "Required TGOSkits latency input missing: ${TGOSKITS_SRC_DIR}/${input}"
    done
    case_dir="${TGOSKITS_SRC_DIR}/${LATENCY_CASE_SOURCE_TREE}"
    if [[ ! -d "${case_dir}" ]]; then
        warn "Latency benchmark case directory not found: ${case_dir}"
    elif ! find "${case_dir}" -type f -name '*.toml' -print -quit | grep -q .; then
        warn "No guest configuration toml found under ${case_dir}"
    fi
}

collect_source_inputs() {
    mapfile -t SOURCE_INPUTS < <(
        {
            printf '%s\n' "${LATENCY_TGOSKITS_INPUTS[@]}"
            for tree in "${LATENCY_TGOSKITS_SOURCE_TREES[@]}"; do
                [[ -d "${TGOSKITS_SRC_DIR}/${tree}" ]] || continue
                (cd "${TGOSKITS_SRC_DIR}" && find "${tree}" -type f)
            done
        } | LC_ALL=C sort -u
    )
}

prepare_work() {
    case "${WORK_DIR}" in "${BUILD_ROOT}"/*) ;; *) die "Bad work directory" ;; esac
    rm -rf "${WORK_DIR}"
    mkdir -p "${WORK_DIR}/bin" "${WORK_DIR}/cargo-target" "${WORK_DIR}/zephyr"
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
    local zephyr_python="${ZEPHYR_PYTHON:-}"

    if [[ -n "${ZEPHYR_PYENV_OPT}" && -z "${zephyr_python}" ]]; then
        zephyr_python="${ZEPHYR_PYENV_OPT}/bin/python"
    fi
    ZEPHYR_LATENCY_IMAGES="${WORK_DIR}/zephyr"
    (
        export ZEPHYR_SRC_DIR="${ZEPHYR_SRC_DIR_OPT}"
        export ZEPHYR_SDK_DIR="${ZEPHYR_SDK_DIR_OPT}"
        export ZEPHYR_PYENV="${ZEPHYR_PYENV_OPT}"
        export ZEPHYR_PYTHON="${zephyr_python}"
        export ZEPHYR_REF="${ZEPHYR_REF_OPT}"
        "${TGOSIMAGES_ROOT}/scripts/os/zephyr.sh" orangepi-5-plus \
            --app "${TGOSKITS_SRC_DIR}/${LATENCY_ZEPHYR_SAMPLE}" \
            --extra-module "${TGOSKITS_SRC_DIR}/${LATENCY_ZEPHYR_MODULE}" \
            --images-dir "${ZEPHYR_LATENCY_IMAGES}" --image-name zephyr \
            --build-subdir "${LATENCY_ZEPHYR_BUILD_SUBDIR}"
    )
    [[ -s "${ZEPHYR_LATENCY_IMAGES}/zephyr" ]] ||
        die "Zephyr latency BIN was not built: ${ZEPHYR_LATENCY_IMAGES}/zephyr"
    [[ -s "${ZEPHYR_LATENCY_IMAGES}/zephyr.dtb" ]] ||
        die "Zephyr latency DTB was not built: ${ZEPHYR_LATENCY_IMAGES}/zephyr.dtb"
    ZEPHYR_COMMIT=$(git -C "${ZEPHYR_LATENCY_SRC}" rev-parse HEAD 2>/dev/null) ||
        die "Cannot read the Zephyr source commit from ${ZEPHYR_LATENCY_SRC}"
}

validate_zephyr() {
    local dir="$1" first_word magic layout vaddr paddr

    first_word=$(od -An -N4 -tx4 "${dir}/zephyr" | tr -d '[:space:]')
    [[ "${first_word}" =~ ^[0-9a-fA-F]{8}$ ]] ||
        die "Cannot read the Zephyr first instruction"
    (( (16#${first_word} & 0xfc000000) == 0x14000000 )) ||
        die "Zephyr BIN does not start with an ARM64 B"
    magic=$(dd if="${dir}/zephyr" bs=1 skip=56 count=4 status=none)
    [[ "${magic}" == ARMd ]] ||
        die "Zephyr BIN lacks ARMd magic at 0x38"
    [[ -s "${dir}/zephyr.elf" ]] || die "Zephyr ELF is missing: ${dir}/zephyr.elf"
    layout=$("${READELF}" -lW "${dir}/zephyr.elf")
    vaddr=$(awk '$1 == "LOAD" {print $3; exit}' <<<"${layout}")
    paddr=$(awk '$1 == "LOAD" {print $4; exit}' <<<"${layout}")
    (( vaddr == 0x40000000 && paddr == 0x40000000 )) ||
        die "Zephyr first LOAD is not 0x40000000: ${vaddr}/${paddr}"
}

clean_runtime_dtb() {
    local source="$1" output="$2" node property chosen

    cp "${source}" "${output}"
    dtc -q -I dtb -O dts -o /dev/null "${output}" ||
        die "Zephyr DTB is not parseable: ${source}"
    # AxVisor inserts its own PCI host and the guest console into the runtime
    # FDT, so the compile-time nodes and zephyr,* chosen properties must go.
    for node in /serial@9000000 /pci@b000000 /soc/pci@b000000 \
        /pcie@b000000 /soc/pcie@b000000; do
        if fdtget -p "${output}" "${node}" >/dev/null 2>&1; then
            fdtput -r "${output}" "${node}"
        fi
    done
    if fdtget -p "${output}" /chosen >/dev/null 2>&1; then
        for property in $(fdtget -p "${output}" /chosen); do
            case "${property}" in
                zephyr,*) fdtput -d "${output}" /chosen "${property}" ;;
            esac
        done
    fi
    chosen=$(fdtget -p "${output}" /chosen 2>/dev/null || true)
    grep -Eq '^zephyr,' <<<"${chosen}" &&
        die "Runtime DTB retains zephyr,* chosen properties"
    for node in /interrupt-controller@fe600000 /memory@40000000; do
        fdtget -p "${output}" "${node}" >/dev/null 2>&1 ||
            die "Runtime DTB lacks ${node}"
    done
    dtc -q -I dtb -O dts -o /dev/null "${output}" ||
        die "Runtime DTB is not parseable after cleanup: ${output}"
}

validate_outputs() {
    validate_zephyr "${ZEPHYR_LATENCY_IMAGES}"
    ZEPHYR_LATENCY_DTB="${WORK_DIR}/zephyr-runtime.dtb"
    clean_runtime_dtb "${ZEPHYR_LATENCY_IMAGES}/zephyr.dtb" "${ZEPHYR_LATENCY_DTB}"
    local status_after
    status_after=$(git -C "${TGOSKITS_SRC_DIR}" status --short \
        --untracked-files=normal -- . ':(exclude).patch_stamps')
    [[ "${status_after}" == "${TGOSKITS_STATUS_BEFORE}" ]] ||
        die "TGOSkits checkout changed during the build"
}

reject_unsafe_destination() {
    local kind="$1" path="$2" protected safe_images safe_build

    [[ "${path}" != / ]] || die "${kind} must not resolve to /"
    safe_images="${TGOSIMAGES_ROOT}/IMAGES"
    safe_build="${BUILD_DIR}"
    if [[ "${path}" == "${TGOSIMAGES_ROOT}"/* ]] &&
        [[ "${path}" != "${safe_images}" && "${path}" != "${safe_images}"/* ]] &&
        [[ "${path}" != "${safe_build}" && "${path}" != "${safe_build}"/* ]]; then
        die "${kind} inside the workspace must be under IMAGES or build"
    fi
    for protected in "${TGOSIMAGES_ROOT}" "${BUILD_ROOT}" "${TGOSKITS_SRC_DIR}" \
        "${WORK_DIR}"; do
        [[ "${path}" != "${protected}" && "${protected}" != "${path}"/* ]] ||
            die "${kind} must not equal or contain ${protected}"
    done
    for protected in "${TGOSKITS_SRC_DIR}" "${WORK_DIR}" "${ZEPHYR_LATENCY_SRC}"; do
        [[ "${path}" != "${protected}" && "${path}" != "${protected}"/* ]] ||
            die "${kind} must not be inside ${protected}"
    done
}

manifest_is_expected() {
    local manifest="$1"

    grep -qx 'schema_version = 1' <<<"${manifest}" &&
        grep -qx 'artifact_set = "latency"' <<<"${manifest}" &&
        grep -qx 'platform = "orangepi-5-plus"' <<<"${manifest}" &&
        grep -qx 'arch = "aarch64"' <<<"${manifest}" &&
        grep -qx 'benchmark_kind = "ivshmem-guest-to-guest-latency"' <<<"${manifest}" &&
        grep -qx 'linux_program_format = "static-non-pie-aarch64"' <<<"${manifest}" &&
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
        grep -qx 'zephyr_image_base = "0x40000000"' <<<"${manifest}" &&
        grep -Eq '^zephyr_commit = "[0-9a-f]{40}"$' <<<"${manifest}" &&
        grep -Eq '^tgosimages_commit = "[0-9a-f]{40}"$' <<<"${manifest}" &&
        grep -Eq '^tgoskits_commit = "[0-9a-f]{40}"$' <<<"${manifest}" &&
        grep -qx 'checksums = "SHA256SUMS"' <<<"${manifest}" &&
        grep -Fqx 'path = "linux/ivshmem-linux-latency"' <<<"${manifest}" &&
        grep -Fqx 'path = "zephyr/zephyr.bin"' <<<"${manifest}" &&
        grep -Fqx 'path = "zephyr/zephyr.dtb"' <<<"${manifest}"
}

output_is_empty_directory() {
    [[ -d "$1" && ! -L "$1" ]] &&
        [[ -z "$(find "$1" -mindepth 1 -print -quit)" ]]
}

output_is_previous_package() {
    local root="$1" relative manifest artifact expected

    [[ -d "${root}" && ! -L "${root}" ]] || return 1
    manifest="${root}/manifest.toml"
    [[ -f "${manifest}" && ! -L "${manifest}" ]] || return 1
    manifest_is_expected "$(<"${manifest}")" || return 1
    for relative in "${LATENCY_PACKAGE_ARTIFACTS[@]}" manifest.toml SHA256SUMS; do
        [[ -f "${root}/${relative}" && ! -L "${root}/${relative}" ]] || return 1
    done
    [[ -z "$(find "${root}" -mindepth 1 ! -type f ! -type d -print -quit)" ]] ||
        return 1
    while IFS= read -r relative; do
        case "${relative}" in manifest.toml|SHA256SUMS) continue ;; esac
        expected=0
        for artifact in "${LATENCY_PACKAGE_ARTIFACTS[@]}"; do
            if [[ "${relative}" == "${artifact}" ]]; then
                expected=1
                break
            fi
        done
        [[ ${expected} -eq 1 ]] || return 1
    done < <(find "${root}" -type f -printf '%P\n')
    while IFS= read -r relative; do
        expected=0
        for artifact in "${LATENCY_PACKAGE_ARTIFACTS[@]}"; do
            if [[ "${artifact}" == "${relative}"/* ]]; then
                expected=1
                break
            fi
        done
        [[ ${expected} -eq 1 ]] || return 1
    done < <(find "${root}" -mindepth 1 -type d -printf '%P\n')
    (cd "${root}" && sha256sum -c SHA256SUMS >/dev/null 2>&1)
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

set_packaging_paths() {
    local raw_output="${OUTPUT_DIR}"

    [[ ! -L "${raw_output}" ]] ||
        die "Output path must not be a symlink: ${raw_output}"
    OUTPUT_DIR=$(realpath -m "${raw_output}")
    reject_unsafe_destination "Output directory" "${OUTPUT_DIR}"
    OUTPUT_PARENT=$(dirname "${OUTPUT_DIR}")
    OUTPUT_BASENAME=$(basename "${OUTPUT_DIR}")
    validate_output_destination
    mkdir -p "${OUTPUT_PARENT}"
}

stage_package() {
    local manifest artifact input

    STAGE_DIR=$(mktemp -d "${OUTPUT_PARENT}/.${OUTPUT_BASENAME}.XXXXXX")
    install -D -m 0755 "${LINUX_LATENCY_BIN}" \
        "${STAGE_DIR}/linux/ivshmem-linux-latency"
    install -D -m 0644 "${ZEPHYR_LATENCY_IMAGES}/zephyr" \
        "${STAGE_DIR}/zephyr/zephyr.bin"
    install -D -m 0644 "${ZEPHYR_LATENCY_DTB}" \
        "${STAGE_DIR}/zephyr/zephyr.dtb"

    manifest="${STAGE_DIR}/manifest.toml"
    cat >"${manifest}" <<EOF
schema_version = 1
artifact_set = "latency"
platform = "orangepi-5-plus"
arch = "aarch64"
benchmark_kind = "ivshmem-guest-to-guest-latency"
latency_purpose = "board filesystem runtime files for the IVSHMEM guest-to-guest latency benchmark"
linux_program_format = "static-non-pie-aarch64"
latency_linux_program = "/guest/ivshmem/latency/linux/ivshmem-linux-latency"
# The Linux kernel and its module are installed by the roundtrip benchmark
# package and are reused here; this artifact set ships neither of them.
latency_linux_kernel = "/guest/ivshmem/benchmark/linux/Image"
latency_linux_module = "/guest/ivshmem/benchmark/linux/ivshmem.ko"
latency_zephyr_kernel = "/guest/ivshmem/latency/zephyr/zephyr.bin"
latency_zephyr_dtb = "/guest/ivshmem/latency/zephyr/zephyr.dtb"
zephyr_ref = "${ZEPHYR_REF_OPT:-pinned-by-zephyr.sh}"
zephyr_commit = "${ZEPHYR_COMMIT}"
zephyr_image_base = "0x40000000"
zephyr_dtb_runtime_cleanup = true
tgosimages_commit = "${TGOSIMAGES_COMMIT}"
tgoskits_source_mode = "${TGOSKITS_SOURCE_MODE}"
tgoskits_worktree = "${TGOSKITS_WORKTREE}"
tgoskits_ref = "${TGOSKITS_REF}"
tgoskits_commit = "${TGOSKITS_COMMIT}"
checksums = "SHA256SUMS"
EOF
    for input in "${SOURCE_INPUTS[@]}"; do
        cat >>"${manifest}" <<EOF

[[tgoskits_sources]]
path = "${input}"
sha256 = "$(sha256sum "${TGOSKITS_SRC_DIR}/${input}" | awk '{print $1}')"
EOF
    done
    for artifact in "${LATENCY_PACKAGE_ARTIFACTS[@]}"; do
        cat >>"${manifest}" <<EOF

[[artifacts]]
path = "${artifact}"
bytes = $(stat -c %s "${STAGE_DIR}/${artifact}")
sha256 = "$(sha256sum "${STAGE_DIR}/${artifact}" | awk '{print $1}')"
EOF
    done
    (
        cd "${STAGE_DIR}"
        sha256sum "${LATENCY_PACKAGE_ARTIFACTS[@]}" manifest.toml >SHA256SUMS
        sha256sum -c SHA256SUMS >/dev/null
    )
}

publish_package() {
    local backup=""

    validate_output_destination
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
}

cleanup() {
    local status=$?
    trap - EXIT HUP INT TERM
    [[ -z "${STAGE_DIR}" ]] || rm -rf "${STAGE_DIR}"
    exit "${status}"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM

for command in awk basename cargo dd dirname dtc fdtget fdtput find git grep \
    install mkdir mktemp mv od readelf realpath rm sha256sum sort stat tr; do
    command -v "${command}" >/dev/null 2>&1 || die "Required command not found: ${command}"
done

resolve_inputs
resolve_tgoskits
validate_tgoskits
collect_source_inputs
set_packaging_paths
TGOSIMAGES_COMMIT=$(git -C "${TGOSIMAGES_ROOT}" rev-parse HEAD)
prepare_work

info "TGOSKITS_SOURCE_MODE=${TGOSKITS_SOURCE_MODE}"
info "TGOSKITS_SRC_DIR=${TGOSKITS_SRC_DIR}"
info "TGOSKITS_COMMIT=${TGOSKITS_COMMIT}"
info "TGOSKITS_WORKTREE=${TGOSKITS_WORKTREE}"
info "ZEPHYR_SRC_DIR=${ZEPHYR_LATENCY_SRC}"
info "OUTPUT_DIR=${OUTPUT_DIR}"

build_linux_c_lib
build_linux_latency
build_zephyr_latency
validate_outputs
stage_package
publish_package

success "Latency guest artifact tree: ${OUTPUT_DIR}"
