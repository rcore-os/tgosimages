#!/usr/bin/env bash

set -euo pipefail

SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" >/dev/null 2>&1 && pwd -P)
ROOT_DIR=$(cd "${SCRIPT_DIR}/../.." && pwd -P)
source "${ROOT_DIR}/scripts/lib/build-paths.sh"
build_paths_init "$ROOT_DIR"

source "${SCRIPT_DIR}/../lib/utils.sh"

STARRY_REPO_URL="${STARRY_REPO_URL:-https://github.com/rcore-os/tgoskits.git}"
STARRY_REF="${STARRY_REF:-dev}"
STARRY_SRC_DIR="${STARRY_SRC_DIR:-${BUILD_DIR}/tgoskits-starry}"
STARRY_SOURCE_MODE="${STARRY_SOURCE_MODE:-managed}"
STARRY_TARGET_DIR_WAS_SET=0
[[ -z "${STARRY_TARGET_DIR+x}" ]] || STARRY_TARGET_DIR_WAS_SET=1
STARRY_TARGET_DIR="${STARRY_TARGET_DIR:-}"
if [[ -z "${STARRY_TARGET_DIR}" && -n "${CARGO_TARGET_DIR:-}" ]]; then
    STARRY_TARGET_DIR="${CARGO_TARGET_DIR}"
    STARRY_TARGET_DIR_WAS_SET=1
fi
STARRY_IMAGES_DIR="${ROOT_DIR}/IMAGES/starry"
STARRY_RELEASE_IMAGES_DIR="${ROOT_DIR}/IMAGES/orangepi-5-plus-starry"
STARRY_IMAGE_NAME="orangepi-5-plus"
STARRY_CONFIG="os/StarryOS/configs/board/orangepi-5-plus.toml"
STARRY_DEFAULT_CONFIG="${STARRY_CONFIG}"
STARRY_DEFAULT_PRESET="orangepi-5-plus"
STARRY_CONFIG_WAS_SET=0
STARRY_BUILD_CONFIG=""
STARRY_BUILD_PRESET=""
STARRY_LOG="${STARRY_LOG:-}"
STARRY_ARGS=()
STARRY_TEMP_CONFIG=""
STARRY_TEMP_CONFIG_DIR=""
STARRY_SOURCE_COMMIT=""
STARRY_SOURCE_WORKTREE=""

starry_usage() {
    cat <<'EOF'
Build a StarryOS guest kernel from tgoskits

Usage:
  scripts/os/starry.sh orangepi-5-plus [options]
  scripts/os/starry.sh clean [options]

Options:
  --repo-url <url>             tgoskits repository URL
  --ref <commit-or-ref>        tgoskits commit/ref (default: dev)
  --src-dir <dir>              source checkout (default: build/tgoskits-starry)
  --source-mode <managed|local>
                               Prepare the checkout, or use local source exactly
  --target-dir <dir>           Cargo target directory (local mode uses <build>/starry-local-target)
  --config <path>              config path relative to tgoskits; if omitted, use the
                               legacy board config when present, otherwise the built-in
                               orangepi-5-plus preset
  --images-dir <dir>           guest-layout output directory
  --release-images-dir <dir>   independent release staging directory
  --image-name <name>          output image name
  --log <level>                temporary log level override for this build

Unknown options are passed to `cargo xtask starry build`.
EOF
}

starry_parse_args() {
    while [[ $# -gt 0 ]]; do
        case "$1" in
            --repo-url)
                STARRY_REPO_URL="$2"
                shift 2
                ;;
            --ref)
                STARRY_REF="$2"
                shift 2
                ;;
            --src-dir)
                STARRY_SRC_DIR="$2"
                shift 2
                ;;
            --source-mode)
                STARRY_SOURCE_MODE="$2"
                shift 2
                ;;
            --target-dir)
                STARRY_TARGET_DIR="$2"
                STARRY_TARGET_DIR_WAS_SET=1
                shift 2
                ;;
            --config|-c)
                STARRY_CONFIG="$2"
                STARRY_CONFIG_WAS_SET=1
                shift 2
                ;;
            --images-dir)
                STARRY_IMAGES_DIR="$2"
                shift 2
                ;;
            --release-images-dir)
                STARRY_RELEASE_IMAGES_DIR="$2"
                shift 2
                ;;
            --image-name)
                STARRY_IMAGE_NAME="$2"
                shift 2
                ;;
            --log)
                STARRY_LOG="$2"
                shift 2
                ;;
            *)
                STARRY_ARGS+=("$1")
                shift
                ;;
        esac
    done
}

starry_write_release_metadata() {
    local image_path="$1"
    local output_dir="$2"
    local source_commit="$3"
    local source_worktree="$4"

    mkdir -p "${output_dir}"
    install -m 0644 "${image_path}" "${output_dir}/${STARRY_IMAGE_NAME}"
    (
        cd "${output_dir}"
        sha256sum "${STARRY_IMAGE_NAME}" > SHA256SUMS
    )
    cat > "${output_dir}/manifest.toml" <<EOF
schema_version = 1
os = "starry"
platform = "orangepi-5-plus"
arch = "aarch64"
image = "${STARRY_IMAGE_NAME}"
source_repository = "${STARRY_REPO_URL}"
source_ref = "${STARRY_REF}"
source_commit = "${source_commit}"
source_dirty = $([[ "${source_worktree}" == "dirty" ]] && printf true || printf false)
source_mode = "${STARRY_SOURCE_MODE}"
build_config = "${STARRY_BUILD_CONFIG}"
build_preset = "${STARRY_BUILD_PRESET}"
build_log = "${STARRY_LOG}"
EOF
}

starry_uses_implicit_default_config() {
    [[ "${STARRY_CONFIG_WAS_SET}" -eq 0 && "${STARRY_CONFIG}" == "${STARRY_DEFAULT_CONFIG}" ]]
}

starry_select_build_input() {
    local config_path="$1"

    STARRY_BUILD_PRESET=""
    STARRY_BUILD_CONFIG="${STARRY_CONFIG}"
    if [[ -f "${config_path}" ]]; then
        info "STARRY_BUILD_CONFIG=${STARRY_BUILD_CONFIG}"
        return 0
    fi
    if starry_uses_implicit_default_config; then
        STARRY_BUILD_PRESET="${STARRY_DEFAULT_PRESET}"
        STARRY_BUILD_CONFIG="preset:${STARRY_BUILD_PRESET}"
        info "Legacy StarryOS config absent; using built-in preset ${STARRY_BUILD_PRESET}"
        info "STARRY_BUILD_CONFIG=${STARRY_BUILD_CONFIG}"
        return 0
    fi
    die "StarryOS build config not found: ${config_path}"
}

starry_checkout_source_ref() {
    case "${STARRY_REF}" in
        dev)
            info "Fetching latest tgoskits dev branch"
            git -C "${STARRY_SRC_DIR}" fetch --quiet --no-tags --depth=1 origin dev
            ;;
        *)
            info "Fetching tgoskits ref ${STARRY_REF}"
            git -C "${STARRY_SRC_DIR}" fetch --quiet --no-tags --depth=1 origin "${STARRY_REF}"
            ;;
    esac
}

starry_prepare_source() {
    local patch_dir=/nonexistent-tgos-patches
    local source_top

    case "${STARRY_SOURCE_MODE}" in
        managed|local) ;;
        *) die "Unknown Starry source mode: ${STARRY_SOURCE_MODE}" ;;
    esac
    if [[ "${STARRY_SOURCE_MODE}" == "local" ]]; then
        source_top=$(git -C "${STARRY_SRC_DIR}" rev-parse --show-toplevel 2>/dev/null) ||
            die "Local Starry source is not a Git checkout: ${STARRY_SRC_DIR}"
        STARRY_SRC_DIR=$(cd "${source_top}" && pwd -P)
        STARRY_TARGET_DIR="${STARRY_TARGET_DIR:-${BUILD_DIR}/starry-local-target}"
        info "Using local TGOSKits source exactly: ${STARRY_SRC_DIR}"
    else
        clone_repository "${STARRY_REPO_URL}" "${STARRY_SRC_DIR}" || return
        if git -C "${STARRY_SRC_DIR}" remote get-url origin >/dev/null 2>&1; then
            git -C "${STARRY_SRC_DIR}" remote set-url origin "${STARRY_REPO_URL}" || return
        else
            git -C "${STARRY_SRC_DIR}" remote add origin "${STARRY_REPO_URL}" || return
        fi
        starry_checkout_source_ref || return
        local checkout_commit
        checkout_commit=$(git -C "${STARRY_SRC_DIR}" rev-parse --verify 'FETCH_HEAD^{commit}') ||
            return
        if [[ "${STARRY_CONFIG}" == "${STARRY_DEFAULT_CONFIG}" ]] &&
           { [[ "${STARRY_CONFIG_WAS_SET}" -eq 1 ]] ||
             git -C "${STARRY_SRC_DIR}" cat-file -e \
                 "${checkout_commit}:${STARRY_CONFIG}" 2>/dev/null; }; then
            patch_dir="${ROOT_DIR}/patches/starry"
        fi
        prepare_patched_source "${STARRY_SRC_DIR}" "${checkout_commit}" "${patch_dir}" || return
    fi

    if [[ -n "${STARRY_TARGET_DIR}" ]]; then
        [[ "${STARRY_TARGET_DIR}" == /* ]] ||
            STARRY_TARGET_DIR="${STARRY_SRC_DIR}/${STARRY_TARGET_DIR}"
        STARRY_TARGET_DIR=$(realpath -m -- "${STARRY_TARGET_DIR}")
    fi
}

starry_record_source_state() {
    STARRY_SOURCE_COMMIT=$(git -C "${STARRY_SRC_DIR}" rev-parse HEAD) ||
        die "Cannot resolve Starry source commit: ${STARRY_SRC_DIR}"
    if [[ -n "$(git -C "${STARRY_SRC_DIR}" status --short --untracked-files=normal -- \
        . ':(exclude).patch_stamps')" ]]; then
        STARRY_SOURCE_WORKTREE=dirty
    else
        STARRY_SOURCE_WORKTREE=clean
    fi
    info "STARRY_SOURCE_MODE=${STARRY_SOURCE_MODE}"
    info "STARRY_SOURCE_DIR=${STARRY_SRC_DIR}"
    info "STARRY_SOURCE_REF=${STARRY_REF}"
    info "STARRY_SOURCE_COMMIT=${STARRY_SOURCE_COMMIT}"
    info "STARRY_SOURCE_WORKTREE=${STARRY_SOURCE_WORKTREE}"
    [[ -z "${STARRY_TARGET_DIR}" ]] || info "STARRY_TARGET_DIR=${STARRY_TARGET_DIR}"
}

starry_config_for_build() {
    local config_path="$1"

    if [[ -n "${STARRY_BUILD_PRESET}" ]]; then
        if [[ -z "${STARRY_LOG}" ]]; then
            return 0
        fi
        [[ -n "${STARRY_TEMP_CONFIG}" ]] ||
            die "Temporary Starry config path is not initialized"
        printf 'log = "%s"\n' "${STARRY_LOG}" > "${STARRY_TEMP_CONFIG}"
        printf '%s\n' "${STARRY_TEMP_CONFIG}"
        return 0
    fi
    if [[ -z "${STARRY_LOG}" ]]; then
        printf '%s\n' "${STARRY_CONFIG}"
        return 0
    fi

    [[ -n "${STARRY_TEMP_CONFIG}" ]] ||
        die "Temporary Starry config path is not initialized"
    awk -v level="${STARRY_LOG}" '
        BEGIN { replaced = 0 }
        /^[[:space:]]*log[[:space:]]*=/ {
            print "log = \"" level "\"";
            replaced = 1;
            next;
        }
        { print }
        END {
            if (!replaced)
                print "log = \"" level "\"";
        }
    ' "${config_path}" > "${STARRY_TEMP_CONFIG}"
    printf '%s\n' "${STARRY_TEMP_CONFIG}"
}

starry_build() {
    local config_path
    local build_config
    local artifact_path
    local artifact_candidate
    local artifact_root
    local source_commit
    local build_cmd
    starry_prepare_source
    starry_record_source_state

    config_path="${STARRY_SRC_DIR}/${STARRY_CONFIG}"
    starry_select_build_input "${config_path}"
    if [[ -n $STARRY_LOG ]]; then
        STARRY_TEMP_CONFIG_DIR=$(mktemp -d "${BUILD_DIR}/.tgosimages-starry.XXXXXX")
        if [[ -n "${STARRY_BUILD_PRESET}" ]]; then
            STARRY_TEMP_CONFIG="${STARRY_TEMP_CONFIG_DIR}/preset-log.toml"
        else
            STARRY_TEMP_CONFIG="${STARRY_TEMP_CONFIG_DIR}/$(basename -- "$config_path")"
        fi
        trap 'rm -rf -- "$STARRY_TEMP_CONFIG_DIR"' EXIT
    fi
    build_config="$(starry_config_for_build "${config_path}")"

    build_cmd=(build_cargo)
    if [[ "${STARRY_SOURCE_MODE}" == "local" ]]; then
        build_cmd+=(--locked)
    fi
    build_cmd+=(xtask starry build)
    if [[ -n "${STARRY_BUILD_PRESET}" ]]; then
        build_cmd+=(--preset "${STARRY_BUILD_PRESET}")
        if [[ -n "${build_config}" ]]; then
            build_cmd+=(--config "${build_config}")
        fi
    else
        build_cmd+=(-c "${build_config}")
    fi
    build_cmd+=("${STARRY_ARGS[@]}")
    ensure_musl_toolchain aarch64
    info "Building StarryOS from ${STARRY_REF} at ${STARRY_SOURCE_COMMIT} (${STARRY_SOURCE_WORKTREE})"
    info "EXEC: ${build_cmd[*]}"
    (
        cd "${STARRY_SRC_DIR}"
        [[ -z "${STARRY_TARGET_DIR}" ]] || export CARGO_TARGET_DIR="${STARRY_TARGET_DIR}"
        if [[ "${STARRY_SOURCE_MODE}" == "local" ]] &&
           { [[ -n "${STARRY_BUILD_PRESET}" ]] || [[ -n "${STARRY_TEMP_CONFIG}" ]]; }; then
            export AXBUILD_NO_SNAPSHOT=1
        fi
        "${build_cmd[@]}"
    )
    if [[ -n "${STARRY_LOG}" ]]; then
        rm -rf -- "${STARRY_TEMP_CONFIG_DIR}"
        STARRY_TEMP_CONFIG_DIR=""
        trap - EXIT
    fi

    local -a artifact_roots=()
    if [[ "${STARRY_SOURCE_MODE}" == "local" || ${STARRY_TARGET_DIR_WAS_SET} -eq 1 ]]; then
        [[ -n "${STARRY_TARGET_DIR}" ]] ||
            die "Starry local/target-dir build requires CARGO_TARGET_DIR"
        artifact_roots=("${STARRY_TARGET_DIR}")
    else
        artifact_roots=("${STARRY_SRC_DIR}/target")
    fi
    artifact_path=""
    for artifact_root in "${artifact_roots[@]}"; do
        for artifact_candidate in \
            "${artifact_root}/aarch64-unknown-none-softfloat/release/starryos.bin" \
            "${artifact_root}/aarch64-unknown-linux-musl/release/starryos.bin"; do
            if [[ -f "${artifact_candidate}" ]]; then
                artifact_path="${artifact_candidate}"
                break 2
            fi
        done
    done
    [[ -n "${artifact_path}" ]] ||
        die "StarryOS build artifact not found under aarch64-unknown-{none-softfloat,linux-musl}/release"
    source_commit="${STARRY_SOURCE_COMMIT}"

    mkdir -p "${STARRY_IMAGES_DIR}"
    install -m 0644 "${artifact_path}" "${STARRY_IMAGES_DIR}/${STARRY_IMAGE_NAME}"
    success "StarryOS guest image: ${STARRY_IMAGES_DIR}/${STARRY_IMAGE_NAME}"

    if [[ -n "${STARRY_RELEASE_IMAGES_DIR}" ]]; then
        starry_write_release_metadata "${artifact_path}" "${STARRY_RELEASE_IMAGES_DIR}" \
            "${source_commit}" "${STARRY_SOURCE_WORKTREE}"
        success "StarryOS release staging: ${STARRY_RELEASE_IMAGES_DIR}"
    fi
}

starry_clean() {
    info "Removing StarryOS image outputs"
    rm -rf "${STARRY_IMAGES_DIR}"
    if [[ -n "${STARRY_RELEASE_IMAGES_DIR}" ]]; then
        rm -rf "${STARRY_RELEASE_IMAGES_DIR}"
    fi
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
    cmd="${1:-}"
    shift || true

    case "${cmd}" in
        ""|-h|--help|help)
            starry_usage
            exit 0
            ;;
        orangepi-5-plus)
            starry_parse_args "$@"
            starry_build
            ;;
        clean)
            starry_parse_args "$@"
            starry_clean
            ;;
        *)
            die "Unknown StarryOS target: ${cmd}"
            ;;
    esac
fi
