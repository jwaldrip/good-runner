#!/bin/sh
# build-pkg.sh <version> <release dir> <out.pkg>
# The release dir holds good-runner, gr-engine, images.manifest and its signature,
# plus gr-vz, macos-recipe.json and macos-tools.img for macOS jobs.
# GR_APP_IDENTITY and GR_PKG_IDENTITY name Developer ID certificates; unset
# builds an unsigned package.
set -eu
version=$1 release=$2 out=$3
packaging=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
. "$packaging/pins.env"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

fetch() { # url sha256 file
  curl -fsSL -o "$3" "$1"
  echo "$2  $3" | shasum -a 256 -c - >/dev/null
}
sign_code() { # path...
  if [ -n "${GR_APP_IDENTITY:-}" ]; then
    codesign --force --options runtime --timestamp --sign "$GR_APP_IDENTITY" "$@"
  fi
}

# Payload: the files install.sh copies into the donor's account.
root="$work/root"
dir="$root/Library/Application Support/Good Runner"
mkdir -p "$dir/node" "$root/Applications"
for file in good-runner gr-engine; do install -m 755 "$release/$file" "$dir/$file"; done
for file in images.manifest images.manifest.sig; do install -m 644 "$release/$file" "$dir/$file"; done
if [ -f "$release/gr-vz" ]; then
  install -m 755 "$release/gr-vz" "$dir/gr-vz"
  for file in macos-recipe.json macos-tools.img; do install -m 644 "$release/$file" "$dir/$file"; done
fi
install -m 755 "$packaging/install.sh" "$dir/install.sh"
install -m 644 "$packaging/pins.env" "$dir/pins.env"
install -m 755 "$packaging/macos/setup-macos-jobs.command" "$dir/Set up macOS jobs.command"
node="node-v$NODE_VERSION-darwin-arm64"
fetch "https://nodejs.org/dist/v$NODE_VERSION/$node.tar.gz" "$NODE_SHA256_darwin_arm64" "$work/node.tar.gz"
tar -xzf "$work/node.tar.gz" -C "$work" "$node/bin/node" "$node/LICENSE"
# Node arrives signed by its own project with the entitlements its JIT needs.
install -m 755 "$work/$node/bin/node" "$dir/node/node"
install -m 644 "$work/$node/LICENSE" "$dir/node/LICENSE"

make_app() { # name script
  app="$root/Applications/$1.app/Contents"
  mkdir -p "$app/MacOS" "$app/Resources"
  install -m 755 "$2" "$app/MacOS/run"
  cp "$work/icon.icns" "$app/Resources/icon.icns"
  cat > "$app/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>run</string>
<key>CFBundleIdentifier</key><string>dev.goodrunner.$3</string>
<key>CFBundleName</key><string>$1</string>
<key>CFBundleIconFile</key><string>icon</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>$version</string>
<key>LSUIElement</key><true/>
</dict></plist>
EOF
}
iconset="$work/icon.iconset"
mkdir -p "$iconset"
for size in 16 32 128 256 512; do
  sips -z $size $size "$packaging/../brand/avatar.png" --out "$iconset/icon_${size}x${size}.png" >/dev/null
  sips -z $((size * 2)) $((size * 2)) "$packaging/../brand/avatar.png" --out "$iconset/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$iconset" -o "$work/icon.icns"
make_app 'Set up Good Runner' "$packaging/macos/set-up" setup
make_app 'Uninstall Good Runner' "$packaging/macos/uninstall" uninstall

sign_code "$dir/good-runner" "$dir/gr-engine"
# gr-vz keeps the virtualization entitlement it was signed with.
if [ -n "${GR_APP_IDENTITY:-}" ] && [ -f "$dir/gr-vz" ]; then
  codesign --force --options runtime --timestamp --preserve-metadata=entitlements --sign "$GR_APP_IDENTITY" "$dir/gr-vz"
fi
sign_code "$root/Applications/Set up Good Runner.app" "$root/Applications/Uninstall Good Runner.app"

scripts="$work/scripts"
mkdir -p "$scripts"
install -m 755 "$packaging/macos/postinstall" "$scripts/postinstall"

parts="$work/parts"
mkdir -p "$parts"
# App bundles must stay where they are put, not follow a copy found elsewhere.
pkgbuild --analyze --root "$root" "$work/components.plist" >/dev/null
# Some Xcode versions write the key and some don't; -replace handles both.
for index in 0 1; do plutil -replace "$index.BundleIsRelocatable" -bool NO "$work/components.plist"; done
pkgbuild --root "$root" --component-plist "$work/components.plist" --scripts "$scripts" \
  --identifier dev.goodrunner.agent --version "$version" --install-location / "$parts/agent.pkg" >/dev/null

option() { # id file marker
  mkdir -p "$work/$2/Library/Application Support/Good Runner/options"
  touch "$work/$2/Library/Application Support/Good Runner/options/$3"
  pkgbuild --root "$work/$2" --identifier "$1" --version "$version" --install-location / "$parts/$2.pkg" >/dev/null
}
option dev.goodrunner.bare bare bare-metal
option dev.goodrunner.macosjobs macosjobs macos-jobs

fetch "https://github.com/apple/container/releases/download/$APPLE_CONTAINER_VERSION/container-$APPLE_CONTAINER_VERSION-installer-signed.pkg" \
  "$APPLE_CONTAINER_SHA256" "$parts/container.pkg"

resources="$work/resources"
mkdir -p "$resources"
cp "$packaging/macos/welcome.html" "$resources/welcome.html"
cp "$packaging/../LICENSE" "$resources/license.txt"
if [ -n "${GR_PKG_IDENTITY:-}" ]; then
  productbuild --distribution "$packaging/macos/distribution.xml" --resources "$resources" --package-path "$parts" --sign "$GR_PKG_IDENTITY" --timestamp "$out"
else
  productbuild --distribution "$packaging/macos/distribution.xml" --resources "$resources" --package-path "$parts" "$out"
fi
