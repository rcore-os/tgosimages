#!/usr/bin/env bash

set -euo pipefail

SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" >/dev/null 2>&1 && pwd -P)
TGOSIMAGES_ROOT=$(cd "${SCRIPT_DIR}/../.." && pwd -P)
source "${TGOSIMAGES_ROOT}/scripts/lib/build-paths.sh"
build_paths_init "$TGOSIMAGES_ROOT"

source "${TGOSIMAGES_ROOT}/scripts/lib/utils.sh"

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
TGOSIMAGES_COMMIT=""
TGOSIMAGES_WORKTREE=""

OUTPUT_ROOT="${OUTPUT_ROOT:-${TGOSIMAGES_ROOT}/IMAGES/orangepi/ivc}"
ZEPHYR_IMAGES_DIR="${ZEPHYR_IMAGES_DIR:-${BUILD_DIR}/ivc-rk3588/zephyr}"
STAGE_DIR="${STAGE_DIR:-${OUTPUT_ROOT}}"
IVC_BUILD_DIR="${IVC_BUILD_DIR:-${BUILD_DIR}/ivc-rk3588/apps}"
IVC_CC="${IVC_CC:-aarch64-linux-musl-gcc}"

STARRY_CONFIG="${STARRY_CONFIG:-apps/starry/ivshmem/board-orangepi-5-plus.toml}"
STARRY_IMAGES_DIR="${STARRY_IMAGES_DIR:-${TGOSIMAGES_ROOT}/IMAGES/orangepi/starry}"
STARRY_RELEASE_IMAGES_DIR="${STARRY_RELEASE_IMAGES_DIR:-${TGOSIMAGES_ROOT}/IMAGES/orangepi-5-plus-starry}"
STARRY_IMAGE_NAME="${STARRY_IMAGE_NAME:-orangepi-5-plus}"
STARRY_LOG="${STARRY_LOG:-Error}"
STARRY_TARGET_DIR="${STARRY_TARGET_DIR:-${BUILD_DIR}/ivc-rk3588/starry-target}"

AXIVC_BENCH_ITERATIONS_WAS_SET=0
[[ -z "${AXIVC_BENCH_ITERATIONS+x}" ]] || AXIVC_BENCH_ITERATIONS_WAS_SET=1
AXIVC_BENCH_ITERATIONS="${AXIVC_BENCH_ITERATIONS:-100}"
READELF="${READELF:-readelf}"
SKIP_STARRY_IMAGE=0
SKIP_ZEPHYR=0
SKIP_USER_APPS=0

usage() {
    cat <<'EOF'
Build Orange Pi 5 Plus AXIVC Starry/Zephyr payloads.

Usage:
  scripts/apps/ivc-rk3588.sh [options]

Options:
  --tgoskits-repo-url <url>  TGOSKits repository or local path for managed checkout
  --tgoskits-ref <ref>       TGOSKits ref for managed checkout (default: dev)
  --tgoskits-src-dir <path>  Use this TGOSKits checkout exactly; do not fetch,
                             reset, or patch it
  --output-root <path>       Output root (default: IMAGES/orangepi/ivc)
  --stage-dir <path>         Payload directory (default: <output-root>)
  --ivc-build-dir <path>     TGOSKits Starry app BUILD_DIR
  --starry-config <path>     StarryOS build config relative to TGOSKits
  --starry-log <level>       StarryOS log level override (default: Error)
  --bench-iterations <n>     Define AXIVC_BENCH_ITERATIONS for benchmark builds
  --skip-starry-image        Do not rebuild the StarryOS kernel image
  --skip-zephyr              Do not rebuild Zephyr images
  --skip-user-apps           Do not rebuild Starry userspace programs
  -h, --help                 Show this help

Outputs:
  <stage-dir>/guest/starry/orangepi-5-plus
  <stage-dir>/guest/zephyr/zephyr-ivc-{demo,benchmark}.{bin,elf,dtb,map}
  <stage-dir>/usr/bin/ivc-demo
  <stage-dir>/usr/bin/ivc-starry-bench
  <stage-dir>/artifact-manifest.toml
  <stage-dir>/SHA256SUMS
EOF
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --tgoskits-repo-url)
            [[ $# -ge 2 ]] || die "--tgoskits-repo-url needs a URL or path"
            TGOSKITS_REPO_URL="$2"
            shift 2
            ;;
        --tgoskits-ref)
            [[ $# -ge 2 ]] || die "--tgoskits-ref needs a ref"
            TGOSKITS_REF="$2"
            TGOSKITS_REF_WAS_SET=1
            shift 2
            ;;
        --tgoskits-src-dir)
            [[ $# -ge 2 ]] || die "--tgoskits-src-dir needs a path"
            TGOSKITS_SRC_DIR="$2"
            TGOSKITS_SRC_DIR_WAS_SET=1
            shift 2
            ;;
        --output-root)
            [[ $# -ge 2 ]] || die "--output-root needs a path"
            OUTPUT_ROOT="$2"
            STAGE_DIR="${OUTPUT_ROOT}"
            shift 2
            ;;
        --stage-dir)
            [[ $# -ge 2 ]] || die "--stage-dir needs a path"
            STAGE_DIR="$2"
            shift 2
            ;;
        --ivc-build-dir)
            [[ $# -ge 2 ]] || die "--ivc-build-dir needs a path"
            IVC_BUILD_DIR="$2"
            shift 2
            ;;
        --starry-config)
            [[ $# -ge 2 ]] || die "--starry-config needs a path"
            STARRY_CONFIG="$2"
            shift 2
            ;;
        --starry-log)
            [[ $# -ge 2 ]] || die "--starry-log needs a level"
            STARRY_LOG="$2"
            shift 2
            ;;
        --bench-iterations)
            [[ $# -ge 2 ]] || die "--bench-iterations needs a value"
            AXIVC_BENCH_ITERATIONS="$2"
            AXIVC_BENCH_ITERATIONS_WAS_SET=1
            shift 2
            ;;
        --skip-starry-image)
            SKIP_STARRY_IMAGE=1
            shift
            ;;
        --skip-zephyr)
            SKIP_ZEPHYR=1
            shift
            ;;
        --skip-user-apps)
            SKIP_USER_APPS=1
            shift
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

[[ -n "${TGOSKITS_REF}" ]] || die "TGOSKITS ref must not be empty"
[[ "${AXIVC_BENCH_ITERATIONS}" =~ ^[1-9][0-9]*$ ]] ||
    die "--bench-iterations must be a positive integer: ${AXIVC_BENCH_ITERATIONS}"

resolve_tgoskits_source() {
    local actual_commit expected_commit source_top

    if [[ ${TGOSKITS_SRC_DIR_WAS_SET} -eq 1 ]]; then
        source_top=$(git -C "${TGOSKITS_SRC_DIR}" rev-parse --show-toplevel 2>/dev/null) ||
            die "Explicit TGOSKITS source is not a Git checkout: ${TGOSKITS_SRC_DIR}"
        TGOSKITS_SRC_DIR=$(cd "${source_top}" && pwd -P)
        TGOSKITS_SOURCE_MODE=local
        if [[ ${TGOSKITS_REF_WAS_SET} -eq 1 ]]; then
            actual_commit=$(git -C "${TGOSKITS_SRC_DIR}" rev-parse HEAD) ||
                die "Cannot resolve explicit TGOSKITS checkout HEAD: ${TGOSKITS_SRC_DIR}"
            expected_commit=$(git -C "${TGOSKITS_SRC_DIR}" rev-parse --verify \
                "${TGOSKITS_REF}^{commit}" 2>/dev/null) ||
                die "TGOSKITS ref is not available in the explicit checkout: ${TGOSKITS_REF}"
            [[ ${actual_commit} == "${expected_commit}" ]] ||
                die "Explicit TGOSKITS checkout HEAD ${actual_commit} does not match ${TGOSKITS_REF} (${expected_commit})"
        else
            TGOSKITS_REF=local
        fi
        info "Using explicit TGOSKITS checkout without fetch, reset, or patch: ${TGOSKITS_SRC_DIR}"
    else
        TGOSKITS_SOURCE_MODE=managed
        TGOSKITS_SRC_DIR="${BUILD_DIR}/tgoskits-starry-ivc"
        clone_repository "${TGOSKITS_REPO_URL}" "${TGOSKITS_SRC_DIR}"
        if git -C "${TGOSKITS_SRC_DIR}" remote get-url origin >/dev/null 2>&1; then
            git -C "${TGOSKITS_SRC_DIR}" remote set-url origin "${TGOSKITS_REPO_URL}"
        else
            git -C "${TGOSKITS_SRC_DIR}" remote add origin "${TGOSKITS_REPO_URL}"
        fi
        prepare_patched_source "${TGOSKITS_SRC_DIR}" "${TGOSKITS_REF}" /nonexistent-tgos-patches
    fi

    TGOSKITS_SRC_DIR=$(cd "${TGOSKITS_SRC_DIR}" && pwd -P)
    TGOSKITS_COMMIT=$(git -C "${TGOSKITS_SRC_DIR}" rev-parse HEAD)
    if [[ -n "$(git -C "${TGOSKITS_SRC_DIR}" status --short --untracked-files=normal -- \
        . ':(exclude).patch_stamps')" ]]; then
        TGOSKITS_WORKTREE=dirty
    else
        TGOSKITS_WORKTREE=clean
    fi
}

resolve_zephyr_sample_dir() {
    local module_root="$1"
    local sample_name="$2"
    local candidate
    local -a candidates=()

    case "${sample_name}" in
        demo) candidates=(ivc-demo demo) ;;
        benchmark) candidates=(ivc-starry-benchmark benchmark) ;;
        *) return 1 ;;
    esac
    for candidate in "${candidates[@]}"; do
        if [[ -f "${module_root}/samples/${candidate}/CMakeLists.txt" ]]; then
            printf '%s\n' "${module_root}/samples/${candidate}"
            return 0
        fi
    done
    return 1
}

validate_tgoskits_sources() {
    local starry_app_dir="${TGOSKITS_SRC_DIR}/apps/starry/ivshmem"
    local zephyr_app_root="${TGOSKITS_SRC_DIR}/apps/zephyr/ivshmem"
    local config_path="${TGOSKITS_SRC_DIR}/${STARRY_CONFIG}"
    local demo_dir benchmark_dir
    local required

    demo_dir=$(resolve_zephyr_sample_dir "${zephyr_app_root}" demo) ||
        die "Required TGOSKits Zephyr demo source not found under ${zephyr_app_root}/samples"
    benchmark_dir=$(resolve_zephyr_sample_dir "${zephyr_app_root}" benchmark) ||
        die "Required TGOSKits Zephyr benchmark source not found under ${zephyr_app_root}/samples"
    for required in \
        "${starry_app_dir}/Makefile" \
        "${config_path}" \
        "${demo_dir}/CMakeLists.txt" \
        "${benchmark_dir}/CMakeLists.txt"; do
        [[ -f "${required}" ]] || die "Required TGOSKits source not found: ${required}"
    done
    [[ -d "${zephyr_app_root}" ]] ||
        die "Required TGOSKits Zephyr module root not found: ${zephyr_app_root}"
    [[ -f "${zephyr_app_root}/module.yml" || -f "${zephyr_app_root}/zephyr/module.yml" ]] ||
        die "TGOSKits Zephyr module metadata not found under ${zephyr_app_root}"
    grep -Eq '^[[:space:]]*"starry-kernel/axivc-ivshmem"[[:space:]]*(,|#|$)' \
        "${config_path}" ||
        die "Starry config must enable starry-kernel/axivc-ivshmem: ${config_path}"
}

print_build_inputs() {
    TGOSIMAGES_COMMIT=$(git -C "${TGOSIMAGES_ROOT}" rev-parse HEAD)
    if [[ -n "$(git -C "${TGOSIMAGES_ROOT}" status --short --untracked-files=normal)" ]]; then
        TGOSIMAGES_WORKTREE=dirty
    else
        TGOSIMAGES_WORKTREE=clean
    fi
    info "TGOSIMAGES_DIR=${TGOSIMAGES_ROOT}"
    info "TGOSIMAGES_COMMIT=${TGOSIMAGES_COMMIT}"
    info "TGOSIMAGES_WORKTREE=${TGOSIMAGES_WORKTREE}"
    info "TGOSKITS_REPO_URL=${TGOSKITS_REPO_URL}"
    info "TGOSKITS_REF=${TGOSKITS_REF}"
    info "TGOSKITS_SOURCE_MODE=${TGOSKITS_SOURCE_MODE}"
    info "TGOSKITS_SRC_DIR=${TGOSKITS_SRC_DIR}"
    info "TGOSKITS_COMMIT=${TGOSKITS_COMMIT}"
    if [[ "${TGOSKITS_WORKTREE}" == "dirty" ]]; then
        warn "TGOSKITS_WORKTREE=dirty (building exact local files without changing them)"
    else
        info "TGOSKITS_WORKTREE=clean"
    fi
    info "STARRY_CONFIG=${STARRY_CONFIG}"
    info "STARRY_TARGET_DIR=${STARRY_TARGET_DIR}"
    info "IVC_BUILD_DIR=${IVC_BUILD_DIR}"
    info "IVC_CC=${IVC_CC}"
    info "AXIVC_BENCH_ITERATIONS=${AXIVC_BENCH_ITERATIONS}"
    info "OUTPUT_ROOT=${OUTPUT_ROOT}"
}

build_user_apps() {
    [[ "${SKIP_USER_APPS}" == "0" ]] || return 0

    ensure_musl_toolchain aarch64
    info "Building Starry userspace AXIVC programs from TGOSKits"
    AXIVC_BENCH_ITERATIONS="${AXIVC_BENCH_ITERATIONS}" \
        build_make -C "${TGOSKITS_SRC_DIR}/apps/starry/ivshmem" all \
            BUILD_DIR="${IVC_BUILD_DIR}" CC="${IVC_CC}"
    [[ -f "${IVC_BUILD_DIR}/ivc-demo" ]] ||
        die "TGOSKits Starry app build did not produce ${IVC_BUILD_DIR}/ivc-demo"
    [[ -f "${IVC_BUILD_DIR}/ivc-starry-bench" ]] ||
        die "TGOSKits Starry app build did not produce ${IVC_BUILD_DIR}/ivc-starry-bench"
}

build_zephyr_image() {
    local sample_name="$1"
    local image_name="$2"
    local build_subdir="objects/zephyr/orangepi-5-plus-ivc-${sample_name}"
    local module_root="${TGOSKITS_SRC_DIR}/apps/zephyr/ivshmem"
    local app_dir

    app_dir=$(resolve_zephyr_sample_dir "${module_root}" "${sample_name}") ||
        die "Zephyr AXIVC sample not found under ${module_root}/samples"
    info "Building Zephyr AXIVC sample ${app_dir##*/} -> ${image_name}"

    AXIVC_BENCH_ITERATIONS="${AXIVC_BENCH_ITERATIONS}" \
        "${TGOSIMAGES_ROOT}/scripts/os/zephyr.sh" orangepi-5-plus \
            --images-dir "${ZEPHYR_IMAGES_DIR}" \
            --image-name "${image_name}" \
            --build-subdir "${build_subdir}" \
            --app "${app_dir}" \
            --extra-module "${module_root}"
}

build_zephyr_images() {
    [[ "${SKIP_ZEPHYR}" == "0" ]] || return 0

    build_zephyr_image demo zephyr-ivc-demo
    build_zephyr_image benchmark zephyr-ivc-benchmark
}

build_starry_image() {
    [[ "${SKIP_STARRY_IMAGE}" == "0" ]] || return 0

    info "Building StarryOS kernel image via tgosimages Starry script"
    "${TGOSIMAGES_ROOT}/scripts/os/starry.sh" orangepi-5-plus \
        --repo-url "${TGOSKITS_REPO_URL}" \
        --ref "${TGOSKITS_REF}" \
        --src-dir "${TGOSKITS_SRC_DIR}" \
        --source-mode local \
        --target-dir "${STARRY_TARGET_DIR}" \
        --config "${STARRY_CONFIG}" \
        --log "${STARRY_LOG}" \
        --images-dir "${STARRY_IMAGES_DIR}" \
        --release-images-dir "${STARRY_RELEASE_IMAGES_DIR}" \
        --image-name "${STARRY_IMAGE_NAME}"
}

toml_escape() {
    printf '%s' "$1" | sed 's/\\/\\\\/g; s/"/\\"/g'
}

file_sha256() {
    sha256sum "$1" | awk '{print $1}'
}

elf_entry_point() {
    local elf="$1" entry
    entry=$("${READELF}" -h "${elf}" 2>/dev/null |
        awk -F: '/Entry point address:/ {gsub(/[[:space:]]/, "", $2); print $2; exit}')
    [[ -n "${entry}" ]] || die "Cannot read ELF entry point: ${elf}"
    printf '%s\n' "${entry}"
}

elf_load_address() {
    local elf="$1" address
    address=$("${READELF}" -lW "${elf}" 2>/dev/null |
        awk '$1 == "LOAD" {print $3; exit}')
    [[ -n "${address}" ]] || die "Cannot read ELF load address: ${elf}"
    printf '%s\n' "${address}"
}

append_artifact_manifest() {
    local manifest="$1"
    local name="$2"
    local role="$3"
    local kind="$4"
    local path="$5"
    local source="$6"
    local entry="$7"
    local load="$8"
    local build_dir="$9"
    local digest

    digest=$(file_sha256 "${STAGE_DIR}/${path}")
    STAGED_ARTIFACT_PATHS+=("${path}")
    cat >>"${manifest}" <<EOF

[[artifacts]]
name = "$(toml_escape "${name}")"
role = "$(toml_escape "${role}")"
kind = "$(toml_escape "${kind}")"
path = "$(toml_escape "${path}")"
source = "$(toml_escape "${source}")"
sha256 = "${digest}"
EOF
    [[ -z "${entry}" ]] ||
        printf 'entry_point = "%s"\n' "$(toml_escape "${entry}")" >>"${manifest}"
    [[ -z "${load}" ]] ||
        printf 'kernel_load_addr = "%s"\n' "$(toml_escape "${load}")" >>"${manifest}"
    [[ -z "${build_dir}" ]] ||
        printf 'build_dir = "%s"\n' "$(toml_escape "${build_dir}")" >>"${manifest}"
}

stage_payloads() {
    info "Staging AXIVC payloads into ${STAGE_DIR}"
    local required_artifacts=(
        "${STARRY_IMAGES_DIR}/${STARRY_IMAGE_NAME}"
        "${ZEPHYR_IMAGES_DIR}/zephyr-ivc-demo"
        "${ZEPHYR_IMAGES_DIR}/zephyr-ivc-demo.elf"
        "${ZEPHYR_IMAGES_DIR}/zephyr-ivc-demo.dtb"
        "${ZEPHYR_IMAGES_DIR}/zephyr-ivc-demo.map"
        "${ZEPHYR_IMAGES_DIR}/zephyr-ivc-benchmark"
        "${ZEPHYR_IMAGES_DIR}/zephyr-ivc-benchmark.elf"
        "${ZEPHYR_IMAGES_DIR}/zephyr-ivc-benchmark.dtb"
        "${ZEPHYR_IMAGES_DIR}/zephyr-ivc-benchmark.map"
        "${IVC_BUILD_DIR}/ivc-demo"
        "${IVC_BUILD_DIR}/ivc-starry-bench"
    )
    local manifest="${STAGE_DIR}/artifact-manifest.toml"
    local artifact image_name role sample_name build_subdir build_dir
    local entry load

    for artifact in "${required_artifacts[@]}"; do
        [[ -e "${artifact}" ]] || die "Required artifact not found: ${artifact}"
    done

    rm -rf "${STAGE_DIR}"
    mkdir -p "${STAGE_DIR}/guest/zephyr" "${STAGE_DIR}/guest/starry" "${STAGE_DIR}/usr/bin"

    copy_required "${STARRY_IMAGES_DIR}/${STARRY_IMAGE_NAME}" "${STAGE_DIR}/guest/starry/${STARRY_IMAGE_NAME}"

    for image_name in zephyr-ivc-demo zephyr-ivc-benchmark; do
        copy_required "${ZEPHYR_IMAGES_DIR}/${image_name}" "${STAGE_DIR}/guest/zephyr/${image_name}.bin"
        copy_required "${ZEPHYR_IMAGES_DIR}/${image_name}.elf" "${STAGE_DIR}/guest/zephyr/${image_name}.elf"
        copy_required "${ZEPHYR_IMAGES_DIR}/${image_name}.dtb" "${STAGE_DIR}/guest/zephyr/${image_name}.dtb"
        copy_required "${ZEPHYR_IMAGES_DIR}/${image_name}.map" "${STAGE_DIR}/guest/zephyr/${image_name}.map"
    done

    copy_required "${IVC_BUILD_DIR}/ivc-demo" "${STAGE_DIR}/usr/bin/ivc-demo"
    copy_required "${IVC_BUILD_DIR}/ivc-starry-bench" "${STAGE_DIR}/usr/bin/ivc-starry-bench"

    chmod 0755 "${STAGE_DIR}/usr/bin/ivc-demo" "${STAGE_DIR}/usr/bin/ivc-starry-bench"

    STAGED_ARTIFACT_PATHS=()
    cat >"${manifest}" <<EOF
schema_version = 1
platform = "orangepi-5-plus"
arch = "aarch64"
benchmark_iterations = ${AXIVC_BENCH_ITERATIONS}
benchmark_iterations_default = $([[ ${AXIVC_BENCH_ITERATIONS_WAS_SET} -eq 0 ]] && printf true || printf false)
entry_point_source = "elf.e_entry"
tgosimages_checkout = "$(toml_escape "${TGOSIMAGES_ROOT}")"
tgosimages_commit = "${TGOSIMAGES_COMMIT}"
tgosimages_dirty = $([[ "${TGOSIMAGES_WORKTREE}" == "dirty" ]] && printf true || printf false)
tgoskits_repository = "$(toml_escape "${TGOSKITS_REPO_URL}")"
tgoskits_checkout = "$(toml_escape "${TGOSKITS_SRC_DIR}")"
tgoskits_ref = "$(toml_escape "${TGOSKITS_REF}")"
tgoskits_commit = "${TGOSKITS_COMMIT}"
tgoskits_dirty = $([[ "${TGOSKITS_WORKTREE}" == "dirty" ]] && printf true || printf false)
starry_app_cc = "$(toml_escape "${IVC_CC}")"
starry_build_config = "$(toml_escape "${STARRY_CONFIG}")"
starry_target_dir = "$(toml_escape "${STARRY_TARGET_DIR}")"
checksums = "SHA256SUMS"
EOF

    append_artifact_manifest "${manifest}" "${STARRY_IMAGE_NAME}" "starry" "bin" \
        "guest/starry/${STARRY_IMAGE_NAME}" "${STARRY_IMAGES_DIR}/${STARRY_IMAGE_NAME}" "" "" ""
    append_artifact_manifest "${manifest}" "ivc-demo" "starry-app" "executable" \
        "usr/bin/ivc-demo" "${IVC_BUILD_DIR}/ivc-demo" "" "" "${IVC_BUILD_DIR}"
    append_artifact_manifest "${manifest}" "ivc-starry-bench" "starry-app" "executable" \
        "usr/bin/ivc-starry-bench" "${IVC_BUILD_DIR}/ivc-starry-bench" "" "" "${IVC_BUILD_DIR}"

    for image_name in zephyr-ivc-demo zephyr-ivc-benchmark; do
        if [[ "${image_name}" == "zephyr-ivc-demo" ]]; then
            role=zephyr-demo
            sample_name=demo
        else
            role=zephyr-benchmark
            sample_name=benchmark
        fi
        build_subdir="objects/zephyr/orangepi-5-plus-ivc-${sample_name}"
        build_dir="${BUILD_DIR}/${build_subdir}"
        entry=$(elf_entry_point "${STAGE_DIR}/guest/zephyr/${image_name}.elf")
        load=$(elf_load_address "${STAGE_DIR}/guest/zephyr/${image_name}.elf")
        append_artifact_manifest "${manifest}" "${image_name}-bin" "${role}" "bin" \
            "guest/zephyr/${image_name}.bin" "${ZEPHYR_IMAGES_DIR}/${image_name}" \
            "${entry}" "${load}" "${build_dir}"
        append_artifact_manifest "${manifest}" "${image_name}-elf" "${role}" "elf" \
            "guest/zephyr/${image_name}.elf" "${ZEPHYR_IMAGES_DIR}/${image_name}.elf" \
            "${entry}" "${load}" "${build_dir}"
        append_artifact_manifest "${manifest}" "${image_name}-dtb" "${role}" "dtb" \
            "guest/zephyr/${image_name}.dtb" "${ZEPHYR_IMAGES_DIR}/${image_name}.dtb" \
            "" "" "${build_dir}"
        append_artifact_manifest "${manifest}" "${image_name}-map" "${role}" "map" \
            "guest/zephyr/${image_name}.map" "${ZEPHYR_IMAGES_DIR}/${image_name}.map" \
            "" "" "${build_dir}"
    done

    (
        cd "${STAGE_DIR}"
        sha256sum "${STAGED_ARTIFACT_PATHS[@]}" artifact-manifest.toml >SHA256SUMS
    )

    success "AXIVC RK3588 payloads are ready in ${STAGE_DIR}"
}

resolve_tgoskits_source
validate_tgoskits_sources
print_build_inputs
build_user_apps
build_zephyr_images
build_starry_image
stage_payloads
