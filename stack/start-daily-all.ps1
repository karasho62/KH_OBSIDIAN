# =============================================================================
# AI-Lab 1-Click Daily Start Helper (D:\ai-lab\stack\start-daily-all.ps1)
# Pure 7-bit ASCII | UTF-8 without BOM | Windows PowerShell 5.1
#
# ORDER MATTERS ON 32GB RAM:
# 0. Verifies WSLService responsiveness (auto-heals wedged WSLService via UAC
#    if needed, and pre-warms WSL2 single-threaded before Docker Desktop).
# 1. Starts Daily Docker Stack (core + research, ~2.2 GiB RAM) FIRST so WSL2 /
#    Hyper-V gets clean memory before Basalt page-locks free RAM.
# 2. Starts Native Windows Basalt (start-stq16g.ps1 -NoOpen) SECOND so Basalt
#    sizes its page-locked host cache complement accurately beside Docker,
#    waits for /health loaded:true, and prints full Tailscale connection cards.
# =============================================================================

$ErrorActionPreference = 'Stop'

$BasaltScript = 'D:\ai-lab\basalt\start-stq16g.ps1'
$StackScript  = 'D:\ai-lab\stack\stack.ps1'

function Test-WslResponsive {
    param([int]$TimeoutMs = 8000)
    $wslExe = 'C:\Program Files\WSL\wsl.exe'
    if (-not (Test-Path -LiteralPath $wslExe)) {
        $cmd = Get-Command 'wsl.exe' -ErrorAction SilentlyContinue
        if ($null -eq $cmd) { return $true }
        $wslExe = $cmd.Source
    }
    try {
        # Probe 'wsl -l -v' (queries live distros/VHDX state in wslservice, unlike '--status' which only reads registry)
        $p = Start-Process -FilePath $wslExe -ArgumentList @('-l', '-v') -NoNewWindow -PassThru -RedirectStandardOutput "$env:TEMP\ailab_wsl_probe_o.txt" -RedirectStandardError "$env:TEMP\ailab_wsl_probe_e.txt"
        if (-not $p.WaitForExit($TimeoutMs)) {
            Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue
            return $false
        }
        # Also detect stale hung wsl.exe mount processes left behind by a wedged Docker VHDX mount
        $cutoff = (Get-Date).AddSeconds(-45)
        $staleWsl = Get-Process -Name 'wsl' -ErrorAction SilentlyContinue | Where-Object { $_.StartTime -and $_.StartTime -lt $cutoff }
        if ($null -ne $staleWsl) {
            $dockerExe = 'C:\Program Files\Docker\Docker\resources\bin\docker.exe'
            if (Test-Path -LiteralPath $dockerExe) {
                $dp = Start-Process -FilePath $dockerExe -ArgumentList @('info') -NoNewWindow -PassThru -RedirectStandardOutput "$env:TEMP\ailab_dinfo_o.txt" -RedirectStandardError "$env:TEMP\ailab_dinfo_e.txt"
                if (-not $dp.WaitForExit(4000) -or $dp.ExitCode -ne 0) {
                    if (-not $dp.HasExited) { Stop-Process -Id $dp.Id -Force -ErrorAction SilentlyContinue }
                    return $false
                }
            }
        }
        return $true
    } catch {
        return $false
    }
}

function Repair-WedgedWslService {
    $resetScript = 'D:\ai-lab\stack\reset-wsl-service.ps1'
    $principal = New-Object System.Security.Principal.WindowsPrincipal([System.Security.Principal.WindowsIdentity]::GetCurrent())
    $isAdmin = $principal.IsInRole([System.Security.Principal.WindowsBuiltInRole]::Administrator)
    Write-Host "[RECOVERY] WSL2/VHDX lock detected; running $resetScript (IsAdmin=$isAdmin)..." -ForegroundColor Yellow
    try {
        if ($isAdmin) {
            & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $resetScript
            $rc = $LASTEXITCODE
        } else {
            $p = Start-Process -FilePath 'powershell.exe' -Verb RunAs -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $resetScript) -Wait -PassThru
            $rc = if ($null -ne $p) { $p.ExitCode } else { 1 }
        }
        if ($rc -eq 0) {
            Start-Sleep -Seconds 2
            if (Test-WslResponsive -TimeoutMs 10000) {
                Write-Host "           [OK] WSLService & vmcompute reset and responsive." -ForegroundColor Green
                return
            }
        }
    } catch {
        Write-Host "           [ERROR] Could not reset WSLService: $($_.Exception.Message)" -ForegroundColor Red
    }
    throw "WSLService is unresponsive. Please approve the UAC prompt (or run elevated: powershell -ExecutionPolicy Bypass -File $resetScript)."
}

function Test-TcpPortLocal {
    param([int]$Port, [int]$TimeoutMs = 250)
    $client = New-Object System.Net.Sockets.TcpClient
    try {
        $iar = $client.BeginConnect('127.0.0.1', $Port, $null, $null)
        $ok = $iar.AsyncWaitHandle.WaitOne($TimeoutMs, $false)
        if ($ok -and $client.Connected) {
            $client.EndConnect($iar)
            return $true
        }
        return $false
    } catch {
        return $false
    } finally {
        $client.Close()
    }
}

function Get-BasaltHealthJson {
    try {
        $req = [System.Net.HttpWebRequest]::Create('http://127.0.0.1:8080/health')
        $req.Proxy = $null
        $req.Timeout = 2500
        $req.ReadWriteTimeout = 2500
        try {
            $resp = $req.GetResponse()
        } catch [System.Net.WebException] {
            $resp = $_.Exception.Response
        }
        if ($null -eq $resp) {
            return $null
        }
        $stream = $resp.GetResponseStream()
        $reader = New-Object System.IO.StreamReader($stream, [System.Text.Encoding]::UTF8)
        $body = $reader.ReadToEnd()
        $reader.Close()
        $resp.Close()
        if ([string]::IsNullOrWhiteSpace($body)) {
            return $null
        }
        return ($body | ConvertFrom-Json)
    } catch {
        return $null
    }
}

Write-Host "[0/3] Checking WSL2 service responsiveness..." -ForegroundColor Cyan
if (-not (Test-WslResponsive -TimeoutMs 8000)) {
    Repair-WedgedWslService
} else {
    Write-Host "      [OK] WSL2 service is responsive." -ForegroundColor Green
}

Write-Host ""
Write-Host "[1/3] Starting Daily Multi-PC Docker Stack FIRST (Postgres/pgvector + LiteLLM + SearXNG + Open WebUI)..." -ForegroundColor Cyan
& $StackScript daily

Write-Host ""
Write-Host "[2/3] Starting Native Windows Basalt Engine (Qwen4-35B-A3B STQ-16GB on :8080)..." -ForegroundColor Cyan

$alreadyLoaded = $false
if (Test-TcpPortLocal -Port 8080 -TimeoutMs 250) {
    $h = Get-BasaltHealthJson
    if ($null -ne $h -and $h.loaded -eq $true) {
        Write-Host "      [OK] Basalt is already ONLINE and loaded (model=$($h.model), max_context=$($h.max_context))." -ForegroundColor Green
        $alreadyLoaded = $true
    }
}

if (-not $alreadyLoaded) {
    $extraFlag = ' --resident-budget-gib 3'
    try {
        $os = Get-CimInstance Win32_OperatingSystem -ErrorAction SilentlyContinue
        if ($null -ne $os) {
            $commitLimitGiB = [math]::Round($os.TotalVirtualMemorySize / 1MB, 1)
            if ($commitLimitGiB -lt 48.0) {
                Write-Host "      [WARN] Windows Commit Limit is ${commitLimitGiB} GiB (<48 GiB); applying '--max-running 2 --resident-budget-gib 3'." -ForegroundColor Yellow
                $extraFlag = ' --resident-budget-gib 3 --max-running 2'
            } else {
                Write-Host "      [OK] Windows Commit Limit is ${commitLimitGiB} GiB; using 4-slot STQ-16GB with '--resident-budget-gib 3' (0 SSD spill, ~14 GiB RAM free)." -ForegroundColor Green
            }
        }
    } catch {
    }

    $psCmd = "powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Minimized -File `"$BasaltScript`" -NoOpen$extraFlag"
    $spawned = $false
    try {
        $startup = New-CimInstance -ClientOnly -ClassName Win32_ProcessStartup -Property @{ ShowWindow = [uint16]7 }
        $wmi = Invoke-CimMethod -ClassName Win32_Process -MethodName Create -Arguments @{
            CommandLine               = $psCmd
            CurrentDirectory          = 'D:\ai-lab\basalt'
            ProcessStartupInformation = $startup
        } -ErrorAction Stop
        if ($null -ne $wmi -and $wmi.ReturnValue -eq 0) {
            Write-Host "      [SPAWN] Started Basalt in background minimized session (PID $($wmi.ProcessId))." -ForegroundColor Cyan
            $spawned = $true
        }
    } catch {
        $spawned = $false
    }

    if (-not $spawned) {
        $argList = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $BasaltScript, '-NoOpen', '--resident-budget-gib', '3')
        if ($extraFlag -match '--max-running\s+2') {
            $argList += @('--max-running', '2')
        }
        $p = Start-Process -FilePath 'powershell.exe' -ArgumentList $argList -WorkingDirectory 'D:\ai-lab\basalt' -WindowStyle Minimized -PassThru
        Write-Host "      [SPAWN] Started Basalt in minimized window (PID $($p.Id))." -ForegroundColor Cyan
    }

    $maxWaitSec = 120
    $elapsed = 0
    $loadedOk = $false
    while ($elapsed -lt $maxWaitSec) {
        Start-Sleep -Seconds 2
        $elapsed += 2
        $h = Get-BasaltHealthJson
        if ($null -ne $h) {
            if ($h.loaded -eq $true) {
                Write-Host "      [READY] Basalt loaded in ${elapsed}s (model=$($h.model), ctx=$($h.max_context), vision=$($h.images))." -ForegroundColor Green
                $loadedOk = $true
                break
            }
            $pct = if ($null -ne $h.percent) { "$($h.percent)%" } else { 'initializing' }
            Write-Host "      ... loading Basalt weights into RTX 5060 Ti (${elapsed}s, ${pct})" -ForegroundColor DarkGray
        } else {
            Write-Host "      ... waiting for Basalt HTTP server (${elapsed}s)" -ForegroundColor DarkGray
        }
    }

    if (-not $loadedOk) {
        throw "Basalt did not reach 'loaded: true' on http://127.0.0.1:8080/health within ${maxWaitSec}s."
    }
}

Write-Host ""
Write-Host "[3/3] Final Combined Status (All 5 Multi-PC Endpoints):" -ForegroundColor Cyan
& $StackScript status
