$ErrorActionPreference = 'Continue'
$dir = Split-Path -Parent $MyInvocation.MyCommand.Path
$daemonPath = Join-Path $dir 'daemon.ps1'
$shortcutName = 'DeepSeek峰时提醒.lnk'

$procs = @(Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" -ErrorAction SilentlyContinue |
    Where-Object { $_.CommandLine -and $_.CommandLine.IndexOf($daemonPath, [System.StringComparison]::OrdinalIgnoreCase) -ge 0 })
foreach ($p in $procs) {
    Stop-Process -Id $p.ProcessId -Force -ErrorAction SilentlyContinue
    Write-Output ('[停止] 守护进程 PID ' + $p.ProcessId)
}
if ($procs.Count -eq 0) { Write-Output '守护进程本来就没有在运行。' }

$lnk1 = Join-Path ([Environment]::GetFolderPath('Startup')) $shortcutName
$lnk2 = Join-Path $env:APPDATA ('Microsoft\Windows\Start Menu\Programs\' + $shortcutName)
foreach ($lnk in @($lnk1, $lnk2)) {
    if (Test-Path -LiteralPath $lnk) {
        Remove-Item -LiteralPath $lnk -Force
        Write-Output ('[删除] 快捷方式: ' + $lnk)
    }
}
Write-Output '已停用。程序文件仍保留在: ' + $dir