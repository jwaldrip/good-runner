#!/bin/sh
# build-deb.sh <amd64|arm64> <version> <release dir> <out.deb>
# The release dir holds good-runner, gr-engine, images.manifest and its signature.
set -eu
arch=$1 version=$2 release=$3 out=$4
packaging=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
. "$packaging/pins.env"
case "$arch" in
  amd64) node_arch=x64; node_sha=$NODE_SHA256_linux_x64 ;;
  arm64) node_arch=arm64; node_sha=$NODE_SHA256_linux_arm64 ;;
  *) echo "unknown architecture: $arch" >&2; exit 2 ;;
esac
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
root="$work/root"
lib="$root/usr/lib/good-runner"
mkdir -p "$lib/node" "$root/DEBIAN" "$root/usr/share/applications" "$root/usr/share/pixmaps" "$root/usr/share/doc/good-runner"

for file in good-runner gr-engine; do install -m 755 "$release/$file" "$lib/$file"; done
for file in images.manifest images.manifest.sig; do install -m 644 "$release/$file" "$lib/$file"; done
install -m 644 "$packaging/pins.env" "$lib/pins.env"
install -m 755 "$packaging/install.sh" "$packaging/linux/open-setup" "$packaging/linux/allow-no-sandbox" "$lib/"

fetch() { # url sha256 file
  curl -fsSL -o "$3" "$1"
  echo "$2  $3" | sha256sum -c - >/dev/null
}
node="node-v$NODE_VERSION-linux-$node_arch"
fetch "https://nodejs.org/dist/v$NODE_VERSION/$node.tar.gz" "$node_sha" "$work/node.tar.gz"
tar -xzf "$work/node.tar.gz" -C "$work" "$node/bin/node" "$node/LICENSE"
install -m 755 "$work/$node/bin/node" "$lib/node/node"
install -m 644 "$work/$node/LICENSE" "$root/usr/share/doc/good-runner/LICENSE.node"

if [ "$arch" = amd64 ]; then
  fc="release-$FIRECRACKER_VERSION-x86_64"
  fetch "https://github.com/firecracker-microvm/firecracker/releases/download/$FIRECRACKER_VERSION/firecracker-$FIRECRACKER_VERSION-x86_64.tgz" "$FIRECRACKER_SHA256" "$work/fc.tgz"
  tar -xzf "$work/fc.tgz" -C "$work"
  install -m 755 "$work/$fc/firecracker-$FIRECRACKER_VERSION-x86_64" "$lib/firecracker"
  install -m 755 "$work/$fc/jailer-$FIRECRACKER_VERSION-x86_64" "$lib/jailer"
fi

install -m 644 "$packaging/linux/good-runner.desktop" "$root/usr/share/applications/good-runner.desktop"
install -m 644 "$packaging/../brand/avatar.png" "$root/usr/share/pixmaps/good-runner.png"
install -m 644 "$packaging/../LICENSE" "$root/usr/share/doc/good-runner/copyright"
cat > "$root/DEBIAN/control" <<EOF
Package: good-runner
Version: $version
Architecture: $arch
Maintainer: Jason Waldrip <jason@waldrip.net>
Homepage: https://goodrunner.dev
Depends: curl, iproute2, e2fsprogs, pkexec | policykit-1, xdg-utils
Section: utils
Priority: optional
Description: Lend this computer to run GitHub Actions jobs
 good-runner runs jobs for the repositories you choose, in a sandbox unless
 you allow otherwise. Open "Good Runner" after installing to connect.
EOF
install -m 755 "$packaging/linux/postinst" "$packaging/linux/prerm" "$packaging/linux/postrm" "$root/DEBIAN/"
dpkg-deb --root-owner-group --build "$root" "$out"
