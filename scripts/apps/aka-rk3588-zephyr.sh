#!/usr/bin/env bash

set -euo pipefail

SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" >/dev/null 2>&1 && pwd -P)
TGOSIMAGES_ROOT=$(cd "${SCRIPT_DIR}/../.." && pwd -P)
source "${TGOSIMAGES_ROOT}/scripts/lib/utils.sh"
AKA_REPO_URL="${AKA_RK3588_REPO_URL:-https://github.com/bullhh/aka-rk3588.git}"
AKA_REF_WAS_SET=0
[[ -z "${AKA_RK3588_REF+x}" ]] || AKA_REF_WAS_SET=1
AKA_REF="${AKA_RK3588_REF:-dual}"
AKA_DIR="${AKA_RK3588_DIR:-}"
AKA_SOURCE_MODE=""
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
TGOSKITS_MODULE_DIR=""
FORWARD_ARGS=()
CLONED=0

usage() {
    cat <<'EOF'
Build the aka-rk3588 Zephyr controller with this TGOSImages checkout.

Usage:
  scripts/apps/aka-rk3588-zephyr.sh [options] [Zephyr options]

Options:
  --aka-dir <path>       Use this aka-rk3588 checkout
  --aka-repo-url <url>   Repository used only when aka-rk3588 is absent
  --aka-ref <ref>        Ref for a fresh clone (default: dual)
  --tgoskits-repo-url <url>
                         TGOSKits repository or local path for a managed checkout
  --tgoskits-ref <ref>   TGOSKits ref for a managed checkout (default: dev)
  --tgoskits-src-dir <path>
                         Use this TGOSKits checkout exactly; do not fetch,
                         reset, checkout, or patch it
  -h, --help             Show this help

Resolution order:
  1. --aka-dir
  2. AKA_RK3588_DIR
  3. sibling directory ../aka-rk3588
  4. clone --aka-ref into ../aka-rk3588

The upstream default branch is not a migrated AKA ref: it does not contain
zephyr/orangepi_robot_control. A fresh clone defaults to the public dual ref,
which is only usable after the TGOSKits port has been published there; otherwise
choose another migrated ref. The application must enable CONFIG_TGOS_IVC.
An existing aka-rk3588 checkout is used exactly and is never pulled, switched,
reset, or cleaned.

TGOSKits follows the same path semantics as scripts/apps/ivc-rk3588.sh:
--tgoskits-src-dir (or TGOSKITS_SRC_DIR) is used exactly without mutation;
otherwise BUILD_DIR/tgoskits-starry-ivc is prepared at TGOSKITS_REF.
Unrecognized options are passed to scripts/os/zephyr.sh.
EOF
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --aka-dir)
            [[ $# -ge 2 ]] || { error "--aka-dir needs a path"; exit 2; }
            AKA_DIR="$2"
            shift 2
            ;;
        --aka-repo-url)
            [[ $# -ge 2 ]] || { error "--aka-repo-url needs a URL"; exit 2; }
            AKA_REPO_URL="$2"
            shift 2
            ;;
        --aka-ref)
            [[ $# -ge 2 ]] || { error "--aka-ref needs a ref"; exit 2; }
            AKA_REF="$2"
            AKA_REF_WAS_SET=1
            shift 2
            ;;
        --tgoskits-repo-url)
            [[ $# -ge 2 ]] || { error "--tgoskits-repo-url needs a URL or path"; exit 2; }
            TGOSKITS_REPO_URL="$2"
            shift 2
            ;;
        --tgoskits-ref)
            [[ $# -ge 2 ]] || { error "--tgoskits-ref needs a ref"; exit 2; }
            TGOSKITS_REF="$2"
            TGOSKITS_REF_WAS_SET=1
            shift 2
            ;;
        --tgoskits-src-dir)
            [[ $# -ge 2 ]] || { error "--tgoskits-src-dir needs a path"; exit 2; }
            TGOSKITS_SRC_DIR="$2"
            TGOSKITS_SRC_DIR_WAS_SET=1
            shift 2
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        *)
            FORWARD_ARGS+=("$1")
            shift
            ;;
    esac
done

[[ -n "${AKA_REF}" ]] ||
    die "AKA ref must not be empty; select a ref containing zephyr/orangepi_robot_control"
[[ -n "${TGOSKITS_REF}" ]] || die "TGOSKITS ref must not be empty"

if [[ -z "${AKA_DIR}" ]]; then
    AKA_DIR="${TGOSIMAGES_ROOT}/../aka-rk3588"
fi

if [[ ! -e "${AKA_DIR}" ]]; then
    info "aka-rk3588 is absent; cloning ${AKA_REPO_URL} to ${AKA_DIR}"
    git clone "${AKA_REPO_URL}" "${AKA_DIR}"
    CLONED=1
fi

AKA_SOURCE_TOP=$(git -C "${AKA_DIR}" rev-parse --show-toplevel 2>/dev/null) || {
    error "${AKA_DIR} exists but is not a Git checkout"
    exit 1
}
AKA_DIR=$(cd "${AKA_SOURCE_TOP}" && pwd -P)
if [[ ${CLONED} -eq 1 && -n "${AKA_REF}" ]]; then
    git -C "${AKA_DIR}" checkout "${AKA_REF}"
    AKA_SOURCE_MODE=managed
elif [[ ${CLONED} -eq 0 && ${AKA_REF_WAS_SET} -eq 1 ]]; then
    AKA_SOURCE_MODE=local
    info "NOTE: ignoring --aka-ref for existing checkout; local state is preserved"
else
    AKA_SOURCE_MODE=local
fi
AKA_ACTUAL_REF=$(git -C "${AKA_DIR}" symbolic-ref --quiet --short HEAD ||
    git -C "${AKA_DIR}" rev-parse --short HEAD)

APP_DIR="${AKA_DIR}/zephyr/orangepi_robot_control"
if [[ ! -f "${APP_DIR}/CMakeLists.txt" ]]; then
    error "Zephyr robot application not found: ${APP_DIR}"
    error "The selected AKA checkout/ref is not migrated; choose a checkout or ref containing zephyr/orangepi_robot_control"
    exit 1
fi
if ! grep -Eq '^[[:space:]]*CONFIG_TGOS_IVC=y[[:space:]]*$' "${APP_DIR}/prj.conf" 2>/dev/null; then
    error "AKA Zephyr application is not migrated to the TGOSKits module: ${APP_DIR}"
    error "Choose an AKA checkout/ref whose prj.conf enables CONFIG_TGOS_IVC"
    exit 1
fi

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
        info "Using explicit TGOSKITS checkout without fetch, reset, checkout, or patch: ${TGOSKITS_SRC_DIR}"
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

resolve_tgoskits_source

TGOSKITS_MODULE_DIR="${TGOSKITS_SRC_DIR}/apps/zephyr/ivshmem"
[[ -d "${TGOSKITS_MODULE_DIR}" ]] ||
    die "TGOSKits Zephyr module root not found: ${TGOSKITS_MODULE_DIR}"
[[ -f "${TGOSKITS_MODULE_DIR}/module.yml" ||
    -f "${TGOSKITS_MODULE_DIR}/zephyr/module.yml" ]] ||
    die "TGOSKits Zephyr module metadata not found under ${TGOSKITS_MODULE_DIR}"

info "TGOSIMAGES_DIR=${TGOSIMAGES_ROOT}"
info "AKA_RK3588_SOURCE_MODE=${AKA_SOURCE_MODE}"
info "AKA_RK3588_DIR=${AKA_DIR}"
info "AKA_RK3588_REF=${AKA_ACTUAL_REF}"
info "AKA_RK3588_COMMIT=$(git -C "${AKA_DIR}" rev-parse --short HEAD)"
if [[ -n "$(git -C "${AKA_DIR}" status --short)" ]]; then
    info "AKA_RK3588_WORKTREE=dirty (building local files without changing them)"
else
    info "AKA_RK3588_WORKTREE=clean"
fi

info "TGOSKITS_REPO_URL=${TGOSKITS_REPO_URL}"
info "TGOSKITS_REF=${TGOSKITS_REF}"
info "TGOSKITS_SOURCE_MODE=${TGOSKITS_SOURCE_MODE}"
info "TGOSKITS_SRC_DIR=${TGOSKITS_SRC_DIR}"
info "TGOSKITS_MODULE_DIR=${TGOSKITS_MODULE_DIR}"
info "TGOSKITS_COMMIT=${TGOSKITS_COMMIT}"
if [[ "${TGOSKITS_WORKTREE}" == "dirty" ]]; then
    warn "TGOSKITS_WORKTREE=dirty (building exact local files without changing them)"
else
    info "TGOSKITS_WORKTREE=clean"
fi

exec "${TGOSIMAGES_ROOT}/scripts/os/zephyr.sh" orangepi-5-plus \
    --app "${APP_DIR}" --extra-module "${TGOSKITS_MODULE_DIR}" \
    "${FORWARD_ARGS[@]}"
