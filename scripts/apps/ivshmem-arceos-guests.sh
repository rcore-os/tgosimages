#!/usr/bin/env bash

set -euo pipefail

if [[ $# -ne 3 || ! $2 =~ ^[0-9a-f]{40}$ ]]; then
    printf 'Usage: %s <TGOSKits checkout> <commit SHA> <output directory>\n' "$0" >&2
    exit 2
fi

source_dir=$(realpath -e -- "$1")
commit=$2
output_dir=$(realpath -m -- "$3")
cd "$source_dir"

if [[ $(git rev-parse HEAD) != "$commit" || -n $(git status --porcelain) ]]; then
    printf 'Expected a clean TGOSKits checkout at %s\n' "$commit" >&2
    exit 1
fi

publisher_config=test-suit/axvisor/qemu/aarch64/ivshmem-mesh/guest-build.toml
export CARGO_TARGET_DIR
CARGO_TARGET_DIR=$(realpath -m -- "${CARGO_TARGET_DIR:-target}")
mkdir -p tmp/axbuild
subscriber_config=$(mktemp "$PWD/tmp/axbuild/ivshmem-subscriber.XXXXXXXX.toml")
trap 'rm -f -- "$subscriber_config"' EXIT

# Keep the subscriber build settings aligned with the publisher used by ivshmem-mix.
grep -Fxq 'package = "arceos-ivshmem-publisher"' "$publisher_config"
sed 's/^package = "arceos-ivshmem-publisher"$/package = "arceos-ivshmem-subscriber"/' \
    "$publisher_config" > "$subscriber_config"
cargo xtask arceos build --config "$publisher_config"
cargo xtask arceos build --config "$subscriber_config"

mkdir -p -- "$output_dir"
for guest in arceos-ivshmem-publisher arceos-ivshmem-subscriber; do
    install -m 0755 "$CARGO_TARGET_DIR/aarch64-unknown-linux-musl/release/$guest.bin" "$output_dir/"
done
