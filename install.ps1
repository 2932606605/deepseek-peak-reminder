param(
    [switch]$NoStart,
    [switch]$Restart
)

$ErrorActionPreference = 'Stop'
$dir = Split-Path -Parent $MyInvocation.MyCommand.Path
$configPath = Join-Path $dir 'config.json'
$daemonPath = Join-Path $dir 'daemon.ps1'
$vbsPath = Join-Path $dir 'start-hidden.vbs'
$shortcutName = 'DeepSeek峰时提醒.lnk'
$appId = 'DeepSeekPeakReminder'

# 1. sanity check
if (-not (Test-Path -LiteralPath $configPath)) { throw "找不到配置文件: $configPath" }
[void]([System.IO.File]::ReadAllText($configPath, [System.Text.Encoding]::UTF8) | ConvertFrom-Json)

function Get-DaemonProcesses {
    @(Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" -ErrorAction SilentlyContinue |
        Where-Object { $_.CommandLine -and $_.CommandLine.IndexOf($daemonPath, [System.StringComparison]::OrdinalIgnoreCase) -ge 0 })
}

# 2. stop old daemon if asked
if ($Restart) {
    foreach ($p in Get-DaemonProcesses) { Stop-Process -Id $p.ProcessId -Force -ErrorAction SilentlyContinue }
    Start-Sleep -Milliseconds 500
}

# 3. shortcuts (Startup + Start Menu) and AppUserModelID for toast notifications
Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;

public static class AumidHelper
{
    [StructLayout(LayoutKind.Sequential, Pack = 4)]
    public struct PROPERTYKEY { public Guid fmtid; public uint pid; }

    [StructLayout(LayoutKind.Sequential)]
    public struct PROPVARIANT { public ushort vt; public ushort r1; public ushort r2; public ushort r3; public IntPtr p; public IntPtr p2; }

    [ComImport, Guid("886D8EEB-8CF2-4446-8D02-CDBA1DBDCF99"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    public interface IPropertyStore
    {
        [PreserveSig] int GetCount(out uint cProps);
        [PreserveSig] int GetAt(uint iProp, out PROPERTYKEY pkey);
        [PreserveSig] int GetValue(ref PROPERTYKEY key, out PROPVARIANT pv);
        [PreserveSig] int SetValue(ref PROPERTYKEY key, ref PROPVARIANT pv);
        [PreserveSig] int Commit();
    }

    [DllImport("shell32.dll", CharSet = CharSet.Unicode)]
    private static extern int SHGetPropertyStoreFromParsingName(string pszPath, IntPtr pbc, uint flags, ref Guid riid, out IPropertyStore ppv);

    public static string SetAppUserModelId(string shortcutPath, string appId)
    {
        Guid iid = new Guid("886D8EEB-8CF2-4446-8D02-CDBA1DBDCF99");
        IPropertyStore store;
        int hr = SHGetPropertyStoreFromParsingName(shortcutPath, IntPtr.Zero, 2, ref iid, out store);
        if (hr != 0) return "SHGetPropertyStoreFromParsingName failed: 0x" + hr.ToString("X8");
        try
        {
            PROPERTYKEY key = new PROPERTYKEY();
            key.fmtid = new Guid("9F4C2855-9F79-4B39-A8D0-E1D42DE1D5F3");
            key.pid = 5;
            PROPVARIANT pv = new PROPVARIANT();
            pv.vt = 31;
            pv.p = Marshal.StringToCoTaskMemUni(appId);
            try
            {
                hr = store.SetValue(ref key, ref pv);
                if (hr < 0) return "SetValue failed: 0x" + hr.ToString("X8");
                hr = store.Commit();
                if (hr < 0) return "Commit failed: 0x" + hr.ToString("X8");
            }
            finally { Marshal.FreeCoTaskMem(pv.p); }
            return "OK";
        }
        finally { Marshal.ReleaseComObject(store); }
    }

    public static string GetAppUserModelId(string shortcutPath)
    {
        Guid iid = new Guid("886D8EEB-8CF2-4446-8D02-CDBA1DBDCF99");
        IPropertyStore store;
        int hr = SHGetPropertyStoreFromParsingName(shortcutPath, IntPtr.Zero, 0, ref iid, out store);
        if (hr != 0) return "";
        try
        {
            PROPERTYKEY key = new PROPERTYKEY();
            key.fmtid = new Guid("9F4C2855-9F79-4B39-A8D0-E1D42DE1D5F3");
            key.pid = 5;
            PROPVARIANT pv;
            hr = store.GetValue(ref key, out pv);
            if (hr != 0) return "";
            string s = pv.vt == 31 && pv.p != IntPtr.Zero ? Marshal.PtrToStringUni(pv.p) : "";
            if (pv.vt == 31 && pv.p != IntPtr.Zero) Marshal.FreeCoTaskMem(pv.p);
            return s;
        }
        finally { Marshal.ReleaseComObject(store); }
    }
}
'@

$wscript = Join-Path $env:SystemRoot 'System32\wscript.exe'
$wsh = New-Object -ComObject WScript.Shell

function New-ReminderShortcut([string]$lnkPath, [string]$description) {
    $sc = $wsh.CreateShortcut($lnkPath)
    $sc.TargetPath = $wscript
    $sc.Arguments = '"' + $vbsPath + '"'
    $sc.WorkingDirectory = $dir
    $sc.WindowStyle = 7
    $sc.Description = $description
    $sc.Save()
}

# 3a. Startup shortcut: launch daemon silently at logon
$startupLnk = Join-Path ([Environment]::GetFolderPath('Startup')) $shortcutName
New-ReminderShortcut $startupLnk 'DeepSeek 峰时提醒（工作日 9:00 / 12:00 / 14:00 / 18:00）'
Write-Output ('[OK] 开机自启快捷方式: ' + $startupLnk)

# 3b. Start Menu shortcut with AppUserModelID: gives toast notifications their own app name
$programsDir = Join-Path $env:APPDATA 'Microsoft\Windows\Start Menu\Programs'
$startMenuLnk = Join-Path $programsDir $shortcutName
New-ReminderShortcut $startMenuLnk 'DeepSeek 峰时提醒'
$r = [AumidHelper]::SetAppUserModelId($startMenuLnk, $appId)
if ($r -ne 'OK') { throw ('设置通知应用标识失败: ' + $r) }
$readBack = [AumidHelper]::GetAppUserModelId($startMenuLnk)
Write-Output ('[OK] 开始菜单快捷方式 + 通知标识 (' + $appId + ') 校验: ' + $readBack)

# 4. start now
if (-not $NoStart) {
    $procs = @(Get-DaemonProcesses)
    if ($procs.Count -gt 0) {
        Write-Output ('[OK] 后台守护进程已在运行 (PID ' + (($procs | ForEach-Object { $_.ProcessId }) -join ',') + ')')
    }
    else {
        Start-Process -FilePath $wscript -ArgumentList ('"' + $vbsPath + '"')
        for ($i = 0; $i -lt 40; $i++) {
            Start-Sleep -Seconds 1
            $procs = @(Get-DaemonProcesses)
            if ($procs.Count -gt 0) { break }
        }
        if ($procs.Count -gt 0) {
            Write-Output ('[OK] 后台守护进程已启动 (PID ' + (($procs | ForEach-Object { $_.ProcessId }) -join ',') + ')')
        }
        else {
            Write-Output '[WARN] 守护进程似乎没有启动，请查看 daemon.log'
        }
    }
}
Write-Output '安装完成。'