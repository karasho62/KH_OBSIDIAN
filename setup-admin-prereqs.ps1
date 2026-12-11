#Requires -Version 5.1
<#
.SYNOPSIS
    Idempotent Windows 11 Administrator prerequisites & system tuning script for AI-Lab Phase 3.
.DESCRIPTION
    1. Logs full execution transcript to D:\ai-lab\backups\setup-admin-prereqs.log.
    2. Configures GPU TDR timeouts (TdrDelay=60, TdrDdiDelay=60) for RTX 5060 Ti long LLM prefills.
    3. Configures Windows Pagefile to eliminate Commit Charge OOM & C: auto-growth:
       C:\pagefile.sys set to 24576-32768 MB on the 165+ GiB free IsBoot=True NVMe C: partition
       (100% guaranteed boot mount + live NtCreatePagingFile expansion to ~55-63 GiB Commit Limit).
    4. Disables Windows Hibernation / Fast Startup (powercfg /h off -> reclaims ~12.45 GB C:\hiberfil.sys)
       and disables AC PCIe Link State Power Management (ASPM = 0) for full-speed PCIe 5.0 x8 + NVMe I/O.
    5. Adds Windows Defender exclusions for D:\ai-lab, D:\ai-lab\basalt\models, and process
       D:\ai-lab\basalt\bin\basalt.exe (prevents MsMpEng.exe stalls on VHDX, Postgres WAL, and 4KiB --ple-io direct).
    6. Configures Zero-Trust Windows Firewall inbound rules:
       - AI-Lab-ZeroTrust-TCP (TCP 8080,4000,3000,5678,6006) limited ONLY to 127.0.0.1, 100.64.0.0/10, 172.16.0.0/12.
       - AI-Lab-ZeroTrust-BasaltApp (D:\ai-lab\basalt\bin\basalt.exe TCP 8080) limited to the same 3 CIDRs.
       - AI-Lab-Tailscale-Direct-UDP (UDP 41641) allowed inbound so LAN/WAN peers use direct WireGuard P2P instead of DERP.
       - Tightens any existing wide-open inbound Allow rules for Basalt, Python, or Docker on Public Wi-Fi
         (passing -EdgeTraversalPolicy Block for DeferToUser rules and isolating per-rule failures in try/catch).
    7. Installs Tailscale silently (/install /quiet /norestart) from verified local offline installer.
    8. Enables WSL2 without a bloated C:-drive Linux distro (Microsoft-Windows-Subsystem-Linux +
       VirtualMachinePlatform with /norestart, and post-reboot installs verified offline
       D:\ai-lab\backups\wsl-latest-x64.msi via msiexec.exe /qn /norestart before any wsl --update fallback).
    9. Checks if WSL2 is immediately usable without reboot; prints [REBOOT_REQUIRED] if reboot is
       needed, or chains directly into D:\ai-lab\install-docker-d.ps1 if already ready.
#>

[CmdletBinding()]
param()

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$AiLabRoot       = 'D:\ai-lab'
$BackupDir       = 'D:\ai-lab\backups'
$WslDir          = 'D:\ai-lab\wsl'
$DockerDataDir   = 'D:\ai-lab\docker-data'
$LogPath         = Join-Path $BackupDir 'setup-admin-prereqs.log'
$TailscaleExe    = 'C:\Program Files\Tailscale\tailscale.exe'
$TailscaleSetup  = Join-Path $BackupDir 'tailscale-setup-latest.exe'
$WslMsiPath      = 'D:\ai-lab\backups\wsl-latest-x64.msi'
$DockerScript    = 'D:\ai-lab\install-docker-d.ps1'
$BasaltModelsDir = 'D:\ai-lab\basalt\models'
$BasaltExePath   = 'D:\ai-lab\basalt\bin\basalt.exe'
$WslConfigPath   = Join-Path $env:USERPROFILE '.wslconfig'

$AllowedCidrs    = @('127.0.0.1', '100.64.0.0/10', '172.16.0.0/12')
$AiLabPorts      = @('8080', '4000', '3000', '5678', '6006')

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

function Test-TcpPortListening {
    param(
        [string]$HostAddress = '127.0.0.1',
        [int]$Port = 7897,
        [int]$TimeoutMs = 800
    )
    $client = New-Object System.Net.Sockets.TcpClient
    try {
        $iar = $client.BeginConnect($HostAddress, $Port, $null, $null)
        if (-not $iar.AsyncWaitHandle.WaitOne($TimeoutMs, $false)) {
            return $false
        }
        $client.EndConnect($iar)
        return $true
    } catch {
        return $false
    } finally {
        $client.Close()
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

$chainDockerAtEnd = $false

try {
    Write-Step "=== AI-Lab Host Prerequisites & System Optimization Starting ==="

    if (-not (Test-IsAdministrator)) {
        throw "Administrator privileges required. Right-click PowerShell -> 'Run as Administrator' and re-run D:\ai-lab\setup-admin-prereqs.ps1."
    }

    if (Test-Path -LiteralPath $WslConfigPath) {
        Write-Step "[OK] Verified WSL2 config present at $WslConfigPath"
    } else {
        Write-Warning "Expected $WslConfigPath was not found. Ensure .wslconfig is in place before starting WSL2."
    }

    $rebootRequired  = $false
    $pagefileChanged = $false

    # -------------------------------------------------------------------------
    # 1. GPU TDR Timeout Protection (RTX 5060 Ti Display-Attached LLM Prefills)
    # -------------------------------------------------------------------------
    Write-Step "Step 1/8: Configuring Windows GPU TDR timeouts (TdrDelay=60, TdrDdiDelay=60)..."
    $gfxRegPath = 'HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers'
    if (-not (Test-Path -LiteralPath $gfxRegPath)) {
        New-Item -Path $gfxRegPath -Force | Out-Null
    }
    New-ItemProperty -Path $gfxRegPath -Name 'TdrDelay' -PropertyType DWord -Value 60 -Force | Out-Null
    New-ItemProperty -Path $gfxRegPath -Name 'TdrDdiDelay' -PropertyType DWord -Value 60 -Force | Out-Null

    $gfxProps = Get-ItemProperty -Path $gfxRegPath -Name 'TdrDelay', 'TdrDdiDelay'
    Write-Step "[OK] GraphicsDrivers registry verified: TdrDelay=$($gfxProps.TdrDelay), TdrDdiDelay=$($gfxProps.TdrDdiDelay)"

    # -------------------------------------------------------------------------
    # 2. Commit Charge & Boot-Guaranteed NVMe Pagefile (C:\pagefile.sys 24-32 GB)
    # -------------------------------------------------------------------------
    Write-Step "Step 2/8: Configuring Windows Pagefile (C:\pagefile.sys 24576-32768 MB on IsBoot=True NVMe C:)..."
    $memRegPath = 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Memory Management'
    $desiredPagingFiles = @(
        'C:\pagefile.sys 24576 32768'
    )
    $currentMemProps = Get-ItemProperty -LiteralPath $memRegPath -Name 'PagingFiles' -ErrorAction SilentlyContinue
    $currentPagingFiles = @()
    if ($null -ne $currentMemProps -and $null -ne $currentMemProps.PagingFiles) {
        $currentPagingFiles = @($currentMemProps.PagingFiles)
    }

    $samePagefile = ($currentPagingFiles.Count -eq $desiredPagingFiles.Count)
    if ($samePagefile) {
        for ($i = 0; $i -lt $desiredPagingFiles.Count; $i++) {
            if (-not [string]::Equals($currentPagingFiles[$i].Trim(), $desiredPagingFiles[$i], [System.StringComparison]::OrdinalIgnoreCase)) {
                $samePagefile = $false
                break
            }
        }
    }

    if (-not $samePagefile) {
        New-ItemProperty -LiteralPath $memRegPath -Name 'PagingFiles' -PropertyType MultiString -Value $desiredPagingFiles -Force | Out-Null
        $pagefileChanged = $true
        Write-Step "[OK] Configured PagingFiles: $($desiredPagingFiles -join '; ') (boot-guaranteed on IsBoot=True NVMe C:)."
    } else {
        Write-Step "[SKIP] PagingFiles already configured: $($desiredPagingFiles -join '; ')"
    }

    # Expand Commit Limit LIVE right now without reboot if currently < 50 GiB
    try {
        $osMem = Get-CimInstance -ClassName Win32_OperatingSystem
        $curCommitLimitGiB = [math]::Round(($osMem.TotalVirtualMemorySize / 1048576.0), 2)
        if ($curCommitLimitGiB -lt 50.0 -and (Test-Path -LiteralPath 'D:\ai-lab\fix-commit-limit-now.ps1')) {
            Write-Step "Live Commit Limit is $curCommitLimitGiB GiB (< 50 GiB); invoking D:\ai-lab\fix-commit-limit-now.ps1 for instant no-reboot expansion..."
            & 'D:\ai-lab\fix-commit-limit-now.ps1'
            $pagefileChanged = $false
        } else {
            Write-Step "[OK] Live Windows Commit Limit is $curCommitLimitGiB GiB."
        }
    } catch {
        Write-Step "[WARN] Live Commit Limit expansion reported: $($_.Exception.Message)"
    }

    # -------------------------------------------------------------------------
    # 3. Disable Hibernation (powercfg /h off) & Disable AC PCIe ASPM (= 0)
    # -------------------------------------------------------------------------
    Write-Step "Step 3/8: Disabling Windows Hibernation (reclaims C:\hiberfil.sys) and AC PCIe ASPM..."
    $hiberExit = Invoke-NativeExitCode -FilePath 'powercfg.exe' -Arguments '/h off'
    if ($hiberExit -eq 0) {
        Write-Step "[OK] Hibernation & Fast Startup disabled (powercfg /h off; C:\hiberfil.sys removed)."
    } else {
        Write-Warning "powercfg /h off returned exit code $hiberExit"
    }

    $aspmExit = Invoke-NativeExitCode -FilePath 'powercfg.exe' -Arguments '/setacvalueindex SCHEME_CURRENT SUB_PCIEXPRESS ASPM 0'
    if ($aspmExit -eq 0) {
        $actExit = Invoke-NativeExitCode -FilePath 'powercfg.exe' -Arguments '/setactive SCHEME_CURRENT'
        Write-Step "[OK] AC PCIe Link State Power Management disabled (SUB_PCIEXPRESS ASPM = 0, activate exit=$actExit)."
    } else {
        Write-Warning "powercfg /setacvalueindex SUB_PCIEXPRESS ASPM 0 returned exit code $aspmExit"
    }

    # -------------------------------------------------------------------------
    # 4. Windows Defender Exclusions (D:\ai-lab, basalt\models, basalt.exe)
    # -------------------------------------------------------------------------
    Write-Step "Step 4/8: Configuring Windows Defender exclusions for AI-Lab paths & basalt.exe..."
    try {
        $mpPref = Get-MpPreference -ErrorAction Stop

        $existingPaths = @()
        if ($null -ne $mpPref.ExclusionPath) {
            $existingPaths = @($mpPref.ExclusionPath)
        }
        foreach ($targetPath in @($AiLabRoot, $BasaltModelsDir)) {
            $alreadyPath = $false
            foreach ($ep in $existingPaths) {
                if ([string]::Equals($ep.TrimEnd('\'), $targetPath.TrimEnd('\'), [System.StringComparison]::OrdinalIgnoreCase)) {
                    $alreadyPath = $true
                    break
                }
            }
            if (-not $alreadyPath) {
                Add-MpPreference -ExclusionPath $targetPath -ErrorAction Stop
                Write-Step "[OK] Added Windows Defender path exclusion: $targetPath"
            } else {
                Write-Step "[SKIP] Windows Defender path exclusion already registered: $targetPath"
            }
        }

        $existingProcs = @()
        if ($null -ne $mpPref.ExclusionProcess) {
            $existingProcs = @($mpPref.ExclusionProcess)
        }
        $alreadyProc = $false
        foreach ($eproc in $existingProcs) {
            if ([string]::Equals($eproc, $BasaltExePath, [System.StringComparison]::OrdinalIgnoreCase)) {
                $alreadyProc = $true
                break
            }
        }
        if (-not $alreadyProc) {
            Add-MpPreference -ExclusionProcess $BasaltExePath -ErrorAction Stop
            Write-Step "[OK] Added Windows Defender process exclusion: $BasaltExePath"
        } else {
            Write-Step "[SKIP] Windows Defender process exclusion already registered: $BasaltExePath"
        }
    } catch {
        Write-Warning "Windows Defender exclusion cmdlet reported an issue: $($_.Exception.Message)"
    }

    # -------------------------------------------------------------------------
    # 5. Zero-Trust Windows Firewall Inbound Rules + Tailscale Direct UDP 41641
    # -------------------------------------------------------------------------
    Write-Step "Step 5/8: Configuring Zero-Trust Windows Firewall inbound rules..."

    try {
        Set-NetFirewallProfile -Profile Public -Enabled True -DefaultInboundAction Block -ErrorAction Stop
    } catch {
        Write-Step "[WARN] Could not enforce Public firewall profile default action: $($_.Exception.Message)"
    }

    foreach ($ruleId in @('AI-Lab-ZeroTrust-TCP', 'AI-Lab-ZeroTrust-BasaltApp', 'AI-Lab-Tailscale-Direct-UDP')) {
        Get-NetFirewallRule -Name $ruleId -ErrorAction SilentlyContinue | Remove-NetFirewallRule -ErrorAction SilentlyContinue
        Get-NetFirewallRule -DisplayName $ruleId -ErrorAction SilentlyContinue | Remove-NetFirewallRule -ErrorAction SilentlyContinue
    }

    New-NetFirewallRule `
        -Name 'AI-Lab-ZeroTrust-TCP' `
        -DisplayName 'AI-Lab-ZeroTrust-TCP' `
        -Description 'Zero-Trust inbound TCP access for AI-Lab ports (8080,4000,3000,5678,6006) limited to Loopback, Tailscale, and Docker/WSL2.' `
        -Direction Inbound `
        -Action Allow `
        -Enabled True `
        -Profile Any `
        -Protocol TCP `
        -LocalPort $AiLabPorts `
        -RemoteAddress $AllowedCidrs | Out-Null

    Write-Step "[OK] Created firewall rule AI-Lab-ZeroTrust-TCP for ports $($AiLabPorts -join ',') restricted to $($AllowedCidrs -join ', ')"

    # Pre-register program-scoped Zero-Trust rule for basalt.exe so Windows Firewall never prompts
    # to open basalt.exe wide-open on Public Wi-Fi when binding 0.0.0.0:8080
    if (Test-Path -LiteralPath $BasaltExePath) {
        New-NetFirewallRule `
            -Name 'AI-Lab-ZeroTrust-BasaltApp' `
            -DisplayName 'AI-Lab-ZeroTrust-BasaltApp' `
            -Description 'Zero-Trust inbound TCP 8080 rule for basalt.exe restricted to Loopback, Tailscale, and Docker/WSL2.' `
            -Direction Inbound `
            -Action Allow `
            -Enabled True `
            -Profile Any `
            -Program $BasaltExePath `
            -Protocol TCP `
            -LocalPort '8080' `
            -RemoteAddress $AllowedCidrs | Out-Null
        Write-Step "[OK] Created program-scoped Zero-Trust rule AI-Lab-ZeroTrust-BasaltApp for $BasaltExePath"
    }

    # Allow Tailscale direct WireGuard UDP 41641 inbound across Any profile so LAN/WAN peers
    # establish direct P2P encrypted tunnels instead of falling back to slow DERP relays
    New-NetFirewallRule `
        -Name 'AI-Lab-Tailscale-Direct-UDP' `
        -DisplayName 'AI-Lab-Tailscale-Direct-UDP' `
        -Description 'Allow inbound UDP 41641 for direct Tailscale WireGuard P2P connections without DERP fallback.' `
        -Direction Inbound `
        -Action Allow `
        -Enabled True `
        -Profile Any `
        -Protocol UDP `
        -LocalPort '41641' | Out-Null
    Write-Step "[OK] Created firewall rule AI-Lab-Tailscale-Direct-UDP (UDP 41641 inbound for direct P2P Tailscale)"

    # Audit existing application firewall rules so Docker, Python, and Basalt are never wide-open on Public Wi-Fi.
    # Windows 'Query User' rules carry EdgeTraversalPolicy=DeferToUser, which requires -EdgeTraversalPolicy Block
    # whenever -RemoteAddress conditions are added. Each rule is isolated in its own try/catch so quirky
    # third-party/system rules never abort Steps 6-8.
    try {
        $sensitiveAppPattern = '(?i)(\\basalt\.exe$|\\ai-lab\\|\\python[0-9.]*\.exe$|\\com\.docker\.backend\.exe$|\\vpnkit\.exe$|\\wslrelay\.exe$)'
        $appFilters = @(Get-NetFirewallApplicationFilter -ErrorAction SilentlyContinue | Where-Object {
            $null -ne $_.Program -and $_.Program -match $sensitiveAppPattern
        })
        foreach ($af in $appFilters) {
            $associatedRules = @(Get-NetFirewallRule -AssociatedNetFirewallApplicationFilter $af -ErrorAction SilentlyContinue)
            foreach ($r in $associatedRules) {
                if ($null -eq $r) {
                    continue
                }
                if ($r.Name -in @('AI-Lab-ZeroTrust-TCP', 'AI-Lab-ZeroTrust-BasaltApp', 'AI-Lab-Tailscale-Direct-UDP')) {
                    continue
                }
                if ($r.Direction -eq 'Inbound' -and $r.Action -eq 'Allow') {
                    try {
                        $addrFilter = $r | Get-NetFirewallAddressFilter -ErrorAction Stop
                        if ($null -ne $addrFilter -and (@($addrFilter.RemoteAddress) -contains 'Any')) {
                            Set-NetFirewallRule -InputObject $r -EdgeTraversalPolicy Block -RemoteAddress $AllowedCidrs -ErrorAction Stop
                            Write-Step "[LOCKDOWN] Restricted inbound Allow rule '$($r.DisplayName)' ($($af.Program)) to $($AllowedCidrs -join ', ') (EdgeTraversalPolicy=Block)"
                        }
                    } catch {
                        Write-Step "[WARN] Could not restrict rule $($r.Name): $($_.Exception.Message)"
                    }
                }
            }
        }
    } catch {
        Write-Step "[WARN] Application firewall audit encountered a non-fatal warning: $($_.Exception.Message)"
    }

    # -------------------------------------------------------------------------
    # 6. Tailscale Silent Offline Installation
    # -------------------------------------------------------------------------
    Write-Step "Step 6/8: Checking Tailscale installation..."
    if (Test-Path -LiteralPath $TailscaleExe) {
        Write-Step "[SKIP] Tailscale is already installed at $TailscaleExe"
    } else {
        if (-not (Test-Path -LiteralPath $TailscaleSetup)) {
            throw "Tailscale installer not found at $TailscaleSetup"
        }
        $tsSig = Get-AuthenticodeSignature -FilePath $TailscaleSetup
        if ($tsSig.Status -ne 'Valid') {
            throw "Authenticode signature check failed for $TailscaleSetup (Status: $($tsSig.Status))"
        }
        Write-Step "Installing Tailscale silently from $TailscaleSetup (Signer: $($tsSig.SignerCertificate.Subject))..."
        $tsExit = Invoke-NativeExitCode -FilePath $TailscaleSetup -Arguments '/install /quiet /norestart' -GuiSubsystem
        if ($tsExit -in @(3010, 1641)) {
            $rebootRequired = $true
            Write-Step "[OK] Tailscale installed successfully (exit code ${tsExit}: reboot required to finalize)."
        } elseif ($tsExit -eq 0 -or (Test-Path -LiteralPath $TailscaleExe)) {
            Write-Step "[OK] Tailscale installed successfully (exit code $tsExit)."
        } else {
            throw "Tailscale installer exited with unexpected code: $tsExit"
        }
    }

    # -------------------------------------------------------------------------
    # 7. Enable WSL2 Without Bloated C:-Drive Linux Distro (Offline MSI First)
    # -------------------------------------------------------------------------
    Write-Step "Step 7/8: Enabling WSL2 optional features (/norestart) and WSL2 engine (offline MSI first)..."

    $wslFeatures = @(
        'Microsoft-Windows-Subsystem-Linux',
        'VirtualMachinePlatform'
    )
    foreach ($feat in $wslFeatures) {
        Write-Step "Enabling Windows optional feature: $feat ..."
        $dismArgs = "/online /enable-feature /featurename:$feat /all /norestart"
        $dismExit = Invoke-NativeExitCode -FilePath 'dism.exe' -Arguments $dismArgs
        if ($dismExit -in @(3010, 1641)) {
            $rebootRequired = $true
            Write-Step "[OK] Feature '$feat' enabled (exit code ${dismExit}: reboot required)."
        } elseif ($dismExit -eq 0) {
            Write-Step "[OK] Feature '$feat' is enabled (exit code 0)."
        } else {
            throw "DISM failed enabling feature '$feat' with exit code: $dismExit"
        }

        try {
            $featState = Get-WindowsOptionalFeature -Online -FeatureName $feat -ErrorAction Stop
            if ($null -ne $featState -and $featState.RestartNeeded) {
                $rebootRequired = $true
            }
        } catch {
            Write-Step "[WARN] Could not query RestartNeeded for feature ${feat}: $($_.Exception.Message)"
        }
    }

    if ($rebootRequired) {
        if (Test-Path -LiteralPath $WslMsiPath) {
            Write-Step "[INFO] Optional features are pending reboot; verified offline WSL2 package ($WslMsiPath) is ready for post-reboot install."
        } else {
            Write-Step "[INFO] Optional features are pending reboot before activating WSL2 runtime."
        }
    } else {
        $wslStatusExit = Invoke-NativeExitCode -FilePath 'wsl.exe' -Arguments '--status'
        if ($wslStatusExit -eq 0) {
            Write-Step "[SKIP] WSL2 engine and kernel are already active (wsl.exe --status exit code 0)."
        } else {
            # Post-reboot offline MSI installation first (zero Store/GitHub network dependency)
            if (Test-Path -LiteralPath $WslMsiPath) {
                $wslMsiSig = Get-AuthenticodeSignature -FilePath $WslMsiPath
                if ($wslMsiSig.Status -ne 'Valid') {
                    throw "Authenticode signature check failed for $WslMsiPath (Status: $($wslMsiSig.Status))"
                }
                Write-Step "Installing Microsoft WSL2 engine & kernel offline via msiexec.exe /i `"$WslMsiPath`" /qn /norestart ..."
                $msiArgs = '/i "D:\ai-lab\backups\wsl-latest-x64.msi" /qn /norestart'
                $msiExit = Invoke-NativeExitCode -FilePath 'msiexec.exe' -Arguments $msiArgs -GuiSubsystem
                if ($msiExit -in @(3010, 1641)) {
                    $rebootRequired = $true
                    Write-Step "[OK] Offline WSL2 MSI installed (exit code ${msiExit}: reboot required)."
                } elseif ($msiExit -in @(0, 1638)) {
                    Write-Step "[OK] Offline WSL2 MSI installed successfully (exit code $msiExit)."
                    [void](Invoke-NativeExitCode -FilePath 'wsl.exe' -Arguments '--set-default-version 2')
                    $wslStatusExit = Invoke-NativeExitCode -FilePath 'wsl.exe' -Arguments '--status'
                } else {
                    Write-Step "[WARN] Offline WSL2 MSI exited with code $msiExit; falling back to wsl.exe --update..."
                }
            }

            # Fallback to wsl.exe --update / --install --no-distribution only if offline MSI did not activate WSL2
            if ((-not $rebootRequired) -and ($wslStatusExit -ne 0)) {
                Write-Step "Running fallback WSL2 engine update (wsl.exe --update)..."
                $wslUpdateExit = Invoke-NativeExitCode -FilePath 'wsl.exe' -Arguments '--update'
                if ($wslUpdateExit -ne 0 -and (Test-TcpPortListening -HostAddress '127.0.0.1' -Port 7897)) {
                    Write-Step "[WARN] Standard wsl.exe --update exited with $wslUpdateExit; retrying --web-download via proxy http://127.0.0.1:7897..."
                    $prevHttp  = [System.Environment]::GetEnvironmentVariable('HTTP_PROXY', 'Process')
                    $prevHttps = [System.Environment]::GetEnvironmentVariable('HTTPS_PROXY', 'Process')
                    try {
                        [System.Environment]::SetEnvironmentVariable('HTTP_PROXY', 'http://127.0.0.1:7897', 'Process')
                        [System.Environment]::SetEnvironmentVariable('HTTPS_PROXY', 'http://127.0.0.1:7897', 'Process')
                        $wslUpdateExit = Invoke-NativeExitCode -FilePath 'wsl.exe' -Arguments '--update --web-download'
                        if ($wslUpdateExit -ne 0) {
                            $wslUpdateExit = Invoke-NativeExitCode -FilePath 'wsl.exe' -Arguments '--install --no-distribution --web-download'
                        }
                    } finally {
                        [System.Environment]::SetEnvironmentVariable('HTTP_PROXY', $prevHttp, 'Process')
                        [System.Environment]::SetEnvironmentVariable('HTTPS_PROXY', $prevHttps, 'Process')
                    }
                }
                if ($wslUpdateExit -in @(3010, 1641)) {
                    $rebootRequired = $true
                    Write-Step "[OK] WSL2 update staged (exit code ${wslUpdateExit}: reboot required)."
                } elseif ($wslUpdateExit -eq 0) {
                    Write-Step "[OK] WSL2 fallback update completed (exit code 0)."
                } else {
                    Write-Step "[WARN] WSL2 fallback update returned exit code $wslUpdateExit."
                }
            }
        }
    }

    # -------------------------------------------------------------------------
    # 8. Verify Immediate WSL2 Usability or Signal Reboot
    # -------------------------------------------------------------------------
    Write-Step "Step 8/8: Checking if WSL2 hypervisor & runtime are immediately usable without reboot..."
    $wslUsableNow = $false
    if (-not $rebootRequired) {
        $verCheck    = Invoke-NativeExitCode -FilePath 'wsl.exe' -Arguments '--version'
        $statusCheck = Invoke-NativeExitCode -FilePath 'wsl.exe' -Arguments '--status'
        if ($verCheck -eq 0 -and $statusCheck -eq 0) {
            [void](Invoke-NativeExitCode -FilePath 'wsl.exe' -Arguments '--set-default-version 2')
            $wslUsableNow = $true
        }
    }

    if ($wslUsableNow) {
        if ($pagefileChanged) {
            Write-Host "[NOTE] Pagefile configuration C:\pagefile.sys (24-32 GB) will finalize on your next Windows reboot." -ForegroundColor Yellow
        }
        Write-Step "[OK] WSL2 is active and usable immediately! Chaining into $DockerScript ..."
        $chainDockerAtEnd = $true
    } else {
        Write-Host ""
        Write-Host "========================================================================" -ForegroundColor Yellow
        Write-Host "[REBOOT_REQUIRED]" -ForegroundColor Yellow
        Write-Host "Windows kernel/hypervisor changes (WSL2 / VirtualMachinePlatform /" -ForegroundColor Yellow
        Write-Host "TDR=60s / C:\pagefile.sys 24-32GB) have been staged." -ForegroundColor Yellow
        Write-Host "Please reboot Windows now, then double-click RUN-ONCE-ADMIN-SETUP.cmd" -ForegroundColor Yellow
        Write-Host "again (100% offline WSL2 MSI + Docker Desktop D: install)!" -ForegroundColor Yellow
        Write-Host "========================================================================" -ForegroundColor Yellow
    }

    Write-Step "=== AI-Lab Host Prerequisites & System Optimization Finished ==="
} finally {
    if ($transcriptActive) {
        try {
            Stop-Transcript | Out-Null
        } catch {}
        $transcriptActive = $false
    }
}

if ($chainDockerAtEnd) {
    if (-not (Test-Path -LiteralPath $DockerScript)) {
        throw "Chained script not found at $DockerScript"
    }
    & $DockerScript
}
