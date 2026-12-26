# Run by the uninstaller, elevated, for the donating user.
$ErrorActionPreference = 'Continue'
Stop-ScheduledTask -TaskName 'good-runner' -ErrorAction SilentlyContinue
Unregister-ScheduledTask -TaskName 'good-runner' -Confirm:$false -ErrorAction SilentlyContinue
Get-Process good-runner, gr-engine -ErrorAction SilentlyContinue | Stop-Process -Force
$data = Join-Path $env:LOCALAPPDATA 'good-runner'
Remove-Item -LiteralPath $data -Recurse -Force -ErrorAction SilentlyContinue
# Hyper-V stays on: other things on this PC may use it.
exit 0
