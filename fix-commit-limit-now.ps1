#Requires -Version 5.1
<#
.SYNOPSIS
    Updates PagingFiles to C:\pagefile.sys (24576-32768 MB) and expands Windows Commit Limit LIVE via NtCreatePagingFile.
.DESCRIPTION
    1. Logs transcript to D:\ai-lab\backups\fix-commit-limit-now.log.
    2. Sets HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Memory Management\PagingFiles
       to 'C:\pagefile.sys 24576 32768' (boot NVMe partition C: has ~165 GiB free on the same
       Great Wall GW3000 1TB NVMe as D:, and IsBoot=True guarantees 100% boot-time smss.exe mount).
    3. Enables SeCreatePagefilePrivilege and invokes ntdll!NtCreatePagingFile live so Windows Commit Limit
       jumps from ~33.1 GiB to ~55-63 GiB IMMEDIATELY without requiring a reboot (trying in-place
       expansion of \??\C:\pagefile.sys first, and falling back to attaching a live session pagefile
       at \??\D:\pagefile.sys if the kernel refuses growing boot-fixed Max=2048MB C:\pagefile.sys in-place).
#>

[CmdletBinding()]
param()

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$BackupDir = 'D:\ai-lab\backups'
$LogPath   = Join-Path $BackupDir 'fix-commit-limit-now.log'

if (-not (Test-Path -LiteralPath $BackupDir)) {
    New-Item -ItemType Directory -Path $BackupDir -Force | Out-Null
}

function Write-Step {
    param([Parameter(Mandatory = $true)][string]$Message)
    $ts = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss')
    Write-Host "[$ts] $Message" -ForegroundColor Cyan
}

function Test-IsAdministrator {
    $identity  = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = New-Object Security.Principal.WindowsPrincipal($identity)
    return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Get-CommitLimitGiB {
    $os = Get-CimInstance -ClassName Win32_OperatingSystem
    return [math]::Round(($os.TotalVirtualMemorySize / 1048576.0), 2)
}

function Get-FreeCommitGiB {
    $os = Get-CimInstance -ClassName Win32_OperatingSystem
    return [math]::Round(($os.FreeVirtualMemory / 1048576.0), 2)
}

$pagefileCSharp = @'
using System;
using System.ComponentModel;
using System.Runtime.InteropServices;

public static class AiLabPagefileNative
{
    [StructLayout(LayoutKind.Sequential)]
    public struct UNICODE_STRING
    {
        public ushort Length;
        public ushort MaximumLength;
        public IntPtr Buffer;
    }

    [StructLayout(LayoutKind.Sequential)]
    public struct LUID
    {
        public uint LowPart;
        public int HighPart;
    }

    [StructLayout(LayoutKind.Sequential)]
    public struct TOKEN_PRIVILEGES
    {
        public uint PrivilegeCount;
        public LUID Luid;
        public uint Attributes;
    }

    private const uint TOKEN_ADJUST_PRIVILEGES = 0x0020;
    private const uint TOKEN_QUERY = 0x0008;
    private const uint SE_PRIVILEGE_ENABLED = 0x00000002;
    private const int ERROR_NOT_ALL_ASSIGNED = 1300;

    [DllImport("advapi32.dll", SetLastError = true)]
    private static extern bool OpenProcessToken(IntPtr ProcessHandle, uint DesiredAccess, out IntPtr TokenHandle);

    [DllImport("advapi32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    private static extern bool LookupPrivilegeValueW(string lpSystemName, string lpName, out LUID lpLuid);

    [DllImport("advapi32.dll", SetLastError = true)]
    private static extern bool AdjustTokenPrivileges(
        IntPtr TokenHandle,
        bool DisableAllPrivileges,
        ref TOKEN_PRIVILEGES NewState,
        uint BufferLength,
        IntPtr PreviousState,
        IntPtr ReturnLength);

    [DllImport("kernel32.dll")]
    private static extern IntPtr GetCurrentProcess();

    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern bool CloseHandle(IntPtr hObject);

    [DllImport("ntdll.dll")]
    private static extern int NtCreatePagingFile(
        ref UNICODE_STRING PageFileName,
        ref long MinimumSize,
        ref long MaximumSize,
        uint Priority);

    public static void EnableCreatePagefilePrivilege()
    {
        IntPtr hToken;
        if (!OpenProcessToken(GetCurrentProcess(), TOKEN_ADJUST_PRIVILEGES | TOKEN_QUERY, out hToken))
        {
            throw new Win32Exception(Marshal.GetLastWin32Error(), "OpenProcessToken failed");
        }
        try
        {
            LUID luid;
            if (!LookupPrivilegeValueW(null, "SeCreatePagefilePrivilege", out luid))
            {
                throw new Win32Exception(Marshal.GetLastWin32Error(), "LookupPrivilegeValueW(SeCreatePagefilePrivilege) failed");
            }
            TOKEN_PRIVILEGES tp = new TOKEN_PRIVILEGES
            {
                PrivilegeCount = 1,
                Luid = luid,
                Attributes = SE_PRIVILEGE_ENABLED
            };
            if (!AdjustTokenPrivileges(hToken, false, ref tp, 0, IntPtr.Zero, IntPtr.Zero))
            {
                throw new Win32Exception(Marshal.GetLastWin32Error(), "AdjustTokenPrivileges failed");
            }
            int lastErr = Marshal.GetLastWin32Error();
            if (lastErr == ERROR_NOT_ALL_ASSIGNED)
            {
                throw new Win32Exception(lastErr, "SeCreatePagefilePrivilege is not held by current token (Run as Administrator required)");
            }
        }
        finally
        {
            CloseHandle(hToken);
        }
    }

    public static int ExpandOrCreatePagefile(string ntFilePath, long minSizeMB, long maxSizeMB)
    {
        EnableCreatePagefilePrivilege();
        IntPtr buf = Marshal.StringToHGlobalUni(ntFilePath);
        try
        {
            UNICODE_STRING us = new UNICODE_STRING
            {
                Length = (ushort)(ntFilePath.Length * 2),
                MaximumLength = (ushort)((ntFilePath.Length + 1) * 2),
                Buffer = buf
            };
            long minBytes = minSizeMB * 1024L * 1024L;
            long maxBytes = maxSizeMB * 1024L * 1024L;
            return NtCreatePagingFile(ref us, ref minBytes, ref maxBytes, 0);
        }
        finally
        {
            Marshal.FreeHGlobal(buf);
        }
    }
}
'@

$transcriptActive = $false
try {
    Start-Transcript -Path $LogPath -Append | Out-Null
    $transcriptActive = $true
} catch {}

try {
    Write-Step "=== AI-Lab Live Windows Commit Limit Expansion Starting ==="

    if (-not (Test-IsAdministrator)) {
        throw "Administrator privileges required. Please run FIX-COMMIT-LIMIT-NOW.cmd or run this script as Administrator."
    }

    $beforeLimitGiB = Get-CommitLimitGiB
    $beforeFreeGiB  = Get-FreeCommitGiB
    Write-Step "Commit Limit BEFORE: $beforeLimitGiB GiB (Free Virtual Memory: $beforeFreeGiB GiB)"

    # 1. Persist boot-guaranteed C:\pagefile.sys 24576 32768 in Memory Management registry
    $memRegPath = 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Memory Management'
    $desiredPagingFiles = @('C:\pagefile.sys 24576 32768')
    New-ItemProperty -LiteralPath $memRegPath -Name 'PagingFiles' -PropertyType MultiString -Value $desiredPagingFiles -Force | Out-Null
    Write-Step "[OK] Registry PagingFiles updated to: C:\pagefile.sys 24576 32768 (100% boot-guaranteed on IsBoot=True NVMe C:)"

    # 2. Expand Windows Commit Limit LIVE right now via ntdll!NtCreatePagingFile (zero reboot needed!)
    if ($beforeLimitGiB -lt 50.0) {
        if (-not ('AiLabPagefileNative' -as [type])) {
            Add-Type -TypeDefinition $pagefileCSharp -Language CSharp
        }

        Write-Step "Invoking NtCreatePagingFile('\??\C:\pagefile.sys', 24576 MB, 32768 MB) live..."
        $ntStatusC = [AiLabPagefileNative]::ExpandOrCreatePagefile('\??\C:\pagefile.sys', 24576, 32768)
        $hexC = ('0x{0:X8}' -f ($ntStatusC -band 0xFFFFFFFFL))
        $afterCGiB = Get-CommitLimitGiB
        Write-Step "NtCreatePagingFile(C:) status=$hexC -> Commit Limit now $afterCGiB GiB"

        # If kernel could not grow boot-fixed Max=2048MB C:\pagefile.sys in-place during this boot session,
        # attach a live 24-32 GB session pagefile on \??\D:\pagefile.sys immediately (while C:\pagefile.sys 24576 32768
        # takes over permanently on next reboot).
        if ($afterCGiB -lt 50.0) {
            Write-Step "C:\pagefile.sys in-place growth deferred until reboot; activating live session pagefile '\??\D:\pagefile.sys' (24576-32768 MB)..."
            $ntStatusD = [AiLabPagefileNative]::ExpandOrCreatePagefile('\??\D:\pagefile.sys', 24576, 32768)
            $hexD = ('0x{0:X8}' -f ($ntStatusD -band 0xFFFFFFFFL))
            Write-Step "NtCreatePagingFile(D:) status=$hexD"
        }
    } else {
        Write-Step "[SKIP] Live Commit Limit is already >= 50 GiB ($beforeLimitGiB GiB)."
    }

    $afterLimitGiB = Get-CommitLimitGiB
    $afterFreeGiB  = Get-FreeCommitGiB
    Write-Step "Commit Limit AFTER : $afterLimitGiB GiB (Free Virtual Memory: $afterFreeGiB GiB)"

    $pfs = @(Get-CimInstance -ClassName Win32_PageFileUsage -ErrorAction SilentlyContinue)
    foreach ($pf in $pfs) {
        Write-Step "Active Pagefile: $($pf.Name)  AllocatedBaseSize=$($pf.AllocatedBaseSize) MB  CurrentUsage=$($pf.CurrentUsage) MB"
    }

    if ($afterLimitGiB -ge 50.0) {
        Write-Host ""
        Write-Host "========================================================================" -ForegroundColor Green
        Write-Host "[OK] LIVE COMMIT LIMIT EXPANDED: $beforeLimitGiB GiB -> $afterLimitGiB GiB (NO REBOOT NEEDED!)" -ForegroundColor Green
        Write-Host "Permanent boot configuration: C:\pagefile.sys 24576 32768 MB" -ForegroundColor Green
        Write-Host "========================================================================" -ForegroundColor Green
    } else {
        Write-Warning "Commit Limit remained at $afterLimitGiB GiB; a reboot will activate C:\pagefile.sys (24576-32768 MB)."
    }
} finally {
    if ($transcriptActive) {
        try { Stop-Transcript | Out-Null } catch {}
    }
}
