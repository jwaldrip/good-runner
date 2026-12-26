# Run in an elevated PowerShell for the donating user, from an unpacked release or
# by the setup program. -Package leaves connecting to `good-runner setup`.
param([switch]$Package, [switch]$BareMetal)
$ErrorActionPreference = 'Stop'
# Started from PowerShell 7, Windows PowerShell inherits its module path and then
# can't load its own modules (Get-FileHash, Hyper-V and the rest).
if ($PSVersionTable.PSVersion.Major -le 5) {
    $env:PSModulePath = [Environment]::GetEnvironmentVariable('PSModulePath', 'Machine') + ';' + (Join-Path $env:ProgramFiles 'WindowsPowerShell\Modules')
}
$identity = [Security.Principal.WindowsIdentity]::GetCurrent()
$principal = [Security.Principal.WindowsPrincipal]::new($identity)
if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    throw 'Open PowerShell as administrator to register the startup task.'
}
if (-not $env:LOCALAPPDATA) { throw 'LOCALAPPDATA is required.' }
$bin = Join-Path $env:LOCALAPPDATA 'good-runner\bin'
$state = Join-Path $env:LOCALAPPDATA 'good-runner\state.json'
foreach ($name in @('good-runner.exe', 'gr-engine.exe', 'images.manifest', 'images.manifest.sig')) {
    if (-not (Test-Path -LiteralPath (Join-Path $PSScriptRoot $name) -PathType Leaf)) { throw "Missing release file: $name" }
}
# The setup program hides this window, so keep what was said.
if ($Package) {
    New-Item -ItemType Directory -Force -Path (Split-Path -Parent $bin) | Out-Null
    Start-Transcript -Path (Join-Path (Split-Path -Parent $bin) 'install.log') -Force | Out-Null
}
# A running agent holds its files open, so an upgrade stops it first.
Stop-ScheduledTask -TaskName 'good-runner' -ErrorAction SilentlyContinue
New-Item -ItemType Directory -Force -Path $bin | Out-Null
foreach ($name in @('good-runner.exe', 'gr-engine.exe', 'images.manifest', 'images.manifest.sig')) {
    Copy-Item -LiteralPath (Join-Path $PSScriptRoot $name) -Destination (Join-Path $bin $name) -Force
}
$node = Join-Path $PSScriptRoot 'node\node.exe'
if (Test-Path -LiteralPath $node) {
    New-Item -ItemType Directory -Force -Path (Join-Path $bin 'node') | Out-Null
    Copy-Item -LiteralPath $node -Destination (Join-Path $bin 'node\node.exe') -Force
}
$exe = Join-Path $bin 'good-runner.exe'
if ($BareMetal) {
    & $exe bare-metal on --state $state
    if ($LASTEXITCODE -ne 0) { throw 'Could not record the no-sandbox choice.' }
}

# Linux jobs run in a Hyper-V Linux VM. Windows Home has no Hyper-V.
$version = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
$homeEdition = $version.EditionID -like 'Core*'
$hasLinux = Select-String -LiteralPath (Join-Path $bin 'images.manifest') -SimpleMatch 'goodrunner.dev/linux-x64-hyperv@sha256:' -Quiet
$restartNeeded = $false
if ($hasLinux -and -not $homeEdition) {
    try {
        if (-not (Get-Command New-VM, New-VHD -ErrorAction SilentlyContinue)) {
            Write-Host 'Turning on Hyper-V for sandboxed jobs...'
            if ($version.InstallationType -eq 'Client') {
                $result = Enable-WindowsOptionalFeature -Online -FeatureName Microsoft-Hyper-V-All -All -NoRestart -WarningAction SilentlyContinue
                $restartNeeded = $result.RestartNeeded
            } else {
                $result = Install-WindowsFeature -Name Hyper-V -IncludeManagementTools -WarningAction SilentlyContinue
                $restartNeeded = $result.RestartNeeded -ne 'No'
            }
        }
        $key = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Virtualization\GuestCommunicationServices\00000400-facb-11e6-bd58-64006a7986d3'
        New-Item -Path $key -Force | Out-Null
        Set-ItemProperty -Path $key -Name ElementName -Value 'good-runner guest'
        $hyperVAdmins = Get-LocalGroup -SID 'S-1-5-32-578'
        if (-not (Get-LocalGroupMember -Group $hyperVAdmins -Member $identity.Name -ErrorAction SilentlyContinue)) {
            Add-LocalGroupMember -Group $hyperVAdmins -Member $identity.Name
        }
        # After a restart the agent fetches the guest itself.
        if (-not $restartNeeded -and (Get-Command New-VM -ErrorAction SilentlyContinue)) {
            & $exe hyperv-image pull
            if ($LASTEXITCODE -ne 0) { Write-Warning 'Linux guest not downloaded yet; the agent will try again when it starts.' }
        }
    } catch {
        Write-Warning "Linux jobs on this PC are off: $($_.Exception.Message)"
    }
}
$global:LASTEXITCODE = 0

# Windows container jobs need Docker Engine: it starts containers through the same
# Windows service containerd would, without Docker Desktop. An existing Docker is
# left as it is.
$hasImage = Select-String -LiteralPath (Join-Path $bin 'images.manifest') -SimpleMatch '-job:windows@sha256:' -Quiet
if ($hasImage -and -not $homeEdition -and -not (Get-Service docker, com.docker.service -ErrorAction SilentlyContinue)) {
    try {
        Write-Host 'Installing Docker Engine for Windows container jobs...'
        if ($version.InstallationType -eq 'Client') {
            $result = Enable-WindowsOptionalFeature -Online -FeatureName Containers -All -NoRestart -WarningAction SilentlyContinue
            if ($result.RestartNeeded) { $restartNeeded = $true }
        } else {
            $result = Install-WindowsFeature -Name Containers -WarningAction SilentlyContinue
            if ($result.RestartNeeded -ne 'No') { $restartNeeded = $true }
        }
        $pins = @{}
        Get-Content -LiteralPath (Join-Path $PSScriptRoot 'pins.env') | Where-Object { $_ -match '^([A-Za-z0-9_]+)=(.*)$' } | ForEach-Object { $pins[$Matches[1]] = $Matches[2] }
        $zip = Join-Path $env:TEMP "docker-$($pins.DOCKER_VERSION).zip"
        $ProgressPreference = 'SilentlyContinue'
        Invoke-WebRequest "https://download.docker.com/win/static/stable/x86_64/docker-$($pins.DOCKER_VERSION).zip" -OutFile $zip -UseBasicParsing
        if ((Get-FileHash -LiteralPath $zip -Algorithm SHA256).Hash -ne $pins.DOCKER_SHA256) { throw 'Docker download does not match its checksum.' }
        Expand-Archive -LiteralPath $zip -DestinationPath $env:ProgramFiles -Force
        Remove-Item -LiteralPath $zip
        if (-not (Get-LocalGroup -Name docker-users -ErrorAction SilentlyContinue)) { New-LocalGroup -Name docker-users | Out-Null }
        if (-not (Get-LocalGroupMember -Group docker-users -Member $identity.Name -ErrorAction SilentlyContinue)) {
            Add-LocalGroupMember -Group docker-users -Member $identity.Name
        }
        & (Join-Path $env:ProgramFiles 'docker\dockerd.exe') --register-service --group docker-users
        if ($LASTEXITCODE -ne 0) { throw 'Could not register the Docker service.' }
        New-Item -ItemType File -Force -Path (Join-Path $env:ProgramFiles 'Good Runner\docker-installed') | Out-Null
        if (-not $restartNeeded) { Start-Service docker }
    } catch {
        Write-Warning "Windows container jobs on this PC are off: $($_.Exception.Message)"
    }
}
$global:LASTEXITCODE = 0
if (-not $Package -and -not (Test-Path -LiteralPath $state)) {
    & $exe enrol --state $state
    if ($LASTEXITCODE -ne 0) { throw 'Enrollment failed.' }
}
if (Test-Path -LiteralPath $state) {
    & $exe status --state $state
    if ($LASTEXITCODE -ne 0) { throw 'Cannot load enrolled state.' }
}
# The agent pulls the Windows job image itself once Docker answers.
$action = New-ScheduledTaskAction -Execute $exe -Argument ('run --state "{0}"' -f $state)
$trigger = New-ScheduledTaskTrigger -AtStartup
$taskPrincipal = New-ScheduledTaskPrincipal -UserId $identity.Name -LogonType S4U -RunLevel Limited
$settings = New-ScheduledTaskSettingsSet -RestartCount 999 -RestartInterval (New-TimeSpan -Minutes 1) -ExecutionTimeLimit (New-TimeSpan -Seconds 0)
Register-ScheduledTask -TaskName 'good-runner' -Action $action -Trigger $trigger -Principal $taskPrincipal -Settings $settings -Force | Out-Null
Start-ScheduledTask -TaskName 'good-runner'
if ($Package) { Stop-Transcript | Out-Null }
if ($restartNeeded) { exit 3010 }
