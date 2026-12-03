#!/usr/bin/env bash
set -euo pipefail

target=$1
arch=$2
version=$(cargo metadata --locked --no-deps --format-version 1 | python3 -c 'import json, sys; print(next(p["version"] for p in json.load(sys.stdin)["packages"] if p["name"] == "rc-app"))')
if [[ ${GITHUB_REF_TYPE:-} == tag && $GITHUB_REF_NAME != "v$version" ]]; then
  echo "The tag $GITHUB_REF_NAME does not match version $version" >&2
  exit 1
fi

archive="$PWD/CrabCraft-$version-macos-$arch.zip"
staging=$(mktemp -d)
trap 'rm -r "$staging"' EXIT
app="$staging/CrabCraft.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$staging/CrabCraft.iconset"
binary="$app/Contents/MacOS/crabcraft"
install -m 755 "target/$target/release/crabcraft" "$binary"
python3 scripts/copy_notices.py "$app/Contents/Resources"

for size in 16 32 128 256 512; do
  sips -z "$size" "$size" assets/icon.png --out "$staging/CrabCraft.iconset/icon_${size}x${size}.png" >/dev/null
  pixels=$((size * 2))
  sips -z "$pixels" "$pixels" assets/icon.png --out "$staging/CrabCraft.iconset/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$staging/CrabCraft.iconset" -o "$app/Contents/Resources/CrabCraft.icns"

python3 - "$app/Contents/Info.plist" "$version" <<'PYTHON'
import plistlib
import sys

path, version = sys.argv[1:]
with open(path, "wb") as plist:
    plistlib.dump({
        "CFBundleDevelopmentRegion": "en",
        "CFBundleExecutable": "crabcraft",
        "CFBundleIconFile": "CrabCraft.icns",
        "CFBundleIdentifier": "io.github.rafaelmendes1407.crabcraft",
        "CFBundleInfoDictionaryVersion": "6.0",
        "CFBundleName": "CrabCraft",
        "CFBundlePackageType": "APPL",
        "CFBundleShortVersionString": version.split("-", 1)[0],
        "CFBundleVersion": version.split("-", 1)[0],
        "NSHighResolutionCapable": True,
    }, plist)
PYTHON

plutil -lint "$app/Contents/Info.plist"
codesign --force --sign - "$app"
codesign --verify --strict "$app"
ditto -c -k --keepParent "$app" "$archive"
ditto -x -k "$archive" "$staging/extracted"
packaged="$staging/extracted/CrabCraft.app"
actual_arch=$(lipo "$packaged/Contents/MacOS/crabcraft" -archs)
if [[ $actual_arch != "$arch" ]]; then
  echo "Packaged executable has architecture $actual_arch, expected $arch" >&2
  exit 1
fi
codesign --verify --strict "$packaged"
"$packaged/Contents/MacOS/crabcraft" --version | grep -Fx "CrabCraft $version"
