# Source this from the build and test scripts. A VFS overlay handles a duplicate
# module declaration in some mixed Command Line Tools installs without editing the SDK.
export MACOSX_DEPLOYMENT_TARGET="$(/usr/libexec/PlistBuddy -c 'Print :LSMinimumSystemVersion' "$(dirname "${BASH_SOURCE[0]}")/Info.plist")"
cache="${TMPDIR:-/tmp}/meeting-swift-build-v2"
mkdir -p "$cache"
export CLANG_MODULE_CACHE_PATH="$cache"
swift_flags=(-swift-version 5 -module-cache-path "$cache")
dev="$(xcode-select -p)"
inc="$dev/usr/include/swift"
if test -f "$inc/bridging.modulemap" && test -f "$inc/module.modulemap" && grep -q 'module SwiftBridging' "$inc/bridging.modulemap" && grep -q 'module SwiftBridging' "$inc/module.modulemap"; then
 printf '// Duplicate module declaration hidden only for this build.\n' > "$cache/empty.modulemap"
 printf '{"version":0,"roots":[{"type":"file","name":"%s/module.modulemap","external-contents":"%s/empty.modulemap"}]}' "$inc" "$cache" > "$cache/toolchain.yaml"
 swift_flags+=(-vfsoverlay "$cache/toolchain.yaml" -Xcc -ivfsoverlay -Xcc "$cache/toolchain.yaml")
fi
