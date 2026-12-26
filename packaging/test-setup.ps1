# Hosted Windows runner only: builds the setup program, installs it silently,
# checks the agent is running, then uninstalls it. A loopback state file keeps CI
# from asking the live site for a code.
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$work = Join-Path $env:RUNNER_TEMP ('good-runner-setup-' + [guid]::NewGuid())
$release = Join-Path $work 'release'
New-Item -ItemType Directory -Force -Path $release, (Join-Path $env:LOCALAPPDATA 'good-runner') | Out-Null
Push-Location $root
try {
    & iyi build cmd/good_runner/main.iyi -o (Join-Path $release 'good-runner.exe') --no-color
    if ($LASTEXITCODE -ne 0) { throw 'Agent build failed.' }
    & iyi build cmd/gr_engine/main.iyi -o (Join-Path $release 'gr-engine.exe') --no-color
    if ($LASTEXITCODE -ne 0) { throw 'Engine build failed.' }
    & node packaging/test-manifest.js $release windows
    if ($LASTEXITCODE -ne 0) { throw 'Failed to create signed manifest.' }
} finally { Pop-Location }
$state = @{ version=1; coordinator_url='http://127.0.0.1:1'; machine_id='test'; machine_name='test'; seed_b64=[Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes('0123456789abcdef0123456789abcdef')); seq=0; active_leases=@(); pending_reports=@() } | ConvertTo-Json -Compress
[IO.File]::WriteAllText((Join-Path $env:LOCALAPPDATA 'good-runner\state.json'), $state)
& (Join-Path $PSScriptRoot 'windows\build-setup.ps1') -Version 0.0.0 -Release $release -Output $work

# The runner ships its own Docker service; remove it so setup installs ours.
Stop-Service docker -Force
& (Get-Command dockerd).Source --unregister-service
if ($LASTEXITCODE -ne 0) { throw 'Could not remove the runner Docker service.' }
$deadline = [DateTime]::UtcNow.AddSeconds(60)
while ((Get-Service docker -ErrorAction SilentlyContinue) -and [DateTime]::UtcNow -lt $deadline) { Start-Sleep -Seconds 1 }
if (Get-Service docker -ErrorAction SilentlyContinue) { throw 'The runner Docker service did not go away.' }

$log = Join-Path $work 'setup.log'
$setup = Start-Process -FilePath (Join-Path $work 'good-runner-setup.exe') -ArgumentList '/VERYSILENT', '/SUPPRESSMSGBOXES', '/NORESTART', "/LOG=$log" -Wait -PassThru
if ($setup.ExitCode -ne 0) { Get-Content $log -Tail 60; throw "Setup exited $($setup.ExitCode)." }
$bin = Join-Path $env:LOCALAPPDATA 'good-runner\bin'
$app = Join-Path $env:ProgramFiles 'Good Runner'
foreach ($path in @("$bin\good-runner.exe", "$bin\node\node.exe", "$app\git\cmd\git.exe", "$app\unins000.exe")) {
    if (-not (Test-Path -LiteralPath $path)) { Get-Content $log -Tail 60; throw "Missing after setup: $path" }
}
& "$bin\node\node.exe" --version
& "$app\git\cmd\git.exe" --version
$docker = Join-Path $env:ProgramFiles 'docker\docker.exe'
$service = Get-Service docker -ErrorAction SilentlyContinue
if (-not $service -or $service.Status -ne 'Running') {
    Get-Content (Join-Path $env:LOCALAPPDATA 'good-runner\install.log')
    throw 'Docker Engine is not running.'
}
Get-Content (Join-Path $env:LOCALAPPDATA 'good-runner\install.log')
$said = & $docker run --rm --isolation=hyperv mcr.microsoft.com/windows/nanoserver:ltsc2022 cmd /c echo from-hyperv
if ($LASTEXITCODE -ne 0 -or $said -notmatch 'from-hyperv') { throw 'A Hyper-V container did not run on the installed Docker Engine.' }
$deadline = [DateTime]::UtcNow.AddSeconds(30)
do {
    $task = Get-ScheduledTask -TaskName 'good-runner'
    if ($task.State -eq 'Running') { break }
    Start-Sleep -Seconds 1
} while ([DateTime]::UtcNow -lt $deadline)
if ($task.State -ne 'Running') { Get-Content $log -Tail 60; throw 'The agent is not running.' }

$uninstall = Start-Process -FilePath "$app\unins000.exe" -ArgumentList '/VERYSILENT', '/SUPPRESSMSGBOXES', '/NORESTART' -Wait -PassThru
if ($uninstall.ExitCode -ne 0) { throw "Uninstall exited $($uninstall.ExitCode)." }
# The uninstaller re-launches itself from a copy, so give it a moment to finish.
$deadline = [DateTime]::UtcNow.AddSeconds(60)
while ((Test-Path -LiteralPath $app) -and [DateTime]::UtcNow -lt $deadline) { Start-Sleep -Seconds 1 }
if (Get-ScheduledTask -TaskName 'good-runner' -ErrorAction SilentlyContinue) { throw 'The startup task is still registered.' }
if (Get-Service docker -ErrorAction SilentlyContinue) { throw 'The Docker service setup installed is still registered.' }
foreach ($path in @($app, (Join-Path $env:LOCALAPPDATA 'good-runner'))) {
    if (Test-Path -LiteralPath $path) { throw "Still present after uninstall: $path" }
}
Write-Host 'Windows setup installs, runs and uninstalls cleanly.'
