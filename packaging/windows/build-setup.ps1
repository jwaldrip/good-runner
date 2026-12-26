# build-setup.ps1 -Version 1.2.3 -Release <dir> -Output <dir>
# <dir> holds good-runner.exe, gr-engine.exe, images.manifest and its signature.
param([Parameter(Mandatory)][string]$Version, [Parameter(Mandatory)][string]$Release, [Parameter(Mandatory)][string]$Output)
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$packaging = Split-Path -Parent $PSScriptRoot
$pins = @{}
Get-Content (Join-Path $packaging 'pins.env') | Where-Object { $_ -match '^([A-Za-z0-9_]+)=(.*)$' } | ForEach-Object { $pins[$Matches[1]] = $Matches[2] }

$node = "node-v$($pins.NODE_VERSION)-win-x64"
$zip = Join-Path $env:TEMP "$node.zip"
Invoke-WebRequest "https://nodejs.org/dist/v$($pins.NODE_VERSION)/$node.zip" -OutFile $zip
if ((Get-FileHash $zip -Algorithm SHA256).Hash -ne $pins.NODE_SHA256_win_x64) { throw 'Node checksum mismatch.' }
$unpacked = Join-Path $env:TEMP ('node-' + [guid]::NewGuid())
Expand-Archive $zip -DestinationPath $unpacked
New-Item -ItemType Directory -Force -Path (Join-Path $Release 'node') | Out-Null
Copy-Item (Join-Path $unpacked "$node\node.exe"), (Join-Path $unpacked "$node\LICENSE") (Join-Path $Release 'node')

$git = "https://github.com/git-for-windows/git/releases/download/v$($pins.GIT_VERSION)/PortableGit-$($pins.GIT_ASSET_VERSION)-64-bit.7z.exe"

$iscc = Join-Path ${env:ProgramFiles(x86)} 'Inno Setup 6\ISCC.exe'
& $iscc "/DVersion=$Version" "/DRelease=$((Resolve-Path $Release).Path)" "/DOutput=$((Resolve-Path $Output).Path)" "/DGitUrl=$git" "/DGitSha256=$($pins.GIT_SHA256)" (Join-Path $PSScriptRoot 'good-runner.iss')
if ($LASTEXITCODE -ne 0) { throw 'Inno Setup failed.' }
