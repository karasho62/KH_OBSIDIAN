#Requires -Version 5.1
<#
.SYNOPSIS
    Idempotent Docker Desktop WSL2 installer targeting D:\ai-lab\docker-data with auto-start disabled.
.DESCRIPTION
    1. Logs transcript to D:\ai-lab\backups\install-docker-d.log.
    2. Verifies WSL2 is active (auto-installing offline D:\ai-lab\backups\wsl-latest-x64.msi via
       msiexec.exe /qn /norestart if post-reboot optional features are active and wsl --status is nonzero).
    3. Installs Docker Desktop silently onto D:\ai-lab\docker-data using WSL2 backend:
       install --quiet --accept-license --backend=wsl-2 --wsl-default-data-root="D:\ai-lab\docker-data"
    4. Disables Docker Desktop Windows boot auto-start (removes HKCU/HKLM/HKU Run 'Docker Desktop'
       entries and sets autoStart: false in %APPDATA%\Docker\settings-store.json if present) so
       Docker never consumes RAM on startup unless explicitly launched.
    5. Locks down any newly created Docker inbound Allow firewall rules to Zero-Trust CIDRs
       (127.0.0.1, 100.64.0.0/10, 172.16.0.0/12) with -EdgeTraversalPolicy Block and per-rule try/catch.
#>

[CmdletBinding()]
param()

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$BackupDir       = 'D:\ai-lab\backups'
$WslDir          = 'D:\ai-lab\wsl'
$DockerDataDir   = 'D:\ai-lab\docker-data'
$LogPath         = Join-Path $BackupDir 'install-docker-d.log'
$WslMsiPath      = 'D:\ai-lab\backups\wsl-latest-x64.msi'
$DockerInstaller = Join-Path $BackupDir 'DockerDesktopInstaller.exe'
$DockerExe       = 'C:\Program Files\Docker\Docker\Docker Desktop.exe'
$AllowedCidrs    = @('127.0.0.1', '100.64.0.0/10', '172.16.0.0/12')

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

function Invoke-NativeExitCode {
    param(
        [Parameter(Mandatory = $true)][string]$FilePath,
        [Parameter(Mandatory = $true)][string]$Arguments,
        [switch]$GuiSubsystem
    )
    $prevEap = $ErrorActionPreference
    try {
        $ErrorActionPreference = 'Continue'
        if ($GuiSubsystem) {
            $proc = Start-Process -FilePath $FilePath -ArgumentList $Arguments -Wait -PassThru -ErrorAction Stop
        } else {
            $proc = Start-Process -FilePath $FilePath -ArgumentList $Arguments -Wait -PassThru -NoNewWindow -ErrorAction Stop
        }
        $proc.WaitForExit()
        return [int]$proc.ExitCode
    } finally {
        $ErrorActionPreference = $prevEap
    }
}

function Disable-DockerSettingsAutoStart {
    param([Parameter(Mandatory = $true)][string]$JsonPath)

    try {
        if (-not (Test-Path -LiteralPath $JsonPath)) {
            Write-Step "[INFO] Docker settings file not yet created (will default on first launch): $JsonPath"
            return
        }

        $raw = Get-Content -LiteralPath $JsonPath -Raw -Encoding UTF8
        if ([string]::IsNullOrWhiteSpace($raw)) {
            return
        }

        $cfg = $raw | ConvertFrom-Json
        $prop = $cfg.PSObject.Properties['autoStart']
        if ($null -ne $prop) {
            $prop.Value = $false
        } else {
            Add-Member -InputObject $cfg -NotePropertyName 'autoStart' -NotePropertyValue $false
        }

        $updatedJson = $cfg | ConvertTo-Json -Depth 16
        $utf8NoBom   = New-Object System.Text.UTF8Encoding($false)
        [System.IO.File]::WriteAllText($JsonPath, $updatedJson, $utf8NoBom)
        Write-Step "[OK] Set autoStart=false (UTF-8 without BOM) in $JsonPath"
    } catch {
        Write-Step "[WARN] Could not update Docker settings file ${JsonPath}: $($_.Exception.Message)"
    }
}

foreach ($dir in @($BackupDir, $WslDir, $DockerDataDir)) {
    if (-not (Test-Path -LiteralPath $dir)) {
        New-Item -ItemType Directory -Path $dir -Force | Out-Null
    }
}

$transcriptActive = $false
try {
    Start-Transcript -Path $LogPath -Append | Out-Null
    $transcriptActive = $true
} catch {
    Write-Warning "Could not start new transcript at ${LogPath}: $($_.Exception.Message)"
}

try {
    Write-Step "=== AI-Lab Docker Desktop (D: Drive WSL2 Backend) Setup Starting ==="

    if (-not (Test-IsAdministrator)) {
        throw "Administrator privileges required. Right-click PowerShell -> 'Run as Administrator' and re-run D:\ai-lab\install-docker-d.ps1."
    }

    # -------------------------------------------------------------------------
    # 1. Pre-Flight Check: Verify WSL2 Is Active (Offline MSI Auto-Install)
    # -------------------------------------------------------------------------
    Write-Step "Step 1/4: Checking WSL2 readiness..."
    foreach ($feat in @('Microsoft-Windows-Subsystem-Linux', 'VirtualMachinePlatform')) {
        try {
            $featInfo = Get-WindowsOptionalFeature -Online -FeatureName $feat -ErrorAction Stop
            if ($null -ne $featInfo -and $featInfo.RestartNeeded) {
                Write-Host "[REBOOT_REQUIRED] Windows feature '$feat' still requires a reboot before installing Docker Desktop." -ForegroundColor Yellow
                exit 1
            }
        } catch {
            Write-Step "[WARN] Optional feature state query for ${feat}: $($_.Exception.Message)"
        }
    }

    $wslStatusExit = Invoke-NativeExitCode -FilePath 'wsl.exe' -Arguments '--status'
    if ($wslStatusExit -ne 0 -and (Test-Path -LiteralPath $WslMsiPath)) {
        $wslMsiSig = Get-AuthenticodeSignature -FilePath $WslMsiPath
        if ($wslMsiSig.Status -ne 'Valid') {
            throw "Authenticode signature check failed for $WslMsiPath (Status: $($wslMsiSig.Status))"
        }
        Write-Step "Installing Microsoft WSL2 engine & kernel offline via msiexec.exe /i `"$WslMsiPath`" /qn /norestart ..."
        $msiExit = Invoke-NativeExitCode -FilePath 'msiexec.exe' -Arguments '/i "D:\ai-lab\backups\wsl-latest-x64.msi" /qn /norestart' -GuiSubsystem
        if ($msiExit -in @(0, 1638)) {
            Write-Step "[OK] Offline WSL2 MSI installed successfully (exit code $msiExit)."
            [void](Invoke-NativeExitCode -FilePath 'wsl.exe' -Arguments '--set-default-version 2')
            $wslStatusExit = Invoke-NativeExitCode -FilePath 'wsl.exe' -Arguments '--status'
        } elseif ($msiExit -in @(3010, 1641)) {
            Write-Host "[REBOOT_REQUIRED] Offline WSL2 MSI installed (exit code $msiExit) and requires a Windows reboot." -ForegroundColor Yellow
            exit 1
        }
    }

    if ($wslStatusExit -ne 0) {
        Write-Host "[REBOOT_REQUIRED] wsl.exe --status returned exit code $wslStatusExit. Complete setup-admin-prereqs.ps1 and reboot Windows first." -ForegroundColor Yellow
        exit 1
    }
    Write-Step "[OK] WSL2 runtime is ready."

    # -------------------------------------------------------------------------
    # 2. Install Docker Desktop onto D:\ai-lab\docker-data
    # -------------------------------------------------------------------------
    Write-Step "Step 2/4: Checking Docker Desktop installation..."
    if (Test-Path -LiteralPath $DockerExe) {
        Write-Step "[SKIP] Docker Desktop is already installed at $DockerExe"
    } else {
        if (-not (Test-Path -LiteralPath $DockerInstaller)) {
            throw "Docker Desktop installer not found at $DockerInstaller"
        }
        $dockerSig = Get-AuthenticodeSignature -FilePath $DockerInstaller
        if ($dockerSig.Status -ne 'Valid') {
            throw "Authenticode signature check failed for $DockerInstaller (Status: $($dockerSig.Status))"
        }

        $installArgs = 'install --quiet --accept-license --backend=wsl-2 --wsl-default-data-root="D:\ai-lab\docker-data"'
        Write-Step "Running $DockerInstaller $installArgs ..."
        $dockerExit = Invoke-NativeExitCode -FilePath $DockerInstaller -Arguments $installArgs -GuiSubsystem
        if ($dockerExit -in @(3010, 1641)) {
            Write-Step "[OK] Docker Desktop installed onto D:\ai-lab\docker-data (exit code ${dockerExit}: reboot/re-login recommended)."
        } elseif ($dockerExit -eq 0 -or (Test-Path -LiteralPath $DockerExe)) {
            Write-Step "[OK] Docker Desktop installed onto D:\ai-lab\docker-data (exit code $dockerExit)."
        } else {
            throw "DockerDesktopInstaller.exe failed with exit code: $dockerExit"
        }
    }

    # -------------------------------------------------------------------------
    # 3. Disable Docker Desktop Auto-Start on Windows Boot
    # -------------------------------------------------------------------------
    Write-Step "Step 3/4: Disabling Docker Desktop boot auto-start..."

    $runRegPaths = @(
        'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run',
        'HKLM:\Software\Microsoft\Windows\CurrentVersion\Run'
    )
    try {
        $hkuRunPaths = @(Get-ChildItem -Path 'Registry::HKEY_USERS\*\Software\Microsoft\Windows\CurrentVersion\Run' -ErrorAction SilentlyContinue)
        foreach ($hkuItem in $hkuRunPaths) {
            if ($null -ne $hkuItem) {
                $runRegPaths += "Registry::$($hkuItem.Name)"
            }
        }
    } catch {
        Write-Step "[WARN] Could not enumerate HKEY_USERS Run keys: $($_.Exception.Message)"
    }

    foreach ($regPath in ($runRegPaths | Select-Object -Unique)) {
        try {
            if (Test-Path -LiteralPath $regPath) {
                $existingVal = Get-ItemProperty -LiteralPath $regPath -Name 'Docker Desktop' -ErrorAction SilentlyContinue
                if ($null -ne $existingVal) {
                    Remove-ItemProperty -LiteralPath $regPath -Name 'Docker Desktop' -Force -ErrorAction Stop
                    Write-Step "[OK] Removed 'Docker Desktop' startup entry from $regPath"
                }
            }
        } catch {
            Write-Step "[WARN] Could not remove Docker Desktop Run entry from ${regPath}: $($_.Exception.Message)"
        }
    }

    $candidateSettingsPaths = @(
        (Join-Path $env:APPDATA 'Docker\settings-store.json'),
        (Join-Path $env:APPDATA 'Docker\settings.json')
    ) | Select-Object -Unique

    foreach ($sPath in $candidateSettingsPaths) {
        Disable-DockerSettingsAutoStart -JsonPath $sPath
    }

    # -------------------------------------------------------------------------
    # 4. Enforce Zero-Trust Firewall CIDR Restrictions on Docker Inbound Rules
    # -------------------------------------------------------------------------
    Write-Step "Step 4/4: Auditing Docker inbound firewall rules for Public Wi-Fi safety..."
    try {
        $dockerAppPattern = '(?i)(\\com\.docker\.backend\.exe$|\\vpnkit\.exe$|\\wslrelay\.exe$|\\Docker Desktop\.exe$)'
        $appFilters = @(Get-NetFirewallApplicationFilter -ErrorAction SilentlyContinue | Where-Object {
            $null -ne $_.Program -and $_.Program -match $dockerAppPattern
        })
        foreach ($af in $appFilters) {
            $rules = @(Get-NetFirewallRule -AssociatedNetFirewallApplicationFilter $af -ErrorAction SilentlyContinue)
            foreach ($r in $rules) {
                if ($null -eq $r) {
                    continue
                }
                if ($r.Direction -eq 'Inbound' -and $r.Action -eq 'Allow') {
                    try {
                        $addrFilter = $r | Get-NetFirewallAddressFilter -ErrorAction Stop
                        if ($null -ne $addrFilter -and (@($addrFilter.RemoteAddress) -contains 'Any')) {
                            Set-NetFirewallRule -InputObject $r -EdgeTraversalPolicy Block -RemoteAddress $AllowedCidrs -ErrorAction Stop
                            Write-Step "[LOCKDOWN] Restricted Docker inbound rule '$($r.DisplayName)' to $($AllowedCidrs -join ', ') (EdgeTraversalPolicy=Block)"
                        }
                    } catch {
                        Write-Step "[WARN] Could not restrict rule $($r.Name): $($_.Exception.Message)"
                    }
                }
            }
        }
    } catch {
        Write-Step "[WARN] Docker firewall rule audit encountered a non-fatal warning: $($_.Exception.Message)"
    }

    Write-Step "=== AI-Lab Docker Desktop Setup Finished Successfully ==="
    Write-Host "Note: Log out and log back in (or reboot) if 'docker info' reports user $($env:USERNAME) is not yet in the docker-users token." -ForegroundColor Green
} finally {
    if ($transcriptActive) {
        try {
            Stop-Transcript | Out-Null
        } catch {}
    }
}
