#!/bin/sh
# Installs good-runner for one donating account. Two ways in:
#   - the donor runs it from an unpacked release; root steps go through sudo.
#   - a package runs it as root; GOOD_RUNNER_DONOR (or pkexec) names the donor.
# A package install (root, or GOOD_RUNNER_PACKAGE=1) doesn't connect the machine:
# `good-runner setup` does.
set -eu
if [ "$(uname -s)" = Darwin ] && [ "$(uname -m)" != arm64 ]; then
  echo 'Intel Macs are not supported yet. An Apple silicon Mac is required.' >&2
  exit 1
fi

here=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
package=${GOOD_RUNNER_PACKAGE:-0}
if [ "$(id -u)" -eq 0 ]; then
  user=${GOOD_RUNNER_DONOR:-}
  if [ -z "$user" ] && [ -n "${PKEXEC_UID:-}" ]; then user=$(id -un "$PKEXEC_UID"); fi
  if [ -z "$user" ] || [ "$user" = root ]; then
    echo 'Run as the donating user, not root.' >&2
    exit 1
  fi
  package=1
  if [ "$(uname -s)" = Darwin ]; then
    HOME=$(dscl . -read "/Users/$user" NFSHomeDirectory | awk '{print $2}')
  else
    HOME=$(getent passwd "$user" | cut -d: -f6)
  fi
  export HOME
  PATH=/usr/local/bin:/usr/local/sbin:/usr/bin:/usr/sbin:/bin:/sbin
  as_root() { "$@"; }
  as_donor() {
    if [ "$(uname -s)" = Darwin ]; then
      launchctl asuser "$(id -u "$user")" sudo -u "$user" env HOME="$HOME" PATH="$PATH" "$@"
    else
      runuser -u "$user" -- env HOME="$HOME" PATH="$PATH" "$@"
    fi
  }
else
  user=$(id -un)
  as_root() { sudo "$@"; }
  as_donor() { "$@"; }
fi
: "${HOME:?HOME is required}"
uid=$(id -u "$user")
case "$user" in *[!a-zA-Z0-9_.-]*|'') echo 'Unsupported account name.' >&2; exit 1;; esac
case "$HOME" in *'"'*|*'\'*|*'%'*|*'$'*|*'&'*|*'<'*|*'>'*|*'
'*) echo 'Unsupported home directory characters.' >&2; exit 1;; esac
case "${PATH:-}" in *'"'*|*'\'*|*'%'*|*'$'*|*'&'*|*'<'*|*'>'*|*'
'*) echo 'Unsupported PATH characters.' >&2; exit 1;; esac

bin="$HOME/.local/share/good-runner/bin"
state="$HOME/.local/state/good-runner/state.json"
for file in good-runner gr-engine images.manifest images.manifest.sig; do
  [ -f "$here/$file" ] || { echo "Missing release file: $file" >&2; exit 1; }
done
macos_vm=0
if [ "$(uname -s)" = Darwin ] && { [ -f "$here/gr-vz" ] || [ -f "$here/macos-recipe.json" ] || [ -f "$here/macos-tools.img" ]; }; then
  for file in gr-vz macos-recipe.json macos-tools.img; do
    [ -f "$here/$file" ] || { echo "Missing release file: $file" >&2; exit 1; }
  done
  "$here/good-runner" macos verify
  macos_vm=1
fi

as_donor mkdir -p "$bin" "$(dirname "$state")"
as_donor install -m 755 "$here/good-runner" "$bin/good-runner"
as_donor install -m 755 "$here/gr-engine" "$bin/gr-engine"
as_donor install -m 644 "$here/images.manifest" "$bin/images.manifest"
as_donor install -m 644 "$here/images.manifest.sig" "$bin/images.manifest.sig"
if [ -f "$here/node/node" ]; then
  as_donor mkdir -p "$bin/node"
  as_donor install -m 755 "$here/node/node" "$bin/node/node"
fi
if [ "$macos_vm" = 1 ]; then
  as_donor install -m 755 "$here/gr-vz" "$bin/gr-vz"
  as_donor install -m 644 "$here/macos-recipe.json" "$bin/macos-recipe.json"
  as_donor install -m 644 "$here/macos-tools.img" "$bin/macos-tools.img"
fi
if [ "${GOOD_RUNNER_BARE_METAL:-0}" = 1 ]; then
  as_donor "$bin/good-runner" bare-metal on --state "$state"
fi
if [ "$package" = 1 ] && [ "$(uname -s)" = Linux ]; then
  # Upgrades and removal need to know whose account this package was set up for.
  mkdir -p /etc/good-runner
  printf '%s\n' "$user" > /etc/good-runner/donor
fi

# Linux jobs on Linux run in a Firecracker VM. Starting one needs root, so a small
# root service does it for this account; the agent itself stays unprivileged.
. "$here/pins.env"
linux_vm=0
setup_firecracker() {
  lib=/usr/local/lib/good-runner
  for tool in curl ip resize2fs; do
    if ! command -v "$tool" >/dev/null 2>&1 && [ ! -x "/usr/sbin/$tool" ] && [ ! -x "/sbin/$tool" ]; then
      if ! command -v apt-get >/dev/null 2>&1; then
        echo "Install curl, iproute2 and e2fsprogs, then run this again to enable Linux VM jobs." >&2
        return 1
      fi
      as_root apt-get install -y curl iproute2 e2fsprogs || return 1
      break
    fi
  done
  # set -e does not apply inside a function used as a condition: check each step.
  as_root install -d -m 755 "$lib" || return 1
  if [ -x "$here/firecracker" ] && [ -x "$here/jailer" ]; then
    as_root install -m 755 "$here/firecracker" "$lib/firecracker" || return 1
    as_root install -m 755 "$here/jailer" "$lib/jailer" || return 1
  else
    download=$(mktemp -d) || return 1
    curl -fsSL -o "$download/firecracker.tgz" "https://github.com/firecracker-microvm/firecracker/releases/download/$FIRECRACKER_VERSION/firecracker-$FIRECRACKER_VERSION-x86_64.tgz" || return 1
    echo "$FIRECRACKER_SHA256  $download/firecracker.tgz" | sha256sum -c - >/dev/null || return 1
    tar -xzf "$download/firecracker.tgz" -C "$download" || return 1
    release="$download/release-$FIRECRACKER_VERSION-x86_64"
    as_root install -m 755 "$release/firecracker-$FIRECRACKER_VERSION-x86_64" "$lib/firecracker" || return 1
    as_root install -m 755 "$release/jailer-$FIRECRACKER_VERSION-x86_64" "$lib/jailer" || return 1
    rm -rf "$download"
  fi
  as_root install -m 755 "$here/good-runner" "$lib/good-runner" || return 1
  id good-runner-vm >/dev/null 2>&1 || as_root useradd --system --no-create-home --user-group --shell /usr/sbin/nologin good-runner-vm || return 1
  helper_unit=$(mktemp) || return 1
  cat > "$helper_unit" <<EOF
[Unit]
Description=good-runner Firecracker helper
[Service]
ExecStart=$lib/good-runner firecracker-helper --owner $uid --vm-uid $(id -u good-runner-vm) --vm-gid $(id -g good-runner-vm)
RuntimeDirectory=good-runner
Restart=always
RestartSec=5
[Install]
WantedBy=multi-user.target
EOF
  as_root install -m 644 "$helper_unit" /etc/systemd/system/good-runner-firecracker.service || return 1
  rm -f "$helper_unit"
  as_root systemctl daemon-reload || return 1
  as_root systemctl enable good-runner-firecracker.service || return 1
  as_root systemctl restart good-runner-firecracker.service || return 1
  for _ in 1 2 3 4 5 6 7 8 9 10; do
    [ -S /run/good-runner/firecracker.sock ] && return 0
    sleep 1
  done
  echo 'The Firecracker helper did not start; see journalctl -u good-runner-firecracker.' >&2
  return 1
}
if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ]; then
  if [ ! -c /dev/kvm ]; then
    echo 'No /dev/kvm: this machine cannot run Linux jobs in a VM.' >&2
  elif setup_firecracker; then
    linux_vm=1
  fi
fi
if [ "$linux_vm" = 1 ]; then
  as_donor "$bin/good-runner" linux-image pull || echo 'The Linux guest was not downloaded; the agent will try again when it starts.' >&2
fi
if [ ! -f "$state" ] && [ "$package" = 0 ]; then
  as_donor "$bin/good-runner" enrol --state "$state"
fi
if [ -f "$state" ]; then
  as_donor "$bin/good-runner" status --state "$state"
fi

unit=$(mktemp)
trap 'rm -f "$unit"' EXIT HUP INT TERM
case "$(uname -s)" in
  Linux)
    cat > "$unit" <<EOF
[Unit]
Description=good-runner agent
After=network-online.target good-runner-firecracker.service
Wants=network-online.target
[Service]
Type=simple
User=$user
Environment="HOME=$HOME"
Environment="PATH=$PATH"
ExecStart="$bin/good-runner" run --state "$state"
Restart=always
RestartSec=5
[Install]
WantedBy=multi-user.target
EOF
    as_root install -m 644 "$unit" /etc/systemd/system/good-runner.service
    as_root systemctl daemon-reload
    as_root systemctl enable good-runner.service
    as_root systemctl restart good-runner.service
    ;;
  Darwin)
    # A LaunchAgent in the user's own session, not a system daemon: Apple's container
    # API server runs in that session, and a system daemon cannot reach it. It starts
    # at login and needs no administrator password.
    agents="$HOME/Library/LaunchAgents"
    plist="$agents/dev.goodrunner.agent.plist"
    as_donor mkdir -p "$agents"
    cat > "$unit" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict><key>Label</key><string>dev.goodrunner.agent</string><key>EnvironmentVariables</key><dict><key>HOME</key><string>$HOME</string><key>PATH</key><string>$PATH</string></dict><key>ProgramArguments</key><array><string>$bin/good-runner</string><string>run</string><string>--state</string><string>$state</string></array><key>StandardOutPath</key><string>$HOME/.local/state/good-runner/agent.out</string><key>StandardErrorPath</key><string>$HOME/.local/state/good-runner/agent.err</string><key>RunAtLoad</key><true/><key>KeepAlive</key><true/></dict></plist>
EOF
    # Root's temp folder is closed to the donor, so the file goes through stdin.
    as_donor tee "$plist" < "$unit" >/dev/null
    as_donor chmod 644 "$plist"
    domain="gui/$uid"
    as_donor launchctl bootout "$domain/dev.goodrunner.agent" 2>/dev/null || true
    as_donor launchctl bootstrap "$domain" "$plist"
    as_donor launchctl enable "$domain/dev.goodrunner.agent"
    as_donor launchctl kickstart -k "$domain/dev.goodrunner.agent"
    ;;
  *) echo 'This installer supports Linux and macOS.' >&2; exit 1;;
esac
