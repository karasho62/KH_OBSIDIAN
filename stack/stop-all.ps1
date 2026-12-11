# =============================================================================
# AI-Lab 1-Click Full Stop & RAM/VRAM Reclaim (D:\ai-lab\stack\stop-all.ps1)
# Pure 7-bit ASCII | UTF-8 without BOM | Windows PowerShell 5.1
#
# 1. Runs D:\ai-lab\stack\stack.ps1 stop (docker compose down + bounded wsl --shutdown)
# 2. Cleanly closes Docker Desktop GUI/backend processes so 0 MB tray RAM remains
# 3. Runs D:\ai-lab\basalt\stop-basalt.ps1 to free 100% RTX 5060 Ti VRAM & RAM
# 4. Runs final bounded wsl --shutdown (8s timeout) & prints reclaimed VRAM/RAM
# =============================================================================

$ErrorActionPreference = 'Continue'

$StackScript      = 'D:\ai-lab\stack\stack.ps1'
$StopBasaltScript = 'D:\ai-lab\basalt\stop-basalt.ps1'

function Invoke-BoundedWslShutdown {
    param([int]$TimeoutMs = 8000)
    $wslCmd = Get-Command 'wsl.exe' -ErrorAction SilentlyContinue
    if ($null -eq $wslCmd) {
        return
    }
    try {
        $p = Start-Process -FilePath $wslCmd.Source -ArgumentList @('--shutdown') -NoNewWindow -PassThru -RedirectStandardOutput "$env:TEMP\ailab_stop_wsl_o.txt" -RedirectStandardError "$env:TEMP\ailab_stop_wsl_e.txt"
        if (-not $p.WaitForExit($TimeoutMs)) {
            Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue
            Write-Host "      [WARN] Final 'wsl --shutdown' timed out after $([int]($TimeoutMs / 1000))s (skipped without blocking)." -ForegroundColor Yellow
        }
    } catch {
    }
}

Write-Host "[1/3] Stopping Docker Stack containers and shutting down WSL2..." -ForegroundColor Cyan
if (Test-Path -LiteralPath $StackScript) {
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $StackScript stop
}

Write-Host ""
Write-Host "[2/3] Stopping Native Windows Basalt Engine..." -ForegroundColor Cyan
if (Test-Path -LiteralPath $StopBasaltScript) {
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $StopBasaltScript
}

Write-Host ""
Write-Host "[3/3] Closing Docker Desktop user-session processes..." -ForegroundColor Cyan
$dockerProcs = Get-Process -Name 'Docker Desktop', 'com.docker.backend', 'com.docker.build', 'vpnkit' -ErrorAction SilentlyContinue
if ($dockerProcs) {
    $names = ($dockerProcs | ForEach-Object { "$($_.ProcessName)($($_.Id))" }) -join ', '
    $dockerProcs | Stop-Process -Force -ErrorAction SilentlyContinue
    Write-Host "      [OK] Closed Docker Desktop processes: $names" -ForegroundColor Green
} else {
    Write-Host "      [OK] Docker Desktop is already closed." -ForegroundColor DarkGray
}
Invoke-BoundedWslShutdown -TimeoutMs 8000

Start-Sleep -Seconds 2

Write-Host ""
Write-Host "=============================================================================" -ForegroundColor Green
Write-Host " POST-SHUTDOWN HARDWARE HEADROOM (READY FOR GAMING / FULL DESKTOP USE)" -ForegroundColor Green
Write-Host "=============================================================================" -ForegroundColor Green

try {
    $os = Get-CimInstance Win32_OperatingSystem -ErrorAction SilentlyContinue
    if ($null -ne $os) {
        $totRam  = [math]::Round($os.TotalVisibleMemorySize / 1MB, 2)
        $freeRam = [math]::Round($os.FreePhysicalMemory / 1MB, 2)
        $usedRam = [math]::Round($totRam - $freeRam, 2)
        Write-Host "  System RAM : ${freeRam} GiB FREE (${usedRam} / ${totRam} GiB used)" -ForegroundColor White
    }
} catch {
}

$nvSmi = Get-Command 'nvidia-smi.exe' -ErrorAction SilentlyContinue
if ($null -ne $nvSmi) {
    $gpuLine = & $nvSmi.Source --query-gpu=name,memory.used,memory.free,memory.total --format=csv,noheader,nounits 2>$null
    if ($LASTEXITCODE -eq 0 -and -not [string]::IsNullOrWhiteSpace($gpuLine)) {
        $p = ([string]$gpuLine).Split(',')
        if ($p.Count -ge 4) {
            Write-Host ("  GPU VRAM   : " + $p[2].Trim() + " MiB FREE (" + $p[1].Trim() + " / " + $p[3].Trim() + " MiB used on " + $p[0].Trim() + ")") -ForegroundColor White
        }
    }
}
Write-Host "=============================================================================" -ForegroundColor Green
