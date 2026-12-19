#!/bin/bash
# Build from a clean set of Swift sources. No game files, local settings, or
# developer certificates are required. Use an empty folder outside this checkout.
set -euo pipefail
umask 022
export LC_ALL=C
export COPYFILE_DISABLE=1

fail() { printf '%s\n' "$*" >&2; exit 1; }
usage() { fail "Usage: Scripts/build.sh [--app-only] OUTPUT_DIRECTORY"; }
app_only=0
if [[ ${1:-} == --app-only ]]; then app_only=1; shift; fi
[[ $# == 1 && -n $1 && $1 != -* ]] || usage
repo=$(cd -P "$(/usr/bin/dirname "$0")/.." && pwd -P)
name='Skater XL Mac Tools'
program=SkaterXLMacTools
version=0.1.0
image="Skater-XL-Mac-Tools-$version.dmg"

# Resolve symlinks before comparing paths. A new directory needs an existing
# parent, so an invalid path cannot leave a partial tree in the checkout.
if [[ -d $1 ]]; then
    output=$(cd -P "$1" && pwd -P)
else
    parent=$(cd -P "$(/usr/bin/dirname "$1")" && pwd -P) || fail "Missing output parent directory."
    output="$parent/$(/usr/bin/basename "$1")"
fi
case "$output/" in "$repo/"*) fail "Choose a release directory outside the repository." ;; esac
if [[ ! -d $output ]]; then /bin/mkdir "$output"; fi
artifacts=("$name.app")
if (( ! app_only )); then artifacts+=("$image" "$image.sha256"); fi
for item in "${artifacts[@]}"; do
    [[ ! -e "$output/$item" && ! -L "$output/$item" ]] || fail "Refusing to replace $item."
done

stage=$(/usr/bin/mktemp -d /private/tmp/sxl-tools.XXXXXXXX)
trap '/bin/rm -rf "$stage"' EXIT
trap 'exit 1' HUP INT TERM
cd "$stage"
app="payload/$name.app"
contents="$app/Contents"
exe="$contents/MacOS/$program"
/bin/mkdir -p Sources Cache Board.iconset "$contents/MacOS" "$contents/Resources"
for input in "$repo"/Sources/*.swift; do
    [[ -f $input && ! -L $input ]] || fail "Expected regular Swift source files in Sources/."
    /bin/cp -X "$input" Sources/
done
/bin/cp -X "$repo/Scripts/Board.swift" Board.swift
/usr/bin/xcrun swiftc -parse-as-library -O -target arm64-apple-macos13.0 \
    -module-name "$program" -module-cache-path "$stage/Cache" \
    -file-compilation-dir . -file-prefix-map "$stage=." -debug-prefix-map "$stage=." \
    Sources/*.swift -o "$exe"
/usr/bin/xcrun swift -module-cache-path "$stage/Cache" Board.swift Board.iconset
/usr/bin/iconutil -c icns Board.iconset -o "$contents/Resources/Board.icns"
/bin/cat > "$contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>org.sxlmactools.installer</string>
  <key>CFBundleName</key><string>$name</string>
  <key>CFBundleDisplayName</key><string>$name</string>
  <key>CFBundleExecutable</key><string>$program</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$version</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>CFBundleIconFile</key><string>Board.icns</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
/usr/bin/plutil -lint "$contents/Info.plist"
[[ $(/usr/bin/lipo -archs "$exe") == arm64 ]] || fail "Expected a native arm64 executable."
if /usr/bin/grep -aFq -e "$repo" -e "$stage" -e '/Users/' -e '/private/var/folders/' "$exe"; then
    fail "A build or home path is embedded in the executable."
fi
/usr/bin/xattr -cr "$app"
/usr/bin/codesign --force --sign - --timestamp=none "$app"
/usr/bin/codesign --verify --strict --deep "$app"

if (( ! app_only )); then
    /bin/ln -s /Applications payload/Applications
    # Avoid copying any builder-specific extended attributes into the image.
    /usr/bin/hdiutil makehybrid -hfs -hfs-volume-name "$name" -o volume.dmg payload
    /usr/bin/python3 "$repo/Scripts/normalize-hfs.py"
    /usr/bin/hdiutil convert normalized.dmg -format UDZO -o "$image"
    /usr/bin/hdiutil verify "$image"
    /bin/mkdir "$stage/mount"
    /usr/bin/hdiutil attach -readonly -nobrowse -noautoopen -mountpoint "$stage/mount" "$image"
    trap '/usr/bin/hdiutil detach "$stage/mount" && /bin/rm -rf "$stage"' EXIT
    /usr/bin/codesign --verify --strict --deep "$stage/mount/$name.app"
    [[ $(/usr/bin/readlink "$stage/mount/Applications") == /Applications ]] || fail "Invalid Applications link."
    /usr/bin/diff -qr "$app" "$stage/mount/$name.app"
    /usr/bin/hdiutil detach "$stage/mount"
    trap '/bin/rm -rf "$stage"' EXIT
    /usr/bin/shasum -a 256 "$image" > "$image.sha256"
    /usr/bin/shasum -a 256 -c "$image.sha256"
fi
/bin/mv "$app" .
for item in "${artifacts[@]}"; do
    /bin/mv -n "$item" "$output/"
    [[ ! -e $item ]] || fail "Release file already exists: $item"
    printf '%s\n' "$output/$item"
done
