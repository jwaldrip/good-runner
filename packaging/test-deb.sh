#!/bin/sh
# Runs only on a disposable hosted Ubuntu runner: installs the package the way
# the Good Runner icon does, checks the agent stays up waiting, then removes it.
set -eu
root=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
work=$(mktemp -d)
chmod 755 "$work"
cd "$root"
mkdir -p "$work/release"
iyi build cmd/good_runner/main.iyi -o "$work/release/good-runner" --no-color
iyi build cmd/gr_engine/main.iyi -o "$work/release/gr-engine" --no-color
node packaging/test-manifest.js "$work/release"
packaging/linux/build-deb.sh amd64 0.0.0 "$work/release" "$work/good-runner.deb"
sudo apt-get install -y "$work/good-runner.deb"
# pkexec needs a desktop to ask for the password; this is the same call without it.
sudo PKEXEC_UID="$(id -u)" /usr/lib/good-runner/install.sh

sleep 10
systemctl is-active good-runner.service
journalctl -u good-runner.service --no-pager | grep -F 'Waiting for this computer to be connected'
test -x "$HOME/.local/share/good-runner/bin/node/node"
"$HOME/.local/share/good-runner/bin/node/node" --version
if [ -c /dev/kvm ]; then systemctl is-active good-runner-firecracker.service; fi

sudo apt-get purge -y good-runner
for unit in good-runner.service good-runner-firecracker.service; do
  if systemctl is-active "$unit" >/dev/null 2>&1; then echo "$unit is still running" >&2; exit 1; fi
done
test ! -e "$HOME/.local/share/good-runner"
test ! -e /usr/lib/good-runner
echo 'Debian package installs, waits to be connected and removes cleanly.'
