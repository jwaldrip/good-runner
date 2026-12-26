<p>
<picture>
  <source media="(prefers-color-scheme: dark)" srcset="brand/logo-dark.svg">
  <img src="brand/logo-light.svg" alt="good-runner" width="420">
</picture>
</p>

**Run GitHub Actions jobs on your own machines, or on machines other people donate.**

![A small desktop computer sitting idle on a bookshelf between old books, a jar of screws and a lamp](brand/banner.png)

A good computer can spend most of its day doing nothing, while an open-source project waits in a queue for a runner. good-runner connects the two. A donor picks the repos their machine helps. A maintainer changes one line in a workflow. The job runs on the donor's machine, by default in a VM that is thrown away afterwards, and GitHub shows it like any other run.

> [!IMPORTANT]
> [goodrunner.dev](https://goodrunner.dev) is live, with sign-ups currently limited to jwaldrip. [Releases](https://github.com/good-runner-ci/good-runner/releases) are pre-releases. A [hosted Linux job](https://github.com/good-runner-ci/good-runner/actions/runs/51402810469) has run on an enrolled donor machine.

## Install on your computer

You don't need to be a developer. You need a GitHub account and one of the computers below.

| Your computer | Download | Then |
|---|---|---|
| Mac with Apple silicon, macOS 26 or later | [good-runner-macos.pkg](https://github.com/good-runner-ci/good-runner/releases/latest/download/good-runner-macos.pkg) | Open it and follow the steps |
| Windows 10 or 11 | [good-runner-setup.exe](https://github.com/good-runner-ci/good-runner/releases/latest/download/good-runner-setup.exe) | Run it. If Windows says it protected your PC, choose **More info**, then **Run anyway** |
| Ubuntu or Debian, Intel or AMD | [good-runner-linux-x64.deb](https://github.com/good-runner-ci/good-runner/releases/latest/download/good-runner-linux-x64.deb) | Open it to install, then open **Good Runner** from your applications |
| Ubuntu or Debian, ARM | [good-runner-linux-arm64.deb](https://github.com/good-runner-ci/good-runner/releases/latest/download/good-runner-linux-arm64.deb) | The same. ARM can only run jobs without a sandbox |

A page opens with a code. Press **Connect**, sign in with GitHub and check that the fingerprint matches. That's it: Good Runner starts with your computer, and you pause it, set its hours and choose repos on [goodrunner.dev](https://goodrunner.dev).

The installer brings what jobs need: Apple's `container` on a Mac, Hyper-V and Docker Engine on Windows, Firecracker on Linux, plus Node, and Git on Windows. Windows needs one restart. Windows Home has no Hyper-V, so it can only run jobs without a sandbox.

To remove it, use **Uninstall Good Runner** in Applications on a Mac, **Apps** in Windows Settings, or your software centre on Linux.

## How a job travels

<p>
<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/job-path-dark.svg">
  <img src="docs/images/job-path-light.svg" alt="GitHub tells the coordinator a job is queued. The coordinator picks a machine and gives it one job. On the donated machine, the engine runs the steps in a throwaway VM and sends the steps, logs and result straight to GitHub." width="880">
</picture>
</p>

1. GitHub tells the **coordinator**, a small hosted service, that a job is waiting.
2. The coordinator finds an idle machine whose owner chose that repo, and gives it that one job. The **agent** on the machine starts a fresh VM.
3. The **engine** inside the VM talks to GitHub directly: it fetches the job, runs the steps, and streams the logs back. The coordinator never sees your code, logs or secrets.

When the job ends, the VM is destroyed. The engine is written from scratch in [iyi](https://iyi.dev). It isn't a wrapper around GitHub's own runner.

## Asking for a machine

A workflow asks for a donated machine through its `runs-on` label:

```yaml
jobs:
  test:
    runs-on: good-runner/linux-arm64/${{ github.run_id }}
    steps:
      - uses: actions/checkout@v4
      - run: make test
```

The label always has the same shape:

```text
good-runner/<os>-<arch>/<run_id>[/<name>]
```

| Part | What to write |
|---|---|
| `<os>` | `linux`, `macos` or `windows` |
| `<arch>` | `x64` or `arm64` |
| `<run_id>` | `${{ github.run_id }}`, always. GitHub gives a runner any waiting job with a matching label, so this is what ties a machine to your run. A label without it is ignored |
| `<name>` | Optional. Use it to tell jobs in the same run apart |

## Whose machine, whose repo

**If you donate a machine,** you choose the repos it works for and put them in order. It takes a job from the first repo that has one waiting, then moves down the list. You can pause it, or set the hours it works.

**If you maintain a public repo,** nobody's machine gets your jobs until you say so. You can approve machines one at a time, or turn on public help, which lets any donor who picks your repo run its jobs. Turning it on means accepting the risks below first.

**If you maintain a private repo,** public help isn't offered. Only machines you have approved get its jobs, and the repo is never listed or searchable.

## Platforms

The aim is for every kind of machine to run jobs for its own system, and Linux jobs as well. This is what the code on `main` does today:

| Label | State | Donor's machine | Where the job runs |
|---|---|---|---|
| `linux-arm64` | **Built.** It has run [a real GitHub job](https://github.com/good-runner-ci/good-runner/actions/runs/51092408166) | Mac with Apple silicon, macOS 26 or later | Linux VM, through Apple's `container` |
| `macos-arm64` | **Built.** The engine has run [a real GitHub job](https://github.com/good-runner-ci/good-runner/actions/runs/51159680772) | Mac with Apple silicon | Directly on the Mac, with no sandbox |
| `windows-x64` | **Built.** The engine has run [a real GitHub job](https://github.com/good-runner-ci/good-runner/actions/runs/51159898705) | Windows PC | Directly on Windows, with no sandbox |
| `linux-x64` | **Built.** It has run [a real GitHub job](https://github.com/good-runner-ci/good-runner/actions/runs/51465002390) through the donor's helper service | Linux PC with KVM | Linux VM, through Firecracker |
| `linux-x64` | **Built.** It has run [a real GitHub job](https://github.com/good-runner-ci/good-runner/actions/runs/51511141410) on a hosted Windows runner | Windows 10 or 11 Pro, Enterprise or Education, with Hyper-V | Linux VM, through Hyper-V, with no network card |
| `macos-arm64` | **Built.** One [hosted VM job](https://github.com/good-runner-ci/good-runner/actions/runs/51401199473) has passed | Mac with Apple silicon, macOS 27 or later | Donor-built macOS VM, after accepting the Apple license warning and choosing repos |
| `windows-x64` | **Built.** It has run [a real GitHub job](https://github.com/good-runner-ci/good-runner/actions/runs/51442091404) on a hosted runner | Windows 10 or 11 Pro, Enterprise or Education, with Docker in Windows containers mode | Windows Server Core container, isolated by Hyper-V, with no network card |

A Windows container job reaches the network only through an HTTP proxy inside the container, set in `HTTP_PROXY` and `HTTPS_PROXY`. git, curl, Node and PowerShell use it. A tool that ignores those variables gets no network. Certificate revocation isn't checked there, as it isn't in the Linux sandboxes. Microsoft licenses these containers on desktop Windows for test and development only, so they are for builds and tests, not releases.

On a Linux PC, starting a Firecracker VM needs root. The installer adds a small root service, `good-runner-firecracker`, that only starts and stops jailed VMs for your account; the agent itself runs unprivileged. The kernel and root filesystem come from the release and are checked against its signed manifest before use.

Intel Macs are not supported yet. The Mac release requires Apple silicon.

A Mac offers macOS jobs only while it has about 30 GiB of disk free, so a job never starts without room for its VM.

A machine only runs jobs without a sandbox if its owner turns that on.

### What the engine can run

| Works | Not yet |
|---|---|
| JavaScript actions, such as `actions/checkout`, with their pre and post steps; composite and local actions | Job containers, service containers and Docker actions |
| `run` steps in `bash`, `sh`, `pwsh`, `powershell` and `cmd`; caches, artifacts and OIDC tokens | |
| Expressions, `hashFiles()`, step outputs, environment files, secret masking | |

When a job needs something the engine doesn't support, the step fails and says what is missing. It is never skipped quietly.

## Who can see what

Running someone else's code, or running your code on someone else's machine, takes trust. good-runner makes some of that trust unnecessary. It can't remove the rest.

**If you donate a machine,** treat every job as hostile. In a sandbox, good-runner does.

- The VM has no network card. Its traffic goes through the agent, which allows only ports 80 and 443 on public internet addresses. It refuses your home network and the machine itself.
- A job is stopped after 1 hour, or 6 hours where the maintainer has approved your machine.
- Jobs still use your internet connection, so they can see your public IP address.
- On a Mac, a job's disk use isn't capped yet, so a bad job could fill your disk.
- Without a sandbox, a job can do anything your user account can.

**If you maintain a repo,** remember that the machine belongs to someone else.

> [!WARNING]
> The machine's owner can read everything a job is given: your code, its `GITHUB_TOKEN` and its secrets. They can fake a passing result or poison a cache, and good-runner can't detect it. Don't build releases, deploy, or use signing keys on a donated machine.

Two more things to know. The GitHub App needs permission to administer a repo, because GitHub requires that to add a runner, and that permission allows far more than adding runners. And iyi's encryption code has not had an independent review.

The [threat table in the specification](docs/spec.md#5-trust-boundaries-and-abuse-cases) lists each risk, what controls it, and what remains.

## Build and test

You need [iyi 0.22.0](https://github.com/iyilang/iyi/releases/tag/v0.22.0), which has builds for macOS on Apple silicon, Linux x64 and Windows x64.

```sh
git clone https://github.com/good-runner-ci/good-runner.git
cd good-runner
iyi mod tidy --check
iyi test
```

The first `iyi` command also fetches the dependencies. Tests that need Postgres are skipped unless `DATABASE_URL` is set.

There are three programs:

```sh
iyi build cmd/good_runner/main.iyi -o /tmp/good-runner   # the agent on a donor's machine
iyi build cmd/gr_engine/main.iyi -o /tmp/gr-engine       # the engine that runs a job
iyi build cmd/coordinator/main.iyi -o /tmp/coordinator   # the hosted service
```

`/tmp/good-runner --help` lists the agent's commands. To run jobs in a VM, the agent also needs the signed `images.manifest` and `images.manifest.sig` from a release beside its executable. The manifest contains the immutable guest image digests configured by the repository's `LINUX_ARM64_IMAGE` and `LINUX_X64_IMAGE` variables. Changing either variable requires a new release and updated agent manifests before machines can accept the new image.

Before sending a change, check its formatting:

```sh
iyi fmt --check wire sandbox engine agent cmd coordinator
```

[PATH.md](PATH.md) explains how maintainers run a real GitHub job through the engine.

## Find your way around

| Folder | What's in it |
|---|---|
| [`engine/`](engine) | Speaks GitHub's runner protocol and runs the steps |
| [`agent/`](agent) | Enrols a machine, takes jobs, and starts and destroys sandboxes |
| [`sandbox/`](sandbox), [`guest/`](guest) | The sandboxes, and the rules for what a job can reach |
| [`coordinator/`](coordinator) | The web pages, GitHub App and scheduler |
| [`wire/`](wire) | The label and the messages the parts send each other |
| [`docs/`](docs) | The [specification](docs/spec.md) and a [clickable mock of the site](docs/mocks) |

## Licence

[Apache License 2.0](LICENSE)
