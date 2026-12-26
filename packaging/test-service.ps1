# Hosted Windows runner only, with a loopback-only coordinator.
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$work = Join-Path $env:RUNNER_TEMP ('good-runner-install-' + [guid]::NewGuid())
$oldLocalAppData = $env:LOCALAPPDATA
try {
    $env:LOCALAPPDATA = Join-Path $work 'local'
    $package = Join-Path $work 'package'
    New-Item -ItemType Directory -Force -Path $package, (Join-Path $env:LOCALAPPDATA 'good-runner') | Out-Null
    Push-Location $root
    try {
        & iyi build cmd/good_runner/main.iyi -o (Join-Path $package 'good-runner.exe') --no-color
        if ($LASTEXITCODE -ne 0) { throw 'Agent build failed.' }
        & iyi build cmd/gr_engine/main.iyi -o (Join-Path $package 'gr-engine.exe') --no-color
        if ($LASTEXITCODE -ne 0) { throw 'Engine build failed.' }
    } finally { Pop-Location }
    Copy-Item (Join-Path $PSScriptRoot 'install.ps1'), (Join-Path $PSScriptRoot 'pins.env') $package
    & node (Join-Path $PSScriptRoot 'test-manifest.js') $package
    if ($LASTEXITCODE -ne 0) { throw 'Failed to create signed manifest.' }
    $state = @{ version=1; coordinator_url='http://127.0.0.1:1'; machine_id='test'; machine_name='test'; seed_b64=[Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes('0123456789abcdef0123456789abcdef')); seq=0; active_leases=@(); pending_reports=@() } | ConvertTo-Json -Compress
    [IO.File]::WriteAllText((Join-Path $env:LOCALAPPDATA 'good-runner\state.json'), $state)
    & (Join-Path $package 'install.ps1')
    $task = Get-ScheduledTask -TaskName 'good-runner'
    if (-not $task.Triggers.Enabled -or $task.Triggers.CimClass.CimClassName -ne 'MSFT_TaskBootTrigger') { throw 'Startup trigger was not registered.' }
    $deadline = [DateTime]::UtcNow.AddSeconds(20)
    do {
        $task = Get-ScheduledTask -TaskName 'good-runner'
        if ($task.State -eq 'Running') { break }
        Start-Sleep -Seconds 1
    } while ([DateTime]::UtcNow -lt $deadline)
    if ($task.State -ne 'Running') {
        $info = Get-ScheduledTaskInfo -TaskName 'good-runner'
        Write-Host ("Task state={0} lastResult=0x{1:X8} lastRun={2}" -f $task.State, ([uint32]$info.LastTaskResult), $info.LastRunTime)
        $log = Join-Path $work 'scheduled-output.txt'
        $agentExe = Join-Path $env:LOCALAPPDATA 'good-runner\bin\good-runner.exe'
        $stateFile = Join-Path $env:LOCALAPPDATA 'good-runner\state.json'
        $diagnostic = New-ScheduledTaskAction -Execute $env:ComSpec -Argument ('/c ""{0}" run --state "{1}" > "{2}" 2>&1"' -f $agentExe, $stateFile, $log)
        Set-ScheduledTask -TaskName 'good-runner' -Action $diagnostic | Out-Null
        Start-ScheduledTask -TaskName 'good-runner'
        Start-Sleep -Seconds 5
        if (Test-Path -LiteralPath $log) { Get-Content -LiteralPath $log }
        Get-WinEvent -FilterHashtable @{LogName='Microsoft-Windows-TaskScheduler/Operational'; StartTime=(Get-Date).AddMinutes(-5)} -ErrorAction SilentlyContinue |
            Where-Object { $_.Message -like '*good-runner*' } | Select-Object -First 10 TimeCreated, Id, Message | Format-List
        throw 'Scheduled agent did not start.'
    }
} finally {
    Stop-ScheduledTask -TaskName 'good-runner' -ErrorAction SilentlyContinue
    Unregister-ScheduledTask -TaskName 'good-runner' -Confirm:$false -ErrorAction SilentlyContinue
    $env:LOCALAPPDATA = $oldLocalAppData
    Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue
}
