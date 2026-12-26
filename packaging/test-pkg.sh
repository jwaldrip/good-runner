#!/bin/sh
# Runs only on a disposable hosted Mac: installs the package as a double-click
# would, checks the agent is running, then removes it with the uninstaller.
# A state file pointing at loopback keeps CI from asking the live site for a code.
set -eu
root=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
work=$(mktemp -d)
cd "$root"
mkdir -p "$work/release" "$HOME/.local/state/good-runner"
iyi build cmd/good_runner/main.iyi -o "$work/release/good-runner" --no-color
iyi build cmd/gr_engine/main.iyi -o "$work/release/gr-engine" --no-color
node packaging/test-manifest.js "$work/release"
node -e 'require("fs").writeFileSync(process.env.HOME+"/.local/state/good-runner/state.json",JSON.stringify({version:1,coordinator_url:"http://127.0.0.1:1",machine_id:"test",machine_name:"test",seed_b64:Buffer.from("0123456789abcdef0123456789abcdef").toString("base64"),seq:0,active_leases:[],pending_reports:[]}))'
packaging/macos/build-pkg.sh 0.0.0 "$work/release" "$work/good-runner.pkg"
sudo installer -pkg "$work/good-runner.pkg" -target / || {
  # The installer's own output doesn't say what a script printed; its log does.
  sudo grep -iE 'postinstall|good.?runner|install\.sh|error' /var/log/install.log | tail -60
  exit 1
}

test -x /usr/local/bin/container
test -d '/Applications/Set up Good Runner.app'
test -x "$HOME/.local/share/good-runner/bin/node/node"
"$HOME/.local/share/good-runner/bin/node/node" --version
sleep 5
launchctl print "gui/$(id -u)/dev.goodrunner.agent" | grep -F 'state = running'
grep -F 'already connected' "$HOME/.local/state/good-runner/setup.log"

GOOD_RUNNER_CONFIRMED=yes '/Applications/Uninstall Good Runner.app/Contents/MacOS/run'
if launchctl print "gui/$(id -u)/dev.goodrunner.agent" >/dev/null 2>&1; then echo 'The agent is still loaded' >&2; exit 1; fi
test ! -e "$HOME/.local/share/good-runner"
test ! -e '/Library/Application Support/Good Runner'
test ! -e '/Applications/Set up Good Runner.app'
echo 'macOS package installs, runs and removes cleanly.'
