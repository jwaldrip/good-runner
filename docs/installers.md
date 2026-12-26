# Installers

One download per system. A person who has never opened a terminal can install it, connect the machine and remove it.

## What the donor does

1. Press the download button for their system on the add-a-machine page.
2. Open the file and follow the wizard. Two optional boxes are unchecked: **run jobs without a sandbox**, and on a Mac **also run macOS jobs**.
3. A page opens in their browser with the machine's code and fingerprint. They press **Connect**, sign in with GitHub and compare the fingerprint.
4. Done. Pausing, hours and repos are set on the website.

## Downloads

| System | File | Signed by |
|---|---|---|
| macOS 26+ on Apple silicon | `good-runner-macos.pkg` | Developer ID Installer, notarized |
| Windows 10/11 x64 | `good-runner-setup.exe` (Inno Setup) | Azure Artifact Signing, once configured |
| Ubuntu/Debian x64 and arm64 | `good-runner-linux-<arch>.deb` | release checksums |

Names carry no version so `releases/latest/download/<name>` always works.

## What each installer brings

| | macOS | Windows | Linux |
|---|---|---|---|
| Linux jobs | Apple `container` 1.8.0 package, embedded | Hyper-V feature, guest disk | x64: Firecracker and jailer, embedded; `curl iproute2 e2fsprogs` as package dependencies. arm64 has no VM driver yet |
| Native jobs | Node 24 beside the engine | Node 24 and Git for Windows (downloaded, checksum pinned) | Node 24 beside the engine |
| Extra | macOS VM setup if ticked | Docker Engine for Windows container jobs with Hyper-V isolation, unless Docker is already there | |
| Remove | Uninstall Good Runner in Applications | Windows Settings, Apps | the software centre or `apt remove` |

Windows Home has no Hyper-V, so it can only run jobs without a sandbox. The installer says that before installing.

Docker Engine and containerd drive Windows containers through the same Windows Host Compute Service, so switching to containerd would not make jobs faster. The overhead worth avoiding is Docker Desktop, which the installer never brings.

## Agent contracts

- `good-runner setup` connects this machine: enrols if needed, writes `connect.html` beside the state file, opens it in the default browser and waits for approval. Already connected, it opens the machines page.
- `good-runner run` on a machine that isn't connected yet waits for it instead of exiting.
- `good-runner bare-metal on|off` records the donor's consent beside the state file. `run` reads it. The website opt-in is still required as well.
- The engine looks for `node` in `GOOD_RUNNER_NODE`, then `node/` beside itself, then `PATH`.
- `run` fetches any guest image the signed manifest names and the machine can use but lacks, so work that needed a restart finishes by itself.

## Release

`release.yml` builds the installers on tags and publishes the release once all of them are attached. Signing runs only there:

| Name | What it is |
|---|---|
| `MACOS_APPLICATION_P12`, `MACOS_INSTALLER_P12`, `MACOS_P12_PASSWORD` | Developer ID certificates |
| `NOTARY_KEY`, `NOTARY_KEY_ID`, `NOTARY_ISSUER_ID` | App Store Connect API key |
| `AZURE_CLIENT_ID`, `AZURE_TENANT_ID`, `AZURE_SUBSCRIPTION_ID`, `AZURE_SIGNING_ENDPOINT`, `AZURE_SIGNING_ACCOUNT`, `AZURE_SIGNING_PROFILE` (variables) | Azure Artifact Signing through OIDC |

The Mac values and the notary key are repository secrets. Pull requests build unsigned. A tag build without the Mac values fails; without the Azure variables the Windows setup ships unsigned.

## Proof

CI installs each package silently on a clean hosted runner, checks the service is registered and waiting, then uninstalls and checks nothing is left running. Hosted runners can't start Apple VMs, so the Mac's first job is proven on a real Mac.

## Order

1. Agent contracts.
2. Linux package.
3. macOS package and signing.
4. Windows setup.
5. Website and README.
6. Release and prove each download.
