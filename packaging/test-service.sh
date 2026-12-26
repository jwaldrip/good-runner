#!/bin/sh
# Runs only on a disposable hosted runner. All coordinator traffic is loopback.
set -eu
root=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
work=$(mktemp -d)
cleanup() {
  case "$(uname -s)" in
    Linux) sudo systemctl disable --now good-runner.service >/dev/null 2>&1 || :; sudo rm -f /etc/systemd/system/good-runner.service; sudo systemctl daemon-reload ;;
    Darwin) launchctl bootout "gui/$(id -u)/dev.goodrunner.agent" >/dev/null 2>&1 || : ;;
  esac
  rm -rf "$work"
}
trap cleanup EXIT HUP INT TERM
mkdir -p "$work/package" "$work/home/.local/state/good-runner"
cd "$root"
iyi build cmd/good_runner/main.iyi -o "$work/package/good-runner" --no-color
iyi build cmd/gr_engine/main.iyi -o "$work/package/gr-engine" --no-color
cp packaging/install.sh packaging/pins.env "$work/package/"
node packaging/test-manifest.js "$work/package"
HOME="$work/home" node -e 'require("fs").writeFileSync(process.env.HOME+"/.local/state/good-runner/state.json",JSON.stringify({version:1,coordinator_url:"http://127.0.0.1:1",machine_id:"test",machine_name:"test",seed_b64:Buffer.from("0123456789abcdef0123456789abcdef").toString("base64"),seq:0,active_leases:[],pending_reports:[]}))'
HOME="$work/home" "$work/package/install.sh"
case "$(uname -s)" in
  Linux) systemctl is-enabled good-runner.service; systemctl is-active good-runner.service ;;
  Darwin)
    attempts=0
    while [ "$attempts" -lt 20 ]; do
      status=$(launchctl print "gui/$(id -u)/dev.goodrunner.agent")
      if printf '%s\n' "$status" | grep -q 'state = running'; then
        printf '%s\n' "$status" | grep 'state = running'
        exit 0
      fi
      attempts=$((attempts + 1))
      sleep 1
    done
    printf '%s\n' "$status" >&2
    for log in "$work/home/.local/state/good-runner/agent.out" "$work/home/.local/state/good-runner/agent.err"; do
      if [ -f "$log" ]; then cat "$log" >&2; fi
    done
    echo 'Launch agent did not start.' >&2
    exit 1
    ;;
esac
