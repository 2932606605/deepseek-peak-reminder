param(
    [string]$ConfigPath = (Join-Path $PSScriptRoot 'config.json'),
    [switch]$Preview,
    [int]$PreviewDays = 16,
    [int]$PreviewCount = 28
)

$ErrorActionPreference = 'Stop'
$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
if (-not $ConfigPath) { $ConfigPath = Join-Path $scriptDir 'config.json' }
$inv = [System.Globalization.CultureInfo]::InvariantCulture

function Read-Config {
    $text = [System.IO.File]::ReadAllText($ConfigPath, [System.Text.Encoding]::UTF8)
    return ($text | ConvertFrom-Json)
}

# Returns every trigger occurrence from $from onward for $days days,
# already filtered to weekdays (optional) and excluding configured holidays.
function Get-TriggerList($cfg, [datetime]$from, [int]$days) {
    $result = New-Object System.Collections.ArrayList
    $holidays = @{}
    foreach ($h in @($cfg.holidays)) { $holidays[[string]$h] = $true }
    $triggers = @($cfg.triggers)
    $excludeWeekends = $true
    if ($null -ne $cfg.excludeWeekends) { $excludeWeekends = [bool]$cfg.excludeWeekends }

    for ($d = 0; $d -le $days; $d++) {
        $day = $from.Date.AddDays($d)
        if ($excludeWeekends) {
            if ($day.DayOfWeek -eq [DayOfWeek]::Saturday -or $day.DayOfWeek -eq [DayOfWeek]::Sunday) { continue }
        }
        $dateStr = $day.ToString('yyyy-MM-dd', $inv)
        if ($holidays.ContainsKey($dateStr)) { continue }
        for ($i = 0; $i -lt $triggers.Count; $i++) {
            $parts = ([string]$triggers[$i].time).Split(':')
            if ($parts.Count -lt 2) { continue }
            $dt = $day.AddHours([int]$parts[0]).AddMinutes([int]$parts[1])
            [void]$result.Add([pscustomobject]@{ Time = $dt; Index = $i; TimeText = [string]$triggers[$i].time })
        }
    }
    return ,$result
}

$cfg = Read-Config
$tz = [TimeZoneInfo]::FindSystemTimeZoneById([string]$cfg.timezone)
$now = [TimeZoneInfo]::ConvertTimeFromUtc([DateTime]::UtcNow, $tz)

if ($Preview) {
    'Now (' + $cfg.timezone + '): ' + $now.ToString('yyyy-MM-dd HH:mm:ss', $inv) + ' ' + $now.DayOfWeek
    $cands = Get-TriggerList $cfg $now $PreviewDays
    $shown = 0
    foreach ($c in $cands) {
        if ($c.Time -ge $now -and $shown -lt $PreviewCount) {
            '{0}  {1}' -f $c.Time.ToString('yyyy-MM-dd HH:mm ddd', $inv), $c.TimeText
            $shown++
        }
    }
    exit 0
}

# ------------------------------------------------------------ single instance
$mutex = New-Object System.Threading.Mutex($false, 'Local\DeepSeekPeakReminderDaemon')
$hasLock = $false
try { $hasLock = $mutex.WaitOne(0) } catch [System.Threading.AbandonedMutexException] { $hasLock = $true }
if (-not $hasLock) {
    exit 0
}

$logPath = Join-Path $scriptDir 'daemon.log'
function Write-Log([string]$msg) {
    try {
        $line = '[{0}] {1}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $msg
        if ((Test-Path -LiteralPath $logPath) -and ((Get-Item -LiteralPath $logPath).Length -gt 262144)) {
            Move-Item -LiteralPath $logPath -Destination ($logPath + '.old') -Force
        }
        Add-Content -LiteralPath $logPath -Value $line -Encoding UTF8
    } catch { }
}

Write-Log ('Daemon started. pid=' + $PID)

$cfgMtime = [DateTime]::MinValue
$cfgLoaded = $false
$fired = @{}
$nextShown = ''
$notifyPath = Join-Path $scriptDir 'notify.ps1'
$ps5 = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'

while ($true) {
    $sleepSec = 10
    try {
        $fi = Get-Item -LiteralPath $ConfigPath
        if (-not $cfgLoaded -or $fi.LastWriteTimeUtc -ne $cfgMtime) {
            $cfg = Read-Config
            $tz = [TimeZoneInfo]::FindSystemTimeZoneById([string]$cfg.timezone)
            $cfgMtime = $fi.LastWriteTimeUtc
            $cfgLoaded = $true
            $nextShown = ''
            Write-Log ('Config loaded: ' + @($cfg.triggers).Count + ' triggers, ' + @($cfg.holidays).Count + ' holiday dates, tz=' + $cfg.timezone)
        }

        $now = [TimeZoneInfo]::ConvertTimeFromUtc([DateTime]::UtcNow, $tz)

        $poll = 10
        if ($cfg.pollSeconds) { $poll = [int]$cfg.pollSeconds }
        if ($poll -lt 1) { $poll = 1 }
        $grace = 60
        if ($null -ne $cfg.graceSeconds) { $grace = [int]$cfg.graceSeconds }

        $sleepSec = $poll
        $cands = Get-TriggerList $cfg $now 16
        foreach ($c in $cands) {
            $key = $c.Time.ToString('yyyy-MM-dd HH:mm', $inv)
            if ($fired.ContainsKey($key)) { continue }
            $delta = ($c.Time - $now).TotalSeconds

            if ($delta -gt 0) {
                $wait = [int][Math]::Ceiling($delta)
                if ($wait -lt 1) { $wait = 1 }
                if ($wait -gt $poll) { $wait = $poll }
                $sleepSec = $wait
                if ($nextShown -ne $key) {
                    $nextShown = $key
                    Write-Log ('Next reminder: ' + $key + ' (in ' + [int]$delta + 's)')
                }
                break
            }
            elseif ($delta -ge (-1 * $grace)) {
                $fired[$key] = $true
                $argLine = '-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "' + $notifyPath + '" -Index ' + $c.Index + ' -ConfigPath "' + $ConfigPath + '"'
                Start-Process -FilePath $ps5 -ArgumentList $argLine -WindowStyle Hidden | Out-Null
                Write-Log ('Fired reminder: ' + $key + ' (trigger ' + $c.TimeText + ', delay ' + [int]($delta) + 's)')
                $sleepSec = 1
                break
            }
            else {
                $fired[$key] = $true
                Write-Log ('Skipped missed reminder: ' + $key + ' (' + [int](-$delta) + 's late, grace=' + $grace + 's)')
            }
        }
    }
    catch {
        Write-Log ('ERROR: ' + $_.Exception.Message)
        $sleepSec = 10
    }
    Start-Sleep -Seconds $sleepSec
}
