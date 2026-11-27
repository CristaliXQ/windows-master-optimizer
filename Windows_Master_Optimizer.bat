@echo off
setlocal EnableExtensions
title Windows 11 Optimizer
chcp 65001 >nul 2>&1
set "OPT_ARG=%~1"
set "OPT_FILE=%~f0"

net session >nul 2>&1
if %errorlevel% neq 0 (
    if "%OPT_ARG%"=="" (
        powershell -NoProfile -ExecutionPolicy Bypass -Command "Start-Process -FilePath $env:OPT_FILE -Verb RunAs"
    ) else (
        powershell -NoProfile -ExecutionPolicy Bypass -Command "Start-Process -FilePath $env:OPT_FILE -ArgumentList $env:OPT_ARG -Verb RunAs"
    )
    exit /b
)

set "OPT_DIR=%LOCALAPPDATA%\Win11Optimizer"
if not exist "%OPT_DIR%" mkdir "%OPT_DIR%" >nul 2>&1
set "OPT_PS=%OPT_DIR%\engine.ps1"

powershell -NoProfile -ExecutionPolicy Bypass -Command "[Console]::OutputEncoding=[System.Text.Encoding]::UTF8; $lines=[System.IO.File]::ReadAllLines($env:OPT_FILE,[System.Text.Encoding]::UTF8); $idx=[System.Array]::IndexOf($lines,':PSCORE'); if($idx -lt 0){exit 2}; $code=($lines[($idx+1)..($lines.Count-1)] -join [Environment]::NewLine); [System.IO.File]::WriteAllText($env:OPT_PS,$code,(New-Object System.Text.UTF8Encoding($true)))"
if %errorlevel% neq 0 (
    echo [ERROR] Failed to extract engine.
    pause
    exit /b 1
)

powershell -NoProfile -ExecutionPolicy Bypass -File "%OPT_PS%" "%OPT_ARG%"
set "RC=%errorlevel%"
if "%OPT_ARG%"=="" (
    if %RC% neq 0 pause
)
exit /b %RC%

:PSCORE
param([string]$Mode = '')

$ErrorActionPreference = 'SilentlyContinue'
[Console]::InputEncoding = [System.Text.Encoding]::UTF8
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$OutputEncoding = [System.Text.Encoding]::UTF8

$script:StateDir = Join-Path $env:LOCALAPPDATA 'Win11Optimizer'
if (-not (Test-Path $script:StateDir)) { New-Item -Path $script:StateDir -ItemType Directory -Force | Out-Null }
$script:BackupPath = Join-Path $script:StateDir 'backup_state.json'
$script:MouseGuardPath = Join-Path $script:StateDir 'mouse_guard.json'
$script:BenchHistoryPath = Join-Path $script:StateDir 'bench_history.json'

$nativeCode = @'
using System;
using System.Diagnostics;
using System.Runtime.InteropServices;

public static class Win11Native {
    [StructLayout(LayoutKind.Sequential)]
    public struct ANIMATIONINFO {
        public uint cbSize;
        public int iMinAnimate;
    }

    [StructLayout(LayoutKind.Sequential)]
    public struct LUID {
        public uint LowPart;
        public int HighPart;
    }

    [StructLayout(LayoutKind.Sequential)]
    public struct TOKEN_PRIVILEGES {
        public uint PrivilegeCount;
        public LUID Luid;
        public uint Attributes;
    }

    [StructLayout(LayoutKind.Sequential)]
    public struct MEMORYSTATUSEX {
        public uint dwLength;
        public uint dwMemoryLoad;
        public ulong ullTotalPhys;
        public ulong ullAvailPhys;
        public ulong ullTotalPageFile;
        public ulong ullAvailPageFile;
        public ulong ullTotalVirtual;
        public ulong ullAvailVirtual;
        public ulong ullAvailExtendedVirtual;
    }

    [StructLayout(LayoutKind.Sequential)]
    public struct PERFORMANCE_INFORMATION {
        public uint cb;
        public IntPtr CommitTotal;
        public IntPtr CommitLimit;
        public IntPtr CommitPeak;
        public IntPtr PhysicalTotal;
        public IntPtr PhysicalAvailable;
        public IntPtr SystemCache;
        public IntPtr KernelTotal;
        public IntPtr KernelPaged;
        public IntPtr KernelNonpaged;
        public IntPtr PageSize;
        public uint HandleCount;
        public uint ProcessCount;
        public uint ThreadCount;
    }

    [DllImport("user32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
    public static extern bool SystemParametersInfoW(uint uiAction, uint uiParam, IntPtr pvParam, uint fWinIni);

    [DllImport("user32.dll", SetLastError = true)]
    public static extern bool SystemParametersInfoW(uint uiAction, uint uiParam, ref int pvParam, uint fWinIni);

    [DllImport("user32.dll", SetLastError = true)]
    public static extern bool SystemParametersInfoW(uint uiAction, uint uiParam, int[] pvParam, uint fWinIni);

    [DllImport("user32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
    public static extern IntPtr SendMessageTimeoutW(IntPtr hWnd, uint Msg, UIntPtr wParam, string lParam, uint fuFlags, uint uTimeout, out UIntPtr lpdwResult);

    [DllImport("kernel32.dll", SetLastError = true)]
    public static extern bool GlobalMemoryStatusEx(ref MEMORYSTATUSEX lpBuffer);

    [DllImport("psapi.dll", SetLastError = true)]
    public static extern bool GetPerformanceInfo(out PERFORMANCE_INFORMATION pPerformanceInformation, uint cb);

    [DllImport("advapi32.dll", SetLastError = true)]
    public static extern bool OpenProcessToken(IntPtr ProcessHandle, uint DesiredAccess, out IntPtr TokenHandle);

    [DllImport("advapi32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
    public static extern bool LookupPrivilegeValueW(string lpSystemName, string lpName, out LUID lpLuid);

    [DllImport("advapi32.dll", SetLastError = true)]
    public static extern bool AdjustTokenPrivileges(IntPtr TokenHandle, bool DisableAllPrivileges, ref TOKEN_PRIVILEGES NewState, uint BufferLength, IntPtr PreviousState, IntPtr ReturnLength);

    [DllImport("kernel32.dll", SetLastError = true)]
    public static extern bool CloseHandle(IntPtr hObject);

    [DllImport("ntdll.dll")]
    public static extern int NtSetSystemInformation(int SystemInformationClass, ref int SystemInformation, int SystemInformationLength);

    public static void SetAnimationsEnabled(bool enable) {
        IntPtr val = enable ? (IntPtr)1 : IntPtr.Zero;
        uint flags = 3;
        SystemParametersInfoW(0x1043, 0, val, flags);
        SystemParametersInfoW(0x103F, 0, val, flags);
        SystemParametersInfoW(0x1003, 0, val, flags);
        SystemParametersInfoW(0x1005, 0, val, flags);
        SystemParametersInfoW(0x1007, 0, val, flags);
        SystemParametersInfoW(0x1017, 0, val, flags);
        SystemParametersInfoW(0x1015, 0, val, flags);
        SystemParametersInfoW(0x1013, 0, val, flags);
        SystemParametersInfoW(0x0025, 1, IntPtr.Zero, flags);

        ANIMATIONINFO ai = new ANIMATIONINFO();
        ai.cbSize = (uint)Marshal.SizeOf(typeof(ANIMATIONINFO));
        ai.iMinAnimate = enable ? 1 : 0;
        IntPtr ptr = Marshal.AllocHGlobal((int)ai.cbSize);
        try {
            Marshal.StructureToPtr(ai, ptr, false);
            SystemParametersInfoW(0x0049, ai.cbSize, ptr, flags);
        } finally {
            Marshal.FreeHGlobal(ptr);
        }

        UIntPtr res;
        SendMessageTimeoutW((IntPtr)0xffff, 0x001A, UIntPtr.Zero, "WindowMetrics", 2, 500, out res);
        SendMessageTimeoutW((IntPtr)0xffff, 0x001A, UIntPtr.Zero, "Environment", 2, 500, out res);
    }

    public static bool GetClientAreaAnimation() {
        int val = 1;
        SystemParametersInfoW(0x1042, 0, ref val, 0);
        return val != 0;
    }

    public static int GetMouseSpeed() {
        int spd = -1;
        SystemParametersInfoW(0x0070, 0, ref spd, 0);
        return spd;
    }

    public static string GetMouseAccel() {
        int[] arr = new int[3];
        SystemParametersInfoW(0x0003, 0, arr, 0);
        return arr[0] + "," + arr[1] + "," + arr[2];
    }

    public static bool PurgeStandbyList() {
        IntPtr hToken;
        if (!OpenProcessToken(Process.GetCurrentProcess().Handle, 0x0020 | 0x0008, out hToken)) return false;
        try {
            LUID luid;
            if (!LookupPrivilegeValueW(null, "SeProfileSingleProcessPrivilege", out luid)) return false;
            TOKEN_PRIVILEGES tp = new TOKEN_PRIVILEGES();
            tp.PrivilegeCount = 1;
            tp.Luid = luid;
            tp.Attributes = 2;
            if (!AdjustTokenPrivileges(hToken, false, ref tp, 0, IntPtr.Zero, IntPtr.Zero)) return false;
            int cmd = 4;
            int ntStatus = NtSetSystemInformation(80, ref cmd, 4);
            return ntStatus == 0;
        } finally {
            CloseHandle(hToken);
        }
    }

    public static double[] GetPerfMetrics() {
        PERFORMANCE_INFORMATION pi = new PERFORMANCE_INFORMATION();
        pi.cb = (uint)Marshal.SizeOf(typeof(PERFORMANCE_INFORMATION));
        if (!GetPerformanceInfo(out pi, pi.cb)) return new double[7];
        ulong pageSize = (ulong)pi.PageSize.ToInt64();
        double totalMB = ((ulong)pi.PhysicalTotal.ToInt64() * pageSize) / 1048576.0;
        double availMB = ((ulong)pi.PhysicalAvailable.ToInt64() * pageSize) / 1048576.0;
        double commitMB = ((ulong)pi.CommitTotal.ToInt64() * pageSize) / 1048576.0;
        double commitLimitMB = ((ulong)pi.CommitLimit.ToInt64() * pageSize) / 1048576.0;
        double nonPagedMB = ((ulong)pi.KernelNonpaged.ToInt64() * pageSize) / 1048576.0;
        return new double[] { totalMB, availMB, commitMB, commitLimitMB, nonPagedMB, (double)pi.HandleCount, (double)pi.ProcessCount };
    }

    public static double BenchCpuSingle(int iterations) {
        Stopwatch sw = Stopwatch.StartNew();
        double acc = 1.000123;
        ulong h = 0x9e3779b97f4a7c15UL;
        for (int i = 1; i <= iterations; i++) {
            h ^= (ulong)i * 0xbf58476d1ce4e5b9UL;
            h = (h << 13) | (h >> 51);
            acc += Math.Sqrt((double)(i & 1023) + 1.5) * 0.00001;
        }
        sw.Stop();
        if (acc < 0 && h == 0) return 0;
        double sec = Math.Max(0.001, sw.Elapsed.TotalSeconds);
        return Math.Round((iterations / 1000000.0) / sec * 100.0, 1);
    }

    public static double BenchCpuMulti(int iterationsPerThread) {
        int threads = Math.Max(1, Environment.ProcessorCount);
        Stopwatch sw = Stopwatch.StartNew();
        System.Threading.Tasks.Parallel.For(0, threads, t => {
            double acc = 1.000123 + t;
            ulong h = 0x9e3779b97f4a7c15UL + (ulong)t;
            for (int i = 1; i <= iterationsPerThread; i++) {
                h ^= (ulong)i * 0xbf58476d1ce4e5b9UL;
                h = (h << 13) | (h >> 51);
                acc += Math.Sqrt((double)(i & 1023) + 1.5) * 0.00001;
            }
            if (acc < 0 && h == 0) GC.KeepAlive(acc);
        });
        sw.Stop();
        double sec = Math.Max(0.001, sw.Elapsed.TotalSeconds);
        return Math.Round(((double)threads * iterationsPerThread / 1000000.0) / sec * 100.0, 1);
    }

    public static double BenchRamThroughputMBs() {
        int sizeBytes = 64 * 1024 * 1024;
        byte[] src = new byte[sizeBytes];
        byte[] dst = new byte[sizeBytes];
        for (int i = 0; i < sizeBytes; i += 4096) src[i] = (byte)(i & 0xFF);
        Buffer.BlockCopy(src, 0, dst, 0, sizeBytes);
        int loops = 16;
        Stopwatch sw = Stopwatch.StartNew();
        for (int k = 0; k < loops; k++) {
            Buffer.BlockCopy(src, 0, dst, 0, sizeBytes);
        }
        sw.Stop();
        double totalMB = (double)sizeBytes * loops / 1048576.0;
        return Math.Round(totalMB / Math.Max(0.001, sw.Elapsed.TotalSeconds), 1);
    }

    public static double[] BenchDisk(string filePath) {
        int sizeMB = 48;
        int blockSize = 1024 * 1024;
        byte[] buf = new byte[blockSize];
        new Random(42).NextBytes(buf);
        double writeMBs = 0;
        double readMBs = 0;
        try {
            Stopwatch sw = Stopwatch.StartNew();
            using (var fs = new System.IO.FileStream(filePath, System.IO.FileMode.Create, System.IO.FileAccess.Write, System.IO.FileShare.None, blockSize, System.IO.FileOptions.WriteThrough)) {
                for (int i = 0; i < sizeMB; i++) fs.Write(buf, 0, blockSize);
                fs.Flush(true);
            }
            sw.Stop();
            writeMBs = Math.Round(sizeMB / Math.Max(0.001, sw.Elapsed.TotalSeconds), 1);

            Stopwatch sw2 = Stopwatch.StartNew();
            using (var fs = new System.IO.FileStream(filePath, System.IO.FileMode.Open, System.IO.FileAccess.Read, System.IO.FileShare.None, blockSize, System.IO.FileOptions.SequentialScan)) {
                while (fs.Read(buf, 0, blockSize) > 0) {}
            }
            sw2.Stop();
            readMBs = Math.Round(sizeMB / Math.Max(0.001, sw2.Elapsed.TotalSeconds), 1);
        } finally {
            try { if (System.IO.File.Exists(filePath)) System.IO.File.Delete(filePath); } catch {}
        }
        return new double[] { writeMBs, readMBs };
    }
}
'@

if (-not ([System.Management.Automation.PSTypeName]'Win11Native').Type) {
    Add-Type -TypeDefinition $nativeCode
}

function Write-Head([string]$Text) {
    Write-Host ''
    Write-Host ('======================================================================') -ForegroundColor DarkCyan
    Write-Host ("  $Text") -ForegroundColor Cyan
    Write-Host ('======================================================================') -ForegroundColor DarkCyan
}

function Write-Ok([string]$Msg) { Write-Host "  [OK]   $Msg" -ForegroundColor Green }
function Write-Warn([string]$Msg) { Write-Host "  [WARN] $Msg" -ForegroundColor Yellow }
function Write-Fail([string]$Msg) { Write-Host "  [FAIL] $Msg" -ForegroundColor Red }
function Write-Info([string]$Msg) { Write-Host "  [INFO] $Msg" -ForegroundColor Gray }

function Get-MouseTouchpadSnapshot {
    $mouseObj = @{}
    $mousePath = 'HKCU:\Control Panel\Mouse'
    if (Test-Path $mousePath) {
        $item = Get-ItemProperty $mousePath
        foreach ($p in $item.PSObject.Properties) {
            if ($p.Name -notlike 'PS*') {
                if ($p.Value -is [byte[]]) {
                    $mouseObj[$p.Name] = [Convert]::ToBase64String($p.Value)
                } else {
                    $mouseObj[$p.Name] = [string]$p.Value
                }
            }
        }
    }
    $tpObj = @{}
    $tpPath = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\PrecisionTouchPad'
    if (Test-Path $tpPath) {
        $item = Get-ItemProperty $tpPath
        foreach ($p in $item.PSObject.Properties) {
            if ($p.Name -notlike 'PS*') {
                $tpObj[$p.Name] = [string]$p.Value
            }
        }
    }
    $snap = [ordered]@{
        MouseReg = ($mouseObj.GetEnumerator() | Sort-Object Name | ForEach-Object { "$($_.Name)=$($_.Value)" }) -join ';'
        TouchpadReg = ($tpObj.GetEnumerator() | Sort-Object Name | ForEach-Object { "$($_.Name)=$($_.Value)" }) -join ';'
        LiveSpeed = [Win11Native]::GetMouseSpeed()
        LiveAccel = [Win11Native]::GetMouseAccel()
    }
    $raw = "$($snap.MouseReg)|$($snap.TouchpadReg)|$($snap.LiveSpeed)|$($snap.LiveAccel)"
    $sha = [System.Security.Cryptography.SHA256]::Create()
    $hashBytes = $sha.ComputeHash([System.Text.Encoding]::UTF8.GetBytes($raw))
    $snap['Hash'] = ([BitConverter]::ToString($hashBytes)).Replace('-', '')
    return [PSCustomObject]$snap
}

function Save-MouseGuardIfMissing {
    $snap = Get-MouseTouchpadSnapshot
    if (-not (Test-Path $script:MouseGuardPath)) {
        $snap | ConvertTo-Json -Depth 4 | Set-Content -Path $script:MouseGuardPath -Encoding UTF8
    }
    return $snap
}

function Test-SystemDiskIsHDD {
    $sysDriveLetter = ($env:SystemDrive).TrimEnd(':')
    $part = Get-Partition -DriveLetter $sysDriveLetter -ErrorAction SilentlyContinue
    if ($part) {
        $disk = Get-PhysicalDisk | Where-Object { $_.DeviceId -eq $part.DiskNumber } | Select-Object -First 1
        if ($disk -and $disk.MediaType -eq 'HDD') { return $true }
    }
    $allDisks = @(Get-PhysicalDisk -ErrorAction SilentlyContinue)
    if ($allDisks.Count -gt 0 -and ($allDisks | Where-Object { $_.MediaType -in @('SSD','NVMe') }).Count -eq 0) {
        return $true
    }
    return $false
}

function Get-RegistrySpecs {
    return @(
        @{ Path='HKCU:\Control Panel\Desktop\WindowMetrics'; Name='MinAnimate'; Value='0'; Type='String' },
        @{ Path='HKCU:\Control Panel\Desktop'; Name='MenuShowDelay'; Value='0'; Type='String' },
        @{ Path='HKCU:\Control Panel\Desktop'; Name='UserPreferencesMask'; Value=[byte[]](0x90,0x12,0x03,0x80,0x10,0x00,0x00,0x00); Type='Binary' },
        @{ Path='HKCU:\Control Panel\Desktop'; Name='DragFullWindows'; Value='1'; Type='String' },
        @{ Path='HKCU:\Control Panel\Desktop'; Name='AutoEndTasks'; Value='1'; Type='String' },
        @{ Path='HKCU:\Control Panel\Desktop'; Name='HungAppTimeout'; Value='2000'; Type='String' },
        @{ Path='HKCU:\Control Panel\Desktop'; Name='WaitToKillAppTimeout'; Value='3000'; Type='String' },
        @{ Path='HKCU:\Control Panel\Desktop'; Name='ForegroundLockTimeout'; Value=0; Type='DWord' },
        @{ Path='HKLM:\SYSTEM\CurrentControlSet\Control'; Name='WaitToKillServiceTimeout'; Value='3000'; Type='String' },
        @{ Path='HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\VisualEffects'; Name='VisualFXSetting'; Value=3; Type='DWord' },
        @{ Path='HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced'; Name='TaskbarAnimations'; Value=0; Type='DWord' },
        @{ Path='HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced'; Name='ListviewAlphaSelect'; Value=0; Type='DWord' },
        @{ Path='HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced'; Name='ListviewShadow'; Value=0; Type='DWord' },
        @{ Path='HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced'; Name='ShowTaskViewButton'; Value=0; Type='DWord' },
        @{ Path='HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced'; Name='TaskbarDa'; Value=0; Type='DWord' },
        @{ Path='HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced'; Name='TaskbarMn'; Value=0; Type='DWord' },
        @{ Path='HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced'; Name='ShowCopilotButton'; Value=0; Type='DWord' },
        @{ Path='HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced'; Name='Start_IrisRecommendations'; Value=0; Type='DWord' },
        @{ Path='HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced'; Name='ShowRecommendations'; Value=0; Type='DWord' },
        @{ Path='HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced'; Name='ShowSyncProviderNotifications'; Value=0; Type='DWord' },
        @{ Path='HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced'; Name='EnableBalloonTips'; Value=0; Type='DWord' },
        @{ Path='HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced'; Name='FolderContentsInfoTip'; Value=0; Type='DWord' },
        @{ Path='HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Serialize'; Name='StartupDelayInMSec'; Value=0; Type='DWord' },
        @{ Path='HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize'; Name='EnableTransparency'; Value=0; Type='DWord' },
        @{ Path='HKCU:\Software\Microsoft\Windows\DWM'; Name='EnableAeroPeek'; Value=0; Type='DWord' },
        @{ Path='HKCU:\Software\Microsoft\Windows\DWM'; Name='AlwaysHibernateThumbnails'; Value=0; Type='DWord' },
        @{ Path='HKCU:\Software\Microsoft\Windows\DWM'; Name='AnimationsShiftKey'; Value=0; Type='DWord' },
        @{ Path='HKLM:\SYSTEM\CurrentControlSet\Control\PriorityControl'; Name='Win32PrioritySeparation'; Value=38; Type='DWord' },
        @{ Path='HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Memory Management'; Name='LargeSystemCache'; Value=0; Type='DWord' },
        @{ Path='HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Memory Management'; Name='ClearPageFileAtShutdown'; Value=0; Type='DWord' },
        @{ Path='HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection'; Name='AllowTelemetry'; Value=0; Type='DWord' },
        @{ Path='HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection'; Name='DoNotShowFeedbackNotifications'; Value=1; Type='DWord' },
        @{ Path='HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection'; Name='AllowDeviceNameInWindowsTelemetry'; Value=0; Type='DWord' },
        @{ Path='HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\DataCollection'; Name='AllowTelemetry'; Value=0; Type='DWord' },
        @{ Path='HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\DataCollection'; Name='MaxTelemetryAllowed'; Value=0; Type='DWord' },
        @{ Path='HKLM:\SOFTWARE\Policies\Microsoft\Windows\AppCompat'; Name='AITEnable'; Value=0; Type='DWord' },
        @{ Path='HKLM:\SOFTWARE\Policies\Microsoft\Windows\AppCompat'; Name='DisableInventory'; Value=1; Type='DWord' },
        @{ Path='HKLM:\SOFTWARE\Policies\Microsoft\Windows\AppCompat'; Name='DisablePCA'; Value=1; Type='DWord' },
        @{ Path='HKLM:\SOFTWARE\Policies\Microsoft\Windows\AppCompat'; Name='DisableUAR'; Value=1; Type='DWord' },
        @{ Path='HKLM:\SOFTWARE\Policies\Microsoft\Windows\Windows Error Reporting'; Name='Disabled'; Value=1; Type='DWord' },
        @{ Path='HKLM:\SOFTWARE\Policies\Microsoft\Windows\Windows Error Reporting'; Name='DontSendAdditionalData'; Value=1; Type='DWord' },
        @{ Path='HKLM:\SOFTWARE\Policies\Microsoft\Windows\DeliveryOptimization'; Name='DODownloadMode'; Value=0; Type='DWord' },
        @{ Path='HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\DeliveryOptimization\Config'; Name='DODownloadMode'; Value=0; Type='DWord' },
        @{ Path='HKLM:\SOFTWARE\Policies\Microsoft\Dsh'; Name='AllowNewsAndInterests'; Value=0; Type='DWord' },
        @{ Path='HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsCopilot'; Name='TurnOffWindowsCopilot'; Value=1; Type='DWord' },
        @{ Path='HKCU:\Software\Policies\Microsoft\Windows\WindowsCopilot'; Name='TurnOffWindowsCopilot'; Value=1; Type='DWord' },
        @{ Path='HKCU:\Software\Policies\Microsoft\Windows\Explorer'; Name='DisableSearchBoxSuggestions'; Value=1; Type='DWord' },
        @{ Path='HKCU:\Software\Policies\Microsoft\Windows\Explorer'; Name='HideRecommendedSection'; Value=1; Type='DWord' },
        @{ Path='HKLM:\SOFTWARE\Policies\Microsoft\Windows\Windows Search'; Name='AllowCortana'; Value=0; Type='DWord' },
        @{ Path='HKLM:\SOFTWARE\Policies\Microsoft\Windows\Windows Search'; Name='DisableWebSearch'; Value=1; Type='DWord' },
        @{ Path='HKLM:\SOFTWARE\Policies\Microsoft\Windows\Windows Search'; Name='ConnectedSearchUseWeb'; Value=0; Type='DWord' },
        @{ Path='HKLM:\SOFTWARE\Policies\Microsoft\Edge'; Name='StartupBoostEnabled'; Value=0; Type='DWord' },
        @{ Path='HKLM:\SOFTWARE\Policies\Microsoft\Edge'; Name='BackgroundModeEnabled'; Value=0; Type='DWord' },
        @{ Path='HKLM:\SOFTWARE\Policies\Microsoft\Edge'; Name='MetricsReportingEnabled'; Value=0; Type='DWord' },
        @{ Path='HKCU:\Software\Microsoft\Windows\CurrentVersion\Privacy'; Name='TailoredExperiencesWithDiagnosticDataEnabled'; Value=0; Type='DWord' },
        @{ Path='HKCU:\Software\Microsoft\Windows\CurrentVersion\AdvertisingInfo'; Name='Enabled'; Value=0; Type='DWord' },
        @{ Path='HKCU:\Software\Microsoft\Siuf\Rules'; Name='NumberOfSIUFInPeriod'; Value=0; Type='DWord' },
        @{ Path='HKCU:\Software\Microsoft\Siuf\Rules'; Name='PeriodInNanoSeconds'; Value=0; Type='DWord' },
        @{ Path='HKCU:\Software\Microsoft\InputPersonalization'; Name='RestrictImplicitInkCollection'; Value=1; Type='DWord' },
        @{ Path='HKCU:\Software\Microsoft\InputPersonalization'; Name='RestrictImplicitTextCollection'; Value=1; Type='DWord' },
        @{ Path='HKCU:\Software\Microsoft\InputPersonalization\TrainedDataStore'; Name='HarvestContacts'; Value=0; Type='DWord' },
        @{ Path='HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager'; Name='SilentInstalledAppsEnabled'; Value=0; Type='DWord' },
        @{ Path='HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager'; Name='SystemPaneSuggestionsEnabled'; Value=0; Type='DWord' },
        @{ Path='HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager'; Name='SoftLandingEnabled'; Value=0; Type='DWord' },
        @{ Path='HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager'; Name='RotatingLockScreenEnabled'; Value=0; Type='DWord' },
        @{ Path='HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager'; Name='RotatingLockScreenOverlayEnabled'; Value=0; Type='DWord' },
        @{ Path='HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager'; Name='SubscribedContent-338388Enabled'; Value=0; Type='DWord' },
        @{ Path='HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager'; Name='SubscribedContent-338389Enabled'; Value=0; Type='DWord' },
        @{ Path='HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager'; Name='SubscribedContent-338393Enabled'; Value=0; Type='DWord' },
        @{ Path='HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager'; Name='SubscribedContent-353694Enabled'; Value=0; Type='DWord' },
        @{ Path='HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager'; Name='SubscribedContent-353696Enabled'; Value=0; Type='DWord' },
        @{ Path='HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager'; Name='SubscribedContent-353698Enabled'; Value=0; Type='DWord' },
        @{ Path='HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager'; Name='SubscribedContent-310093Enabled'; Value=0; Type='DWord' },
        @{ Path='HKCU:\Software\Microsoft\Windows\CurrentVersion\BackgroundAccessApplications'; Name='GlobalUserDisabled'; Value=1; Type='DWord' },
        @{ Path='HKCU:\System\GameConfigStore'; Name='GameDVR_Enabled'; Value=0; Type='DWord' },
        @{ Path='HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\GameDVR'; Name='AppCaptureEnabled'; Value=0; Type='DWord' },
        @{ Path='HKLM:\SOFTWARE\Policies\Microsoft\Windows\GameDVR'; Name='AllowGameDVR'; Value=0; Type='DWord' },
        @{ Path='HKCU:\Software\Microsoft\GameBar'; Name='UseNexusForGameBarEnabled'; Value=0; Type='DWord' },
        @{ Path='HKCU:\Software\Microsoft\GameBar'; Name='ShowStartupPanel'; Value=0; Type='DWord' },
        @{ Path='HKCU:\Software\Microsoft\GameBar'; Name='AutoGameModeEnabled'; Value=1; Type='DWord' },
        @{ Path='HKCU:\Software\Microsoft\GameBar'; Name='AllowAutoGameMode'; Value=1; Type='DWord' },
        @{ Path='HKLM:\SOFTWARE\Microsoft\PolicyManager\default\ApplicationManagement\AllowGameDVR'; Name='value'; Value=0; Type='DWord' },
        @{ Path='HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile'; Name='SystemResponsiveness'; Value=0; Type='DWord' },
        @{ Path='HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile'; Name='NetworkThrottlingIndex'; Value=-1; Type='DWord' },
        @{ Path='HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile\Tasks\Games'; Name='GPU Priority'; Value=8; Type='DWord' },
        @{ Path='HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile\Tasks\Games'; Name='Priority'; Value=6; Type='DWord' },
        @{ Path='HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile\Tasks\Games'; Name='Scheduling Category'; Value='High'; Type='String' },
        @{ Path='HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile\Tasks\Games'; Name='SFIO Priority'; Value='High'; Type='String' },
        @{ Path='HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\kernel'; Name='GlobalTimerResolutionRequests'; Value=1; Type='DWord' },
        @{ Path='HKLM:\SYSTEM\CurrentControlSet\Control\Power\PowerThrottling'; Name='PowerThrottlingOff'; Value=1; Type='DWord' },
        @{ Path='HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers'; Name='HwSchMode'; Value=2; Type='DWord' },
        @{ Path='HKLM:\SOFTWARE\Microsoft\Windows\Dwm'; Name='OverlayTestMode'; Value=5; Type='DWord' }
    )
}

function Get-TelemetryServicesList {
    return @(
        'DiagTrack',
        'dmwappushservice',
        'diagnosticshub.standardcollector.service',
        'WerSvc',
        'RetailDemo',
        'MapsBroker',
        'DusmSvc',
        'edgeupdate',
        'edgeupdatem'
    )
}

function Get-TelemetryTasksList {
    return @(
        '\Microsoft\Windows\Application Experience\Microsoft Compatibility Appraiser',
        '\Microsoft\Windows\Application Experience\ProgramDataUpdater',
        '\Microsoft\Windows\Application Experience\StartupAppTask',
        '\Microsoft\Windows\Customer Experience Improvement Program\Consolidator',
        '\Microsoft\Windows\Customer Experience Improvement Program\UsbCeip',
        '\Microsoft\Windows\DiskDiagnostic\Microsoft-Windows-DiskDiagnosticDataCollector',
        '\Microsoft\Windows\Feedback\Siuf\DmClient',
        '\Microsoft\Windows\Feedback\Siuf\DmClientOnScenarioDownload',
        '\Microsoft\Windows\Windows Error Reporting\QueueReporting',
        '\Microsoft\Windows\Power Efficiency Diagnostics\AnalyzeSystem',
        '\Microsoft\Windows\Maps\MapsUpdateTask',
        '\Microsoft\Windows\Maps\MapsToastTask',
        '\Microsoft\Windows\Device Information\Device'
    )
}

function Get-AutologgerNames {
    return @('Diagtrack-Listener', 'AutoLogger-Diagtrack-Listener', 'SQMLogger')
}

function Get-ActivePowerSchemeGuid {
    $out = (& powercfg.exe /getactivescheme 2>$null | Out-String)
    if ($out -match '([0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12})') {
        return $Matches[1].ToLowerInvariant()
    }
    return ''
}

function Set-OptimalPowerSchemeIfDefault {
    $active = Get-ActivePowerSchemeGuid
    if (-not $active) { return $null }
    $defaultSlow = @('381b4222-f694-41f0-9685-ff5bb260df2e', 'a1841308-3541-4fab-bc81-f71556f20b4a')
    if ($defaultSlow -notcontains $active) {
        return @{ Changed = $false; Active = $active }
    }
    $listOut = (& powercfg.exe /list 2>$null | Out-String)
    $preferred = @('e9a42b02-d5df-448d-aa00-03f14749eb61', '8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c')
    foreach ($pg in $preferred) {
        if ($listOut -match $pg) {
            & powercfg.exe /setactive $pg *> $null
            if ($LASTEXITCODE -eq 0) {
                return @{ Changed = $true; Old = $active; New = $pg }
            }
        }
    }
    if ($listOut -match '([0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12})\s+\([^\)]*(?:Максимальная производительность|Высокая производительность|Ultimate Performance|High performance)[^\)]*\)') {
        $pg = $Matches[1].ToLowerInvariant()
        & powercfg.exe /setactive $pg *> $null
        if ($LASTEXITCODE -eq 0) {
            return @{ Changed = $true; Old = $active; New = $pg }
        }
    }
    return @{ Changed = $false; Active = $active }
}

function New-WinRestorePoint {
    $srReg = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\SystemRestore'
    try {
        if (-not (Test-Path $srReg)) { New-Item -Path $srReg -Force | Out-Null }
        Set-ItemProperty -Path $srReg -Name 'SystemRestorePointCreationFrequency' -Value 0 -Type DWord -Force
    } catch {}
    $sysDrive = ($env:SystemDrive.TrimEnd('\')) + '\'
    try {
        Enable-ComputerRestore -Drive $sysDrive -ErrorAction SilentlyContinue *> $null
    } catch {}
    $desc = 'Win11Optimizer_' + (Get-Date -Format 'yyyyMMdd_HHmm')
    try {
        $srClass = Get-CimClass -Namespace 'root/default' -ClassName 'SystemRestore' -ErrorAction Stop
        $res = Invoke-CimMethod -CimClass $srClass -MethodName 'CreateRestorePoint' -Arguments @{
            Description = $desc
            RestorePointType = [uint32]12
            EventType = [uint32]100
        } -ErrorAction Stop
        if ($res.ReturnValue -eq 0) {
            return @{ Ok = $true; Description = $desc }
        }
    } catch {}
    try {
        Checkpoint-Computer -Description $desc -RestorePointType 'MODIFY_SETTINGS' -ErrorAction Stop *> $null
        return @{ Ok = $true; Description = $desc }
    } catch {
        return @{ Ok = $false; Error = $_.Exception.Message }
    }
}

function Capture-RegSpec([hashtable]$spec) {
    $exists = $false
    $oldVal = $null
    $oldKind = 'Unknown'
    if (Test-Path $spec.Path) {
        try {
            $rk = Get-Item -Path $spec.Path -ErrorAction Stop
            $valNames = $rk.GetValueNames()
            if ($valNames -contains $spec.Name) {
                $exists = $true
                $raw = $rk.GetValue($spec.Name, $null, [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
                $oldKind = [string]$rk.GetValueKind($spec.Name)
                if ($raw -is [byte[]]) {
                    $oldVal = [Convert]::ToBase64String($raw)
                } else {
                    $oldVal = [string]$raw
                }
            }
        } catch {}
    }
    return [ordered]@{
        Path = $spec.Path
        Name = $spec.Name
        Existed = $exists
        Kind = $oldKind
        Value = $oldVal
    }
}

function Sync-BackupState {
    if (Test-Path $script:BackupPath) {
        try {
            $existing = Get-Content -Path $script:BackupPath -Raw -Encoding UTF8 | ConvertFrom-Json
            $regList = [System.Collections.ArrayList]@($existing.Registry)
            $regKeys = @{}
            foreach ($r in $regList) { $regKeys[($r.Path + '|' + $r.Name).ToLowerInvariant()] = $true }
            $updated = $false
            foreach ($spec in (Get-RegistrySpecs)) {
                $k = ($spec.Path + '|' + $spec.Name).ToLowerInvariant()
                if (-not $regKeys.ContainsKey($k)) {
                    [void]$regList.Add((Capture-RegSpec $spec))
                    $regKeys[$k] = $true
                    $updated = $true
                }
            }
            $svcList = [System.Collections.ArrayList]@($existing.Services)
            $svcKeys = @{}
            foreach ($s in $svcList) { $svcKeys[$s.Name.ToLowerInvariant()] = $true }
            foreach ($sn in ((Get-TelemetryServicesList) + @('SysMain'))) {
                if (-not $svcKeys.ContainsKey($sn.ToLowerInvariant())) {
                    $sObj = Get-Service -Name $sn -ErrorAction SilentlyContinue
                    if ($sObj) {
                        [void]$svcList.Add([ordered]@{ Name = $sn; StartType = [string]$sObj.StartType; Status = [string]$sObj.Status })
                        $updated = $true
                    }
                }
            }
            if (-not $existing.PSObject.Properties['PowerScheme']) {
                $existing | Add-Member -NotePropertyName 'PowerScheme' -NotePropertyValue (Get-ActivePowerSchemeGuid) -Force
                $updated = $true
            }
            if ($updated) {
                $existing.Registry = @($regList)
                $existing.Services = @($svcList)
                $existing | ConvertTo-Json -Depth 6 | Set-Content -Path $script:BackupPath -Encoding UTF8
            }
        } catch {}
        return $false
    }
    $regBackups = @()
    foreach ($spec in (Get-RegistrySpecs)) {
        $regBackups += Capture-RegSpec $spec
    }

    $svcBackups = @()
    $allSvcs = (Get-TelemetryServicesList) + @('SysMain')
    foreach ($sn in $allSvcs) {
        $s = Get-Service -Name $sn -ErrorAction SilentlyContinue
        if ($s) {
            $svcBackups += [ordered]@{
                Name = $sn
                StartType = [string]$s.StartType
                Status = [string]$s.Status
            }
        }
    }

    $taskBackups = @()
    foreach ($tn in (Get-TelemetryTasksList)) {
        $tPath = Split-Path $tn -Parent
        $tName = Split-Path $tn -Leaf
        $t = Get-ScheduledTask -TaskPath ($tPath + '\') -TaskName $tName -ErrorAction SilentlyContinue
        if ($t) {
            $taskBackups += [ordered]@{
                FullPath = $tn
                State = [string]$t.State
            }
        }
    }

    $etwBackups = @()
    foreach ($en in (Get-AutologgerNames)) {
        $ep = "HKLM:\SYSTEM\CurrentControlSet\Control\WMI\Autologger\$en"
        $st = $null
        if (Test-Path $ep) {
            $st = (Get-ItemProperty -Path $ep -Name 'Start' -ErrorAction SilentlyContinue).Start
        }
        $etwBackups += [ordered]@{
            Name = $en
            Start = $st
        }
    }

    $mm = Get-MMAgent -ErrorAction SilentlyContinue
    $backup = [ordered]@{
        CreatedAt = (Get-Date).ToString('o')
        OSBuild = [Environment]::OSVersion.Version.Build
        MemoryCompression = if ($mm) { [bool]$mm.MemoryCompression } else { $true }
        PowerScheme = Get-ActivePowerSchemeGuid
        Registry = $regBackups
        Services = $svcBackups
        Tasks = $taskBackups
        Autologgers = $etwBackups
    }
    $backup | ConvertTo-Json -Depth 6 | Set-Content -Path $script:BackupPath -Encoding UTF8
    return $true
}

function Invoke-FullOptimization {
    Write-Head '1. ПОЛНАЯ ОПТИМИЗАЦИЯ WINDOWS 11'
    $build = [Environment]::OSVersion.Version.Build
    if ($build -lt 22000) {
        Write-Warn "Обнаружен билд $build (ниже Windows 11 22000). Часть твиков адаптирована."
    } else {
        Write-Ok "Windows 11 подтверждена (Build $build)."
    }

    $mouseBefore = Save-MouseGuardIfMissing
    $isNewBackup = Sync-BackupState
    if ($isNewBackup) {
        Write-Ok "Снимок исходного состояния сохранён в $script:BackupPath"
    } else {
        Write-Info "Используется исходный бэкап (синхронизирован): $script:BackupPath"
    }

    $isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
    if ($isAdmin) {
        Write-Info 'Создание системной точки восстановления Windows...'
        $rp = New-WinRestorePoint
        if ($rp.Ok) {
            Write-Ok "Точка восстановления Windows создана: $($rp.Description)"
        } else {
            Write-Warn "Не удалось создать системную точку восстановления ($($rp.Error)). Продолжение по JSON-бэкапу."
        }
        $pwr = Set-OptimalPowerSchemeIfDefault
        if ($pwr -and $pwr.Changed) {
            Write-Ok "Схема питания переключена на высокую производительность ($($pwr.New))."
        } elseif ($pwr) {
            Write-Info "Текущая схема питания сохранена ($($pwr.Active))."
        }
    } else {
        Write-Warn 'Запущено без прав администратора: точка восстановления, HKLM-антифриз, службы и SysMain требуют запуска через UAC.'
    }

    Write-Info 'Применение параметров отклика UI, отключения анимаций, анти-фриза и глушения телеметрии...'
    $regApplied = 0
    $regSkipped = 0
    foreach ($spec in (Get-RegistrySpecs)) {
        if (-not $isAdmin -and ($spec.Path -like 'HKLM:*' -or $spec.Path -like 'HKCU:\Software\Policies*')) {
            $regSkipped++
            continue
        }
        try {
            if (-not (Test-Path $spec.Path)) {
                New-Item -Path $spec.Path -Force -ErrorAction Stop | Out-Null
            }
            if ($spec.Type -eq 'Binary') {
                Set-ItemProperty -Path $spec.Path -Name $spec.Name -Value $spec.Value -Type Binary -Force -ErrorAction Stop
            } elseif ($spec.Type -eq 'DWord') {
                Set-ItemProperty -Path $spec.Path -Name $spec.Name -Value ([int]$spec.Value) -Type DWord -Force -ErrorAction Stop
            } else {
                Set-ItemProperty -Path $spec.Path -Name $spec.Name -Value ([string]$spec.Value) -Type String -Force -ErrorAction Stop
            }
            $regApplied++
        } catch {
            $regSkipped++
        }
    }
    [Win11Native]::SetAnimationsEnabled($false)
    Write-Ok "Анимации полностью отключены мгновенно (реестр: $regApplied применено, $regSkipped пропущено + Win32 SPI)."

    $ramBytes = (Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory
    $ramGB = [math]::Round($ramBytes / 1GB, 1)
    if ($isAdmin) {
        $memKey = 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Memory Management'
        if ($ramGB -ge 32) {
            Set-ItemProperty -Path $memKey -Name 'DisablePagingExecutive' -Value 1 -Type DWord -Force
        } else {
            Set-ItemProperty -Path $memKey -Name 'DisablePagingExecutive' -Value 0 -Type DWord -Force
        }
        Enable-MMAgent -MemoryCompression *> $null
        Write-Ok "Диспетчер памяти настроен под $ramGB ГБ ОЗУ (MemoryCompression=ON, Pagefile сохранён)."

        $svcStopped = 0
        foreach ($sn in (Get-TelemetryServicesList)) {
            $s = Get-Service -Name $sn -ErrorAction SilentlyContinue
            if ($s) {
                if ($s.Status -eq 'Running') { Stop-Service -Name $sn -Force -ErrorAction SilentlyContinue }
                & sc.exe config $sn start= disabled *> $null
                if ($LASTEXITCODE -eq 0) { $svcStopped++ }
            }
        }

        $isHdd = Test-SystemDiskIsHDD
        if (-not $isHdd) {
            $sysMain = Get-Service -Name 'SysMain' -ErrorAction SilentlyContinue
            if ($sysMain) {
                if ($sysMain.Status -eq 'Running') { Stop-Service -Name 'SysMain' -Force -ErrorAction SilentlyContinue }
                & sc.exe config SysMain start= disabled *> $null
            }
            & fsutil.exe behavior set disabledeletenotify 0 *> $null
            Write-Ok 'Обнаружен SSD/NVMe: SysMain отключён, TRIM включён.'
        } else {
            Write-Info 'Обнаружен HDD: SysMain сохранён для стабильности кэша.'
        }
        & fsutil.exe behavior set disable8dot3 1 *> $null
        Write-Ok "Службы телеметрии и фона отключены ($svcStopped служб)."

        $tasksDisabled = 0
        foreach ($tn in (Get-TelemetryTasksList)) {
            & schtasks.exe /Change /TN $tn /Disable *> $null
            if ($LASTEXITCODE -eq 0) { $tasksDisabled++ }
        }
        foreach ($en in (Get-AutologgerNames)) {
            $ep = "HKLM:\SYSTEM\CurrentControlSet\Control\WMI\Autologger\$en"
            if (Test-Path $ep) {
                Set-ItemProperty -Path $ep -Name 'Start' -Value 0 -Type DWord -Force
            }
            & logman.exe stop $en -ets *> $null
        }
        Write-Ok "Задачи планировщика ($tasksDisabled) и ETW-сборщики телеметрии остановлены."
    } else {
        Write-Warn "Настройки HKLM-памяти ($ramGB ГБ), SysMain, служб телеметрии и задач планировщика пропущены без прав Admin."
    }

    $protected = @(
        'omni-harness','v2raytun','xray','xraycore','winws','sing-box','goodbyedpi','tun2socks',
        'explorer','dwm','ayugram','telegram','librewolf','firefox','chrome','javaw','java',
        'capcut','obs64','antigravity','code','zcode','powershell','pwsh','cmd','windowsterminal','conhost'
    )
    $bloatTargets = @(
        'Widgets','WidgetService','PhoneExperienceHost','YourPhone','CompatTelRunner',
        'DeviceCensus','GameBar','GameBarFTServer','GameBarPresenceWriter','bcastdvr',
        'MicrosoftEdgeUpdate','Cortana','SkypeBackgroundHost','SkypeApp','CrossDeviceResume'
    )
    $killedList = @()
    foreach ($proc in (Get-Process -ErrorAction SilentlyContinue)) {
        $pn = $proc.ProcessName
        if (($bloatTargets -contains $pn) -and ($protected -notcontains $pn.ToLowerInvariant())) {
            try {
                Stop-Process -Id $proc.Id -Force -ErrorAction Stop
                $killedList += $pn
            } catch {}
        }
    }
    if ($killedList.Count -gt 0) {
        Write-Ok ("Остановлены фоновые процессы-пожиратели ОЗУ: " + (($killedList | Select-Object -Unique) -join ', '))
    } else {
        Write-Ok 'Фоновые процессы-пожиратели ОЗУ не запущены.'
    }

    $cleanedBytes = [long]0
    $tempRoots = @($env:TEMP, (Join-Path $env:SystemRoot 'Temp'))
    foreach ($tr in $tempRoots) {
        if (Test-Path $tr) {
            Get-ChildItem -Path $tr -Force -ErrorAction SilentlyContinue | ForEach-Object {
                if ($_.FullName -notlike '*Win11Optimizer*') {
                    try {
                        $sz = if ($_.PSIsContainer) { 0 } else { $_.Length }
                        Remove-Item -Path $_.FullName -Recurse -Force -ErrorAction Stop
                        $cleanedBytes += $sz
                    } catch {}
                }
            }
        }
    }
    $cleanedMB = [math]::Round($cleanedBytes / 1MB, 1)
    $purged = [Win11Native]::PurgeStandbyList()
    Write-Ok "Очистка мусора Temp: $cleanedMB МБ; сброс Standby-листа RAM: $purged."

    $mouseAfter = Get-MouseTouchpadSnapshot
    if ($mouseBefore.Hash -eq $mouseAfter.Hash) {
        Write-Ok "Защита мыши и тачпада: параметры 100% не тронуты (Hash $($mouseAfter.Hash.Substring(0,12)))."
    } else {
        Write-Fail 'Обнаружено расхождение параметров мыши/тачпада!'
    }
}

function Invoke-Benchmarks {
    Write-Head '2. БЕНЧМАРКИ И ПАРАМЕТРЫ ПК'
    $os = Get-CimInstance Win32_OperatingSystem
    $cpu = Get-CimInstance Win32_Processor | Select-Object -First 1
    $gpus = @(Get-CimInstance Win32_VideoController | Select-Object -ExpandProperty Name)
    $disks = @(Get-PhysicalDisk | Select-Object FriendlyName, MediaType, BusType, @{N='GB';E={[math]::Round($_.Size/1GB,0)}})
    $pf = @(Get-CimInstance Win32_PageFileUsage)
    $perf = [Win11Native]::GetPerfMetrics()
    $uptime = (Get-Date) - $os.LastBootUpTime

    Write-Host ("  ОС:          {0} (Build {1})" -f $os.Caption, $os.BuildNumber) -ForegroundColor White
    Write-Host ("  Аптайм:      {0} дн. {1} ч. {2} мин." -f $uptime.Days, $uptime.Hours, $uptime.Minutes) -ForegroundColor White
    Write-Host ("  CPU:         {0} ({1}C/{2}T, {3} MHz)" -f $cpu.Name.Trim(), $cpu.NumberOfCores, $cpu.NumberOfLogicalProcessors, $cpu.MaxClockSpeed) -ForegroundColor White
    Write-Host ("  GPU:         {0}" -f ($gpus -join ' + ')) -ForegroundColor White
    Write-Host ("  ОЗУ:         Всего {0:N0} МБ | Доступно {1:N0} МБ | Commit {2:N0}/{3:N0} МБ" -f $perf[0], $perf[1], $perf[2], $perf[3]) -ForegroundColor White
    Write-Host ("  Ядро/Фон:    NonPagedPool {0:N1} МБ | Handles {1:N0} | Процессов {2:N0}" -f $perf[4], $perf[5], $perf[6]) -ForegroundColor White
    if ($pf.Count -gt 0) {
        $pfStr = ($pf | ForEach-Object { "$($_.Name) ($($_.AllocatedBaseSize) MB, used $($_.CurrentUsage) MB)" }) -join '; '
        Write-Host ("  Pagefile:    $pfStr") -ForegroundColor White
    } else {
        Write-Host '  Pagefile:    Отключён' -ForegroundColor Yellow
    }
    foreach ($d in $disks) {
        Write-Host ("  Диск:        {0} [{1}/{2}, {3} ГБ]" -f $d.FriendlyName, $d.MediaType, $d.BusType, $d.GB) -ForegroundColor White
    }

    Write-Host ''
    Write-Info 'Запуск нативных тестов производительности (CPU / RAM / Disk)...'
    $cpuSingle = [Win11Native]::BenchCpuSingle(25000000)
    $cpuMulti = [Win11Native]::BenchCpuMulti(25000000)
    $ramMBs = [Win11Native]::BenchRamThroughputMBs()
    $testFile = Join-Path $script:StateDir 'disk_bench.tmp'
    $diskRes = [Win11Native]::BenchDisk($testFile)
    $diskWrite = $diskRes[0]
    $diskRead = $diskRes[1]
    $availRamMB = [math]::Round($perf[1], 0)
    $procCount = [int]$perf[6]
    $telRunning = @(Get-Service -Name (Get-TelemetryServicesList) -ErrorAction SilentlyContinue | Where-Object { $_.Status -eq 'Running' }).Count

    $current = [ordered]@{
        Timestamp = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss')
        CpuSingle = $cpuSingle
        CpuMulti = $cpuMulti
        RamMBs = $ramMBs
        DiskWriteMBs = $diskWrite
        DiskReadMBs = $diskRead
        AvailRamMB = $availRamMB
        ProcessCount = $procCount
        TelemetryServicesRunning = $telRunning
    }

    $hist = @{ Baseline = $null; Last = $null }
    if (Test-Path $script:BenchHistoryPath) {
        try {
            $loaded = Get-Content -Path $script:BenchHistoryPath -Raw -Encoding UTF8 | ConvertFrom-Json
            if ($loaded.Baseline) { $hist.Baseline = $loaded.Baseline }
            if ($loaded.Last) { $hist.Last = $loaded.Last }
        } catch {}
    }

    $ref = if ($hist.Baseline) { $hist.Baseline } else { $null }
    Write-Host ''
    Write-Host ('  {0,-28} {1,14} {2,14} {3,14}' -f 'Метрика', 'Базовый', 'Текущий', 'Дельта') -ForegroundColor Cyan
    Write-Host ('  ' + ('-' * 72)) -ForegroundColor DarkGray

    $rows = @(
        @{ Label='CPU Single-Core (score)'; Val=$cpuSingle; Base=if($ref){$ref.CpuSingle}else{$null}; Unit='' },
        @{ Label='CPU Multi-Core (score)'; Val=$cpuMulti; Base=if($ref){$ref.CpuMulti}else{$null}; Unit='' },
        @{ Label='RAM Copy (MB/s)'; Val=$ramMBs; Base=if($ref){$ref.RamMBs}else{$null}; Unit='' },
        @{ Label='Disk C: Seq Write (MB/s)'; Val=$diskWrite; Base=if($ref){$ref.DiskWriteMBs}else{$null}; Unit='' },
        @{ Label='Disk C: Seq Read (MB/s)'; Val=$diskRead; Base=if($ref){$ref.DiskReadMBs}else{$null}; Unit='' },
        @{ Label='Доступно ОЗУ (MB)'; Val=$availRamMB; Base=if($ref){$ref.AvailRamMB}else{$null}; Unit='' },
        @{ Label='Всего процессов'; Val=$procCount; Base=if($ref){$ref.ProcessCount}else{$null}; Unit='' },
        @{ Label='Служб телеметрии (Run)'; Val=$telRunning; Base=if($ref){$ref.TelemetryServicesRunning}else{$null}; Unit='' }
    )
    foreach ($r in $rows) {
        $bStr = if ($null -ne $r.Base) { [string]$r.Base } else { '-' }
        $dStr = '-'
        if ($null -ne $r.Base) {
            $diff = [math]::Round(([double]$r.Val - [double]$r.Base), 1)
            $dStr = if ($diff -gt 0) { "+$diff" } else { "$diff" }
        }
        Write-Host ('  {0,-28} {1,14} {2,14} {3,14}' -f $r.Label, $bStr, $r.Val, $dStr) -ForegroundColor White
    }

    if (-not $hist.Baseline) { $hist.Baseline = $current }
    $hist.Last = $current
    $hist | ConvertTo-Json -Depth 4 | Set-Content -Path $script:BenchHistoryPath -Encoding UTF8
    Write-Host ''
    Write-Ok "Результаты сохранены в $script:BenchHistoryPath"
}

function Invoke-Diagnostics {
    Write-Head '3. ДИАГНОСТИКА И ПРОВЕРКА СТАБИЛЬНОСТИ (WIN 11)'
    $pass = 0
    $warn = 0
    $fail = 0

    $build = [Environment]::OSVersion.Version.Build
    if ($build -ge 22000) {
        Write-Ok "Совместимость с Windows 11: Build $build"
        $pass++
    } else {
        Write-Warn "Версия Windows ниже 11 (Build $build)"
        $warn++
    }

    $mouseNow = Get-MouseTouchpadSnapshot
    if (Test-Path $script:MouseGuardPath) {
        $guard = Get-Content -Path $script:MouseGuardPath -Raw -Encoding UTF8 | ConvertFrom-Json
        if ($guard.Hash -eq $mouseNow.Hash) {
            Write-Ok "Мышь и тачпад: 100% не изменены (Speed=$($mouseNow.LiveSpeed), Accel=$($mouseNow.LiveAccel))"
            $pass++
        } else {
            Write-Fail "Мышь или тачпад изменились! Было=$($guard.Hash.Substring(0,8)) Стало=$($mouseNow.Hash.Substring(0,8))"
            $fail++
        }
    } else {
        Write-Info "Эталон мыши ещё не создан (будет зафиксирован при [1]); сейчас Speed=$($mouseNow.LiveSpeed), Accel=$($mouseNow.LiveAccel)"
    }

    $minAnim = (Get-ItemProperty 'HKCU:\Control Panel\Desktop\WindowMetrics' -Name 'MinAnimate').MinAnimate
    $menuDelay = (Get-ItemProperty 'HKCU:\Control Panel\Desktop' -Name 'MenuShowDelay').MenuShowDelay
    $tbAnim = (Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' -Name 'TaskbarAnimations').TaskbarAnimations
    $transp = (Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize' -Name 'EnableTransparency').EnableTransparency
    $prio = (Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\PriorityControl' -Name 'Win32PrioritySeparation').Win32PrioritySeparation
    $liveClientAnim = [Win11Native]::GetClientAreaAnimation()
    if ($minAnim -eq '0' -and $menuDelay -eq '0' -and $tbAnim -eq 0 -and $transp -eq 0 -and (-not $liveClientAnim) -and $prio -eq 38) {
        Write-Ok 'Анимации и отклик: все анимации отключены (включая живой SPI), Win32PrioritySeparation=38.'
        $pass++
    } else {
        Write-Warn "Анимации/отклик не полностью применены (MinAnimate=$minAnim, MenuDelay=$menuDelay, LiveAnim=$liveClientAnim, Transp=$transp, Prio=$prio)."
        $warn++
    }

    $mmResp = (Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile' -Name 'SystemResponsiveness').SystemResponsiveness
    $mmNet = (Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile' -Name 'NetworkThrottlingIndex').NetworkThrottlingIndex
    $timerRes = (Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\kernel' -Name 'GlobalTimerResolutionRequests').GlobalTimerResolutionRequests
    $pwrThrot = (Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\Power\PowerThrottling' -Name 'PowerThrottlingOff').PowerThrottlingOff
    $hags = (Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers' -Name 'HwSchMode').HwSchMode
    $mpoOff = (Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\Dwm' -Name 'OverlayTestMode').OverlayTestMode
    $gmOn = (Get-ItemProperty 'HKCU:\Software\Microsoft\GameBar' -Name 'AutoGameModeEnabled').AutoGameModeEnabled
    $gdvrOff = (Get-ItemProperty 'HKCU:\System\GameConfigStore' -Name 'GameDVR_Enabled').GameDVR_Enabled
    if ($mmResp -eq 0 -and $mmNet -eq -1 -and $timerRes -eq 1 -and $pwrThrot -eq 1 -and $hags -eq 2 -and $mpoOff -eq 5 -and $gmOn -eq 1 -and $gdvrOff -eq 0) {
        Write-Ok 'Анти-фриз и планировщик: MMCSS=0/-1, TimerRes=1, PowerThrotOff=1, HAGS=2, MPO=OFF(5), GameMode=ON, GameDVR=OFF.'
        $pass++
    } else {
        Write-Warn "Анти-фриз не полностью применён (MMCSS=$mmResp/$mmNet, Timer=$timerRes, PwrThrotOff=$pwrThrot, HAGS=$hags, MPO=$mpoOff, GM=$gmOn, DVR=$gdvrOff)."
        $warn++
    }

    $telSvcsRunning = @(Get-Service -Name (Get-TelemetryServicesList) -ErrorAction SilentlyContinue | Where-Object { $_.Status -eq 'Running' })
    $allowTel = (Get-ItemProperty 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection' -Name 'AllowTelemetry').AllowTelemetry
    $doMode = (Get-ItemProperty 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\DeliveryOptimization' -Name 'DODownloadMode').DODownloadMode
    $bingOff = (Get-ItemProperty 'HKCU:\Software\Policies\Microsoft\Windows\Explorer' -Name 'DisableSearchBoxSuggestions').DisableSearchBoxSuggestions
    $newsOff = (Get-ItemProperty 'HKLM:\SOFTWARE\Policies\Microsoft\Dsh' -Name 'AllowNewsAndInterests').AllowNewsAndInterests
    if ($telSvcsRunning.Count -eq 0 -and $allowTel -eq 0 -and $doMode -eq 0 -and $bingOff -eq 1 -and $newsOff -eq 0) {
        Write-Ok 'Телеметрия и трафик: службы остановлены, DataCollection/DeliveryOptimization/Bing/Widgets отключены.'
        $pass++
    } else {
        Write-Warn ("Телеметрия/трафик активны частично: RunSvcs=" + $telSvcsRunning.Count + ", AllowTel=$allowTel, DO=$doMode, Bing=$bingOff, News=$newsOff")
        $warn++
    }

    $bloatTargets = @('Widgets','WidgetService','PhoneExperienceHost','YourPhone','CompatTelRunner','DeviceCensus','GameBarPresenceWriter','bcastdvr')
    $bloatAlive = @(Get-Process -Name $bloatTargets -ErrorAction SilentlyContinue)
    if ($bloatAlive.Count -eq 0) {
        Write-Ok 'Фоновые пожиратели памяти: не активны.'
        $pass++
    } else {
        Write-Warn ('Активны фоновые процессы: ' + (($bloatAlive | Select-Object -ExpandProperty ProcessName -Unique) -join ', '))
        $warn++
    }

    $isHdd = Test-SystemDiskIsHDD
    $sysMain = Get-Service -Name 'SysMain' -ErrorAction SilentlyContinue
    if ((-not $isHdd -and $sysMain.StartType -eq 'Disabled') -or ($isHdd -and $sysMain.StartType -ne 'Disabled')) {
        Write-Ok "SysMain ($($sysMain.StartType)) согласован с типом диска (HDD=$isHdd)."
        $pass++
    } else {
        Write-Warn "SysMain ($($sysMain.StartType)) не оптимален для диска (HDD=$isHdd)."
        $warn++
    }

    $pf = @(Get-CimInstance Win32_PageFileUsage)
    $pfMB = if ($pf.Count -gt 0) { ($pf | Measure-Object -Property AllocatedBaseSize -Sum).Sum } else { 0 }
    if ($pfMB -ge 1024) {
        Write-Ok "Pagefile для долгого аптайма: активен ($pfMB МБ)."
        $pass++
    } else {
        Write-Fail "Pagefile отсутствует или слишком мал ($pfMB МБ) — риск сбоев при долгой работе без перезагрузки!"
        $fail++
    }

    $critSvcs = @('EventLog','Dnscache','Dhcp','NlaSvc','CryptSvc','Winmgmt','Schedule','StateRepository')
    $brokenCrit = @()
    foreach ($cs in $critSvcs) {
        $s = Get-Service -Name $cs -ErrorAction SilentlyContinue
        if (-not $s -or $s.Status -ne 'Running') { $brokenCrit += $cs }
    }
    $wu = Get-Service -Name 'wuauserv' -ErrorAction SilentlyContinue
    if ($brokenCrit.Count -eq 0 -and $wu -and $wu.StartType -ne 'Disabled') {
        Write-Ok 'Критические службы Windows 11 (вкл. EventLog/DNS/StateRepository/wuauserv): в норме.'
        $pass++
    } else {
        Write-Fail ("Проблема с критическими службами: не запущены=[$($brokenCrit -join ',')] wuauserv=$($wu.StartType)")
        $fail++
    }

    $perf = [Win11Native]::GetPerfMetrics()
    $commitPct = if ($perf[3] -gt 0) { [math]::Round(($perf[2] / $perf[3]) * 100.0, 1) } else { 0 }
    $nonPagedMB = [math]::Round($perf[4], 1)
    if ($commitPct -lt 85 -and $nonPagedMB -lt 1536) {
        Write-Ok "Память и пул ядра (анти-утечки): Commit=$commitPct%, NonPagedPool=$nonPagedMB МБ, Handles=$([int]$perf[5])."
        $pass++
    } else {
        Write-Warn "Повышенное потребление памяти ядра/commit: Commit=$commitPct%, NonPagedPool=$nonPagedMB МБ."
        $warn++
    }

    $isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
    if ($isAdmin) {
        $dismOut = & dism.exe /Online /Cleanup-Image /CheckHealth 2>&1 | Out-String
        if ($LASTEXITCODE -eq 0) {
            Write-Ok 'Целостность хранилища компонентов Windows (DISM CheckHealth): без повреждений.'
            $pass++
        } else {
            Write-Warn 'DISM CheckHealth выявил предупреждение или требует /ScanHealth.'
            $warn++
        }
    } else {
        Write-Info 'DISM CheckHealth пропущен (требуются права администратора).'
    }

    $pendingReboot = (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending') -or
                     (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Windows Update\Auto Update\RebootRequired')
    if (-not $pendingReboot) {
        Write-Ok 'Флаг PendingReboot: не выставлен (перезагрузка не требуется).'
        $pass++
    } else {
        Write-Info 'Флаг PendingReboot выставлен системой (ожидается плановая перезагрузка Windows).'
    }

    $since = (Get-Date).AddHours(-24)
    $sysErrs = @(Get-WinEvent -FilterHashtable @{LogName='System'; Level=1,2; StartTime=$since} -MaxEvents 50 -ErrorAction SilentlyContinue)
    $appErrs = @(Get-WinEvent -FilterHashtable @{LogName='Application'; Level=1,2; StartTime=$since} -MaxEvents 50 -ErrorAction SilentlyContinue)
    Write-Info ("Журнал ошибок за 24ч: System=$($sysErrs.Count), Application=$($appErrs.Count)")
    if ($sysErrs.Count -gt 0) {
        $grp = $sysErrs | Group-Object ProviderName | Sort-Object Count -Descending | Select-Object -First 4
        foreach ($g in $grp) {
            Write-Host ("    - System/{0}: {1} шт." -f $g.Name, $g.Count) -ForegroundColor DarkYellow
        }
    }

    $nvErrs = @(Get-WinEvent -FilterHashtable @{LogName='System'; ProviderName='nvlddmkm'; StartTime=(Get-Date).AddDays(-7)} -MaxEvents 30 -ErrorAction SilentlyContinue | Where-Object { $_.Id -in @(14, 153) })
    if ($nvErrs.Count -eq 0) {
        Write-Ok 'Видеодрайвер NVIDIA (nvlddmkm 14/153 за 7 дн.): критических сбросов не обнаружено.'
        $pass++
    } else {
        $lastNv = $nvErrs[0].TimeCreated.ToString('dd.MM HH:mm:ss')
        Write-Warn "Видеодрайвер NVIDIA (nvlddmkm 14/153 за 7 дн.): $($nvErrs.Count) шт. (последний $lastNv) — проверьте перегрев/Overlay/MPO."
        $warn++
    }

    if ($isAdmin) {
        $rps = @(Get-CimInstance -Namespace 'root/default' -ClassName 'SystemRestore' -ErrorAction SilentlyContinue | Sort-Object SequenceNumber -Descending)
        if ($rps.Count -gt 0) {
            $lastRp = $rps[0]
            Write-Ok ("Системная точка восстановления: #$($lastRp.SequenceNumber) $($lastRp.Description) (всего $($rps.Count)).")
        } else {
            Write-Info 'Системные точки восстановления: не найдены (будет создана при [1]).'
        }
    } else {
        $hasBk = Test-Path $script:BackupPath
        Write-Info "JSON-бэкап: $hasBk (проверка VSS-точек восстановления требует прав администратора)."
    }

    $topMem = @(Get-Process -ErrorAction SilentlyContinue | Group-Object ProcessName | ForEach-Object {
        $ws = [math]::Round((($_.Group | Measure-Object WorkingSet64 -Sum).Sum / 1MB), 1)
        $cpuS = [math]::Round((($_.Group | Measure-Object CPU -Sum).Sum), 1)
        [PSCustomObject]@{ Name = $_.Name; Count = $_.Count; RamMB = $ws; CpuSec = $cpuS }
    } | Sort-Object RamMB -Descending | Select-Object -First 5)
    Write-Info 'Топ-5 процессов по ОЗУ прямо сейчас (главные потребители ресурсов):'
    foreach ($tp in $topMem) {
        Write-Host ("    - {0,-22} {1,7:N1} МБ | CPU {2,7:N1}s | x{3}" -f $tp.Name, $tp.RamMB, $tp.CpuSec, $tp.Count) -ForegroundColor Gray
    }

    Write-Host ''
    Write-Host ("  ИТОГ ДИАГНОСТИКИ: PASS=$pass | WARN=$warn | FAIL=$fail") -ForegroundColor $(if ($fail -gt 0) { 'Red' } elseif ($warn -gt 0) { 'Yellow' } else { 'Green' })
    return $(if ($fail -gt 0) { 1 } else { 0 })
}

function Invoke-Rollback {
    Write-Head '4. ОТКАТ ИЗМЕНЕНИЙ ИЗ БЭКАПА'
    if (-not (Test-Path $script:BackupPath)) {
        Write-Warn "Файл бэкапа не найден: $script:BackupPath"
        return 1
    }

    $mouseBefore = Get-MouseTouchpadSnapshot
    $data = Get-Content -Path $script:BackupPath -Raw -Encoding UTF8 | ConvertFrom-Json

    $restoredReg = 0
    foreach ($item in $data.Registry) {
        if ($item.Path -like '*Control Panel\Mouse*' -or $item.Path -like '*PrecisionTouchPad*') {
            continue
        }
        if ($item.Existed) {
            if (-not (Test-Path $item.Path)) { New-Item -Path $item.Path -Force | Out-Null }
            if ($item.Kind -eq 'Binary') {
                $bytes = [Convert]::FromBase64String([string]$item.Value)
                Set-ItemProperty -Path $item.Path -Name $item.Name -Value $bytes -Type Binary -Force
            } elseif ($item.Kind -eq 'DWord') {
                Set-ItemProperty -Path $item.Path -Name $item.Name -Value ([int]$item.Value) -Type DWord -Force
            } else {
                Set-ItemProperty -Path $item.Path -Name $item.Name -Value ([string]$item.Value) -Type String -Force
            }
        } else {
            if (Test-Path $item.Path) {
                Remove-ItemProperty -Path $item.Path -Name $item.Name -ErrorAction SilentlyContinue
            }
        }
        $restoredReg++
    }

    foreach ($svc in $data.Services) {
        $startStr = switch ($svc.StartType) {
            'Automatic' { 'auto' }
            'Manual'    { 'demand' }
            'Disabled'  { 'disabled' }
            default     { 'demand' }
        }
        & sc.exe config $svc.Name start= $startStr *> $null
        if ($svc.Status -eq 'Running') {
            Start-Service -Name $svc.Name -ErrorAction SilentlyContinue
        }
    }

    foreach ($tk in $data.Tasks) {
        if ($tk.State -ne 'Disabled') {
            & schtasks.exe /Change /TN $tk.FullPath /Enable *> $null
        }
    }

    foreach ($etw in $data.Autologgers) {
        $ep = "HKLM:\SYSTEM\CurrentControlSet\Control\WMI\Autologger\$($etw.Name)"
        if ((Test-Path $ep) -and ($null -ne $etw.Start)) {
            Set-ItemProperty -Path $ep -Name 'Start' -Value ([int]$etw.Start) -Type DWord -Force
        }
    }

    if ($data.PSObject.Properties['PowerScheme'] -and $data.PowerScheme) {
        & powercfg.exe /setactive ([string]$data.PowerScheme) *> $null
    }

    $minAnimNow = (Get-ItemProperty 'HKCU:\Control Panel\Desktop\WindowMetrics' -Name 'MinAnimate' -ErrorAction SilentlyContinue).MinAnimate
    [Win11Native]::SetAnimationsEnabled($minAnimNow -ne '0')

    $mouseAfter = Get-MouseTouchpadSnapshot
    Write-Ok "Восстановлено $restoredReg параметров реестра, службы и задачи планировщика."
    if ($mouseBefore.Hash -eq $mouseAfter.Hash) {
        Write-Ok 'Мышь и тачпад при откате не затронуты.'
    } else {
        Write-Fail 'Обнаружено изменение мыши при откате!'
    }
    return 0
}

function Show-Menu {
    while ($true) {
        Clear-Host
        $os = Get-CimInstance Win32_OperatingSystem
        $up = (Get-Date) - $os.LastBootUpTime
        Write-Host ''
        Write-Host '======================================================================' -ForegroundColor Cyan
        Write-Host '  WINDOWS 11 OPTIMIZER  |  Чистая оптимизация, бенчмарк, диагностика' -ForegroundColor White
        Write-Host ("  Win11 Build {0}  |  Аптайм: {1}д {2}ч {3}м  |  Мышь: ЗАЩИЩЕНА" -f $os.BuildNumber, $up.Days, $up.Hours, $up.Minutes) -ForegroundColor DarkCyan
        Write-Host '======================================================================' -ForegroundColor Cyan
        Write-Host ''
        Write-Host '  [1] Полная оптимизация (Точка восстановления, Анимации=OFF, Анти-фриз, Память, Телеметрия)' -ForegroundColor Green
        Write-Host '  [2] Бенчмарки и определение параметров ПК (До / После)' -ForegroundColor Yellow
        Write-Host '  [3] Диагностика и проверка стабильности (Windows 11 + ошибки)' -ForegroundColor Cyan
        Write-Host '  [4] Откат изменений (Восстановление из бэкапа)' -ForegroundColor Magenta
        Write-Host '  [0] Выход' -ForegroundColor Gray
        Write-Host ''
        $choice = Read-Host '  Выберите пункт [0-4]'
        switch ($choice.Trim()) {
            '1' { Invoke-FullOptimization; Write-Host ''; Read-Host '  Нажмите Enter для возврата в меню' | Out-Null }
            '2' { Invoke-Benchmarks; Write-Host ''; Read-Host '  Нажмите Enter для возврата в меню' | Out-Null }
            '3' { Invoke-Diagnostics | Out-Null; Write-Host ''; Read-Host '  Нажмите Enter для возврата в меню' | Out-Null }
            '4' { Invoke-Rollback | Out-Null; Write-Host ''; Read-Host '  Нажмите Enter для возврата в меню' | Out-Null }
            '0' { return 0 }
            default { Write-Warn 'Неверный выбор.'; Start-Sleep -Milliseconds 700 }
        }
    }
}

$m = $Mode.Trim().ToLowerInvariant()
if ($m -eq '') {
    exit (Show-Menu)
}
$logPath = Join-Path $script:StateDir 'last_run.log'
Start-Transcript -Path $logPath -Force *> $null
$rc = 0
try {
    switch ($m) {
        '1'       { Invoke-FullOptimization; $rc = 0 }
        'opt'     { Invoke-FullOptimization; $rc = 0 }
        '2'       { Invoke-Benchmarks; $rc = 0 }
        'bench'   { Invoke-Benchmarks; $rc = 0 }
        '3'       { $rc = Invoke-Diagnostics }
        'diag'    { $rc = Invoke-Diagnostics }
        '4'       { $rc = Invoke-Rollback }
        'restore' { $rc = Invoke-Rollback }
        default   { Write-Fail "Неизвестный режим: $Mode"; $rc = 2 }
    }
} finally {
    Stop-Transcript *> $null
}
exit $rc
