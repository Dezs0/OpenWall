#!/usr/bin/env bash
# Compiles the Metal source embedded in ShaderSource.swift so shader errors fail CI
# instead of showing up at runtime. Needs Xcode (xcrun metal).
set -euo pipefail
cd "$(dirname "$0")/.."
TMP="$(mktemp -d)"
sed -n '/^\/\/ BEGIN METAL$/,/^\/\/ END METAL$/p' Sources/OpenWall/ShaderSource.swift > "$TMP/wallpapers.metal"
if ! grep -q "fragment" "$TMP/wallpapers.metal"; then
    echo "No Metal source found between the BEGIN/END markers" >&2
    exit 1
fi
xcrun -sdk macosx metal -c "$TMP/wallpapers.metal" -o "$TMP/wallpapers.air"
echo "Shaders compiled OK"
