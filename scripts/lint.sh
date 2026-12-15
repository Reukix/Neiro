#!/bin/sh
# The lint CI runs, for local use too: the SwiftLint pinned in .swiftlint.yml, strict (a warning fails).
# SwiftLint itself only warns about another version, so this refuses it.
set -eu
cd "$(dirname "$0")/.."
want="$(awk '/^swiftlint_version:/ {print $2}' .swiftlint.yml)"
have="$(swiftlint version 2>/dev/null || true)"
if [ "$have" != "$want" ]; then
    echo "SwiftLint $want is needed (.swiftlint.yml), found ${have:-none}." >&2
    echo "Install that version, or move the pin and CI with it." >&2
    exit 1
fi
exec swiftlint lint --strict "$@"
