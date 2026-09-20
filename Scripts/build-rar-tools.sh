#!/usr/bin/env bash

set -euo pipefail

cd "$(dirname "$0")/.."

ROOT_DIR="$(pwd)"
OUTPUT_DIR="${1:-$ROOT_DIR/Vendor/RarTools}"
ARCHS_TO_BUILD="${2:-arm64 x86_64}"
DEPLOYMENT_TARGET="${3:-14.0}"
BUILD_ROOT="${4:-${HIZIP_RAR_BUILD_ROOT:-$ROOT_DIR/build/RarTools}}"
XAD_ROOT="$ROOT_DIR/Vendor/XADMaster"
UNIVERSAL_DETECTOR_ROOT="$ROOT_DIR/Vendor/UniversalDetector"
XAD_PROJECT="$XAD_ROOT/XADMaster.xcodeproj"

for path in "$XAD_PROJECT" "$UNIVERSAL_DETECTOR_ROOT/UniversalDetector.xcodeproj"; do
    if [[ ! -e "$path" ]]; then
        echo "Missing vendored RAR tool source: $path" >&2
        exit 1
    fi
done

needs_build() {
    local binary="$1"
    [[ ! -x "$binary" ]] && return 0
    find "$XAD_ROOT" "$UNIVERSAL_DETECTOR_ROOT" -type f -newer "$binary" -print -quit | grep -q .
}

mkdir -p "$OUTPUT_DIR" "$BUILD_ROOT"
read -r -a architectures <<< "$ARCHS_TO_BUILD"

for architecture in "${architectures[@]}"; do
    product_dir="$BUILD_ROOT/$architecture/Release"
    unar_binary="$product_dir/unar"
    lsar_binary="$product_dir/lsar"

    if needs_build "$unar_binary" || needs_build "$lsar_binary"; then
        for target in unar lsar; do
            xcodebuild \
                -project "$XAD_PROJECT" \
                -target "$target" \
                -configuration Release \
                "SYMROOT=$BUILD_ROOT/$architecture" \
                "OBJROOT=$BUILD_ROOT/$architecture/Intermediates" \
                "ARCHS=$architecture" \
                ONLY_ACTIVE_ARCH=YES \
                "MACOSX_DEPLOYMENT_TARGET=$DEPLOYMENT_TARGET" \
                CODE_SIGNING_ALLOWED=NO \
                build
        done
    fi

    [[ -x "$unar_binary" && -x "$lsar_binary" ]] || {
        echo "Failed to build RAR tools for $architecture" >&2
        exit 1
    }
done

staging_dir="$(mktemp -d "$OUTPUT_DIR/.build.XXXXXX")"
trap 'rm -rf "$staging_dir"' EXIT

for tool in unar lsar; do
    slices=()
    for architecture in "${architectures[@]}"; do
        slices+=("$BUILD_ROOT/$architecture/Release/$tool")
    done

    if [[ "${#slices[@]}" -eq 1 ]]; then
        install -m 755 "${slices[0]}" "$staging_dir/$tool"
    else
        lipo -create "${slices[@]}" -output "$staging_dir/$tool"
        chmod 755 "$staging_dir/$tool"
    fi
done

install -m 644 "$XAD_ROOT/LICENSE" "$staging_dir/LICENSE-XADMaster.txt"
(cd "$staging_dir" && shasum -a 256 unar lsar > SHA256SUMS)

install -m 755 "$staging_dir/unar" "$OUTPUT_DIR/unar"
install -m 755 "$staging_dir/lsar" "$OUTPUT_DIR/lsar"
install -m 644 "$staging_dir/LICENSE-XADMaster.txt" "$OUTPUT_DIR/LICENSE-XADMaster.txt"
install -m 644 "$staging_dir/SHA256SUMS" "$OUTPUT_DIR/SHA256SUMS"

echo "Built RAR tools for: ${architectures[*]}"
