#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")/.."

EXPECTED_VERSION="${1:-}"
PROJECT_VERSIONS="$(awk -F ' = ' '/^[[:space:]]*MARKETING_VERSION = / { gsub(/;/, "", $2); print $2 }' HiZip.xcodeproj/project.pbxproj | sort -u)"

if [[ ! "$EXPECTED_VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
    echo "Usage: $0 X.Y.Z" >&2
    exit 1
fi

if [[ "$PROJECT_VERSIONS" != "$EXPECTED_VERSION" ]]; then
    echo "Version mismatch: project=$PROJECT_VERSIONS expected=$EXPECTED_VERSION" >&2
    exit 1
fi

for changelog in CHANGELOG.md CHANGELOG.en.md; do
    if ! grep -q "^## \[$EXPECTED_VERSION\]" "$changelog"; then
        echo "Missing changelog entry for $EXPECTED_VERSION in $changelog" >&2
        exit 1
    fi
done

echo "Release version is consistent: $EXPECTED_VERSION"
