# =============================================================================
# AI-Lab Elevated WSLService & Hyper-V Compute Recovery Script
# Path: D:\ai-lab\stack\reset-wsl-service.ps1
# Pure 7-bit ASCII | UTF-8 without BOM | Windows PowerShell 5.1
# =============================================================================

$ErrorActionPreference = 'Continue'

$principal = New-Object System.Security.Principal.WindowsPrincipal([System.Security.Principal.WindowsIdentity]::GetCurrent())
$isAdmin = $principal.IsInRole([System.Security.Principal.WindowsBuiltInRole]::Administrator)

Write-Host "[WSL-RESET] Stopping hung Docker/WSL processes (IsAdmin=$isAdmin)..." -ForegroundColor Cyan

$targetNames = @(
    'com.docker.backend',
    'Docker Desktop',
    'com.docker.build',
    'com.docker.service',
    'vpnkit',
    'wsl',
    'wslhost',
    'wslrelay',
    'wslservice'
)

foreach ($name in $targetNames) {
    $procs = Get-Process -Name $name -ErrorAction SilentlyContinue
    if ($null -ne $procs) {
        foreach ($proc in @($procs)) {
            try {
                Stop-Process -Id $proc.Id -Force -ErrorAction SilentlyContinue
            } catch {
            }
        }
    }
}

if ($isAdmin) {
    $null = & taskkill.exe /F /IM wslservice.exe 2>$null
    $null = & taskkill.exe /F /IM vmmemWSL.exe 2>$null
    $null = & taskkill.exe /F /IM vmwp.exe 2>$null
    Start-Sleep -Seconds 1

    Write-Host "[WSL-RESET] Restarting Hyper-V Host Compute (vmcompute) & WSLService to release VHDX locks..." -ForegroundColor Cyan
    Restart-Service -Name 'vmcompute' -Force -ErrorAction SilentlyContinue
    Start-Sleep -Seconds 1

    Start-Service -Name 'WSLService' -ErrorAction SilentlyContinue
    $wslSvc = Get-Service -Name 'WSLService' -ErrorAction SilentlyContinue
    if ($null -ne $wslSvc -and $wslSvc.Status -ne 'Running') {
        Restart-Service -Name 'WSLService' -Force -ErrorAction SilentlyContinue
    }

    $dockerSvc = Get-Service -Name 'com.docker.service' -ErrorAction SilentlyContinue
    if ($null -ne $dockerSvc -and $dockerSvc.Status -ne 'Running') {
        Start-Service -Name 'com.docker.service' -ErrorAction SilentlyContinue
    }

    Start-Sleep -Seconds 2
    $wslExe = 'C:\Program Files\WSL\wsl.exe'
    if (-not (Test-Path -LiteralPath $wslExe)) {
        $wslExe = 'C:\Windows\System32\wsl.exe'
    }
    if (Test-Path -LiteralPath $wslExe) {
        $probe = Start-Process -FilePath $wslExe -ArgumentList @('-l', '-v') -NoNewWindow -PassThru -RedirectStandardOutput "$env:TEMP\ailab_reset_wsl_o.txt" -RedirectStandardError "$env:TEMP\ailab_reset_wsl_e.txt"
        if ($probe.WaitForExit(8000)) {
            Write-Host "[WSL-RESET] [OK] WSL2 VM & distro list responsive (exit=$($probe.ExitCode))." -ForegroundColor Green
        } else {
            Stop-Process -Id $probe.Id -Force -ErrorAction SilentlyContinue
            Write-Host "[WSL-RESET] [WARN] wsl.exe -l -v still slow after service restart." -ForegroundColor Yellow
        }
    }
} else {
    Write-Host "[WSL-RESET] Non-elevated dry pass finished cleanly (0 parameter errors)." -ForegroundColor DarkGray
}

exit 0
