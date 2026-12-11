# =============================================================================
# AI-Lab Modular Stack Control CLI (D:\ai-lab\stack\stack.ps1)
# Compatible with Windows PowerShell 5.1 (ASCII clean, UTF-8 without BOM)
#
# Usage:
#   .\stack.ps1 daily              # Launch core + research (LiteLLM, pgvector, Open WebUI, SearXNG)
#   .\stack.ps1 api-only           # Down containers + wsl --shutdown (100% RAM for Basalt NVFP4)
#   .\stack.ps1 dev                # Launch core + phoenix + n8n (HK AI Engineer / LLMOps dev)
#   .\stack.ps1 full               # Launch all 4 profiles (core + research + phoenix + n8n)
#   .\stack.ps1 stop               # Down all containers + wsl --shutdown
#   .\stack.ps1 new-key <Name>     # Mint a per-computer / friend virtual API key via LiteLLM
#   .\stack.ps1 status             # Show Tailscale IP, VRAM/RAM, health, & copy-paste client cards
#   .\stack.ps1 metrics [Count]    # Show Open WebUI chat speed (tok/s), TTFT, token, & 128K context stats
#   .\stack.ps1 logs [Service]     # Tail logs for all running containers (or one service)
# =============================================================================

[CmdletBinding()]
param(
    [Parameter(Position = 0)]
    [ValidateSet('daily', 'api-only', 'dev', 'full', 'stop', 'new-key', 'status', 'metrics', 'logs', 'help')]
    [string]$Command = 'status',

    [Parameter(Position = 1)]
    [string]$Name = ''
)

$ErrorActionPreference = 'Stop'

$StackDir       = 'D:\ai-lab\stack'
$EnvFile        = Join-Path $StackDir '.env'
$ComposeFile    = Join-Path $StackDir 'docker-compose.yml'
$BasaltDir      = 'D:\ai-lab\basalt'
$BasaltKeyFile  = Join-Path $BasaltDir '.basalt_api_key'
$AllProfileArgs = @('--profile', 'core', '--profile', 'research', '--profile', 'phoenix', '--profile', 'n8n')

function Ensure-StackDirs {
    $required = @(
        (Join-Path $StackDir 'searxng'),
        (Join-Path $StackDir 'data\postgres'),
        (Join-Path $StackDir 'data\searxng-cache'),
        (Join-Path $StackDir 'data\open-webui'),
        (Join-Path $StackDir 'data\open-webui\telemetry'),
        (Join-Path $StackDir 'data\phoenix'),
        (Join-Path $StackDir 'data\n8n')
    )
    foreach ($dir in $required) {
        if (-not (Test-Path -LiteralPath $dir)) {
            New-Item -ItemType Directory -Path $dir -Force | Out-Null
        }
    }
}

function Read-DotEnv {
    param([string]$Path)
    $map = @{}
    if (-not (Test-Path -LiteralPath $Path)) {
        return $map
    }
    $lines = [System.IO.File]::ReadAllLines($Path, [System.Text.Encoding]::UTF8)
    foreach ($line in $lines) {
        $trimmed = $line.Trim()
        if ($trimmed.Length -eq 0 -or $trimmed.StartsWith('#')) {
            continue
        }
        $idx = $trimmed.IndexOf('=')
        if ($idx -gt 0) {
            $k = $trimmed.Substring(0, $idx).Trim()
            $v = $trimmed.Substring($idx + 1).Trim()
            if (($v.StartsWith('"') -and $v.EndsWith('"')) -or ($v.StartsWith("'") -and $v.EndsWith("'"))) {
                if ($v.Length -ge 2) {
                    $v = $v.Substring(1, $v.Length - 2)
                }
            }
            $map[$k] = $v
        }
    }
    return $map
}

function Sync-BasaltApiKey {
    if (-not (Test-Path -LiteralPath $EnvFile)) {
        throw "Missing stack .env file at $EnvFile"
    }
    if (-not (Test-Path -LiteralPath $BasaltKeyFile)) {
        Write-Host "[WARN] Basalt key file not found at $BasaltKeyFile; keeping existing BASALT_API_KEY in .env." -ForegroundColor Yellow
        return $false
    }

    $basaltKey = [System.IO.File]::ReadAllText($BasaltKeyFile, [System.Text.Encoding]::UTF8).Trim()
    if ([string]::IsNullOrWhiteSpace($basaltKey)) {
        Write-Host "[WARN] $BasaltKeyFile is empty; keeping existing BASALT_API_KEY in .env." -ForegroundColor Yellow
        return $false
    }

    $rawText = [System.IO.File]::ReadAllText($EnvFile, [System.Text.Encoding]::UTF8)
    $normalized = $rawText.Replace("`r`n", "`n").Replace("`r", "`n")
    $lines = $normalized.Split("`n")

    $found = $false
    $changed = $false
    for ($i = 0; $i -lt $lines.Count; $i++) {
        if ($lines[$i] -match '^\s*BASALT_API_KEY\s*=(.*)$') {
            $found = $true
            $currentVal = $Matches[1].Trim()
            if ($currentVal -ne $basaltKey) {
                $lines[$i] = "BASALT_API_KEY=$basaltKey"
                $changed = $true
            }
            break
        }
    }

    if (-not $found) {
        $lines = @("BASALT_API_KEY=$basaltKey") + $lines
        $changed = $true
    }

    if ($changed) {
        $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
        $outText = [string]::Join("`n", $lines)
        if (-not $outText.EndsWith("`n")) {
            $outText += "`n"
        }
        [System.IO.File]::WriteAllText($EnvFile, $outText, $utf8NoBom)
        Write-Host "[SYNC] Updated BASALT_API_KEY in .env from $BasaltKeyFile" -ForegroundColor Green
    } else {
        Write-Host "[SYNC] BASALT_API_KEY in .env matches $BasaltKeyFile" -ForegroundColor DarkGray
    }
    return $true
}

function Resolve-DockerBin {
    $cmd = Get-Command 'docker' -ErrorAction SilentlyContinue
    if ($null -ne $cmd) {
        return $cmd.Source
    }
    $defaultDockerBin = 'C:\Program Files\Docker\Docker\resources\bin'
    $dockerExe = Join-Path $defaultDockerBin 'docker.exe'
    if (Test-Path -LiteralPath $dockerExe) {
        $env:PATH = "$defaultDockerBin;$env:PATH"
        return $dockerExe
    }
    return $null
}

function Test-DockerDaemonRunning {
    $dockerExe = Resolve-DockerBin
    if ($null -eq $dockerExe) {
        return $false
    }
    try {
        $p = Start-Process -FilePath $dockerExe -ArgumentList @('version', '--format', '{{.Server.Version}}') -NoNewWindow -PassThru -RedirectStandardOutput "$env:TEMP\ailab_dv_out.txt" -RedirectStandardError "$env:TEMP\ailab_dv_err.txt"
        if ($p.WaitForExit(4000)) {
            return ($p.ExitCode -eq 0)
        }
        Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue
        return $false
    } catch {
        return $false
    }
}

function Ensure-DockerReady {
    $dockerExe = Resolve-DockerBin
    if ($null -eq $dockerExe) {
        Write-Host "[ERROR] Docker CLI is not installed yet." -ForegroundColor Red
        Write-Host "        1. Run elevated: D:\ai-lab\setup-admin-prereqs.ps1 (and reboot if prompted)" -ForegroundColor Yellow
        Write-Host "        2. Run elevated: D:\ai-lab\install-docker-d.ps1" -ForegroundColor Yellow
        exit 1
    }

    if (Test-DockerDaemonRunning) {
        return
    }

    $desktopExe = 'C:\Program Files\Docker\Docker\Docker Desktop.exe'
    if (Test-Path -LiteralPath $desktopExe) {
        Write-Host "[DOCKER] Starting Docker Desktop (data root on D:\ai-lab\docker-data)..." -ForegroundColor Cyan
        $spawnedViaWmi = $false
        try {
            $wmiRes = Invoke-CimMethod -ClassName Win32_Process -MethodName Create -Arguments @{ CommandLine = ('"' + $desktopExe + '"') } -ErrorAction Stop
            if ($null -ne $wmiRes -and $wmiRes.ReturnValue -eq 0) {
                $spawnedViaWmi = $true
            }
        } catch {
            $spawnedViaWmi = $false
        }
        if (-not $spawnedViaWmi) {
            Start-Process -FilePath $desktopExe | Out-Null
        }
        $maxWaitSec = 90
        $elapsed = 0
        while ($elapsed -lt $maxWaitSec) {
            Start-Sleep -Seconds 3
            $elapsed += 3
            if (Test-DockerDaemonRunning) {
                Write-Host "[DOCKER] Docker Engine is ready (${elapsed}s)." -ForegroundColor Green
                return
            }
            Write-Host "         Waiting for Docker Engine... (${elapsed}s / ${maxWaitSec}s)" -ForegroundColor DarkGray
        }
    }

    Write-Host "[ERROR] Docker daemon is not responding. Ensure WSL2 and Docker Desktop are started." -ForegroundColor Red
    exit 1
}

function Invoke-Compose {
    param([string[]]$ComposeArgs)
    $dockerExe = Resolve-DockerBin
    if ($null -eq $dockerExe) {
        throw "Docker CLI not found."
    }
    $baseArgs = @('compose', '-f', $ComposeFile, '--env-file', $EnvFile) + $ComposeArgs
    & $dockerExe @baseArgs
    if ($LASTEXITCODE -ne 0) {
        throw "docker compose exited with code $LASTEXITCODE"
    }
}

function Stop-WslCleanly {
    $wslCmd = Get-Command 'wsl.exe' -ErrorAction SilentlyContinue
    if ($null -eq $wslCmd) {
        return
    }
    try {
        $p = Start-Process -FilePath $wslCmd.Source -ArgumentList @('--shutdown') -NoNewWindow -PassThru -RedirectStandardOutput "$env:TEMP\ailab_wsl_out.txt" -RedirectStandardError "$env:TEMP\ailab_wsl_err.txt"
        if ($p.WaitForExit(10000)) {
            Write-Host "[WSL] Executed 'wsl --shutdown' to release WSL2 VM RAM back to Windows." -ForegroundColor Green
        } else {
            Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue
            Write-Host "[WARN] 'wsl --shutdown' timed out after 10s (WSLService may need elevated restart)." -ForegroundColor Yellow
        }
    } catch {
    }
}

function Test-TcpPortFast {
    param(
        [string]$TargetHost = '127.0.0.1',
        [int]$Port,
        [int]$TimeoutMs = 200
    )
    $client = New-Object System.Net.Sockets.TcpClient
    try {
        $iar = $client.BeginConnect($TargetHost, $Port, $null, $null)
        $wait = $iar.AsyncWaitHandle.WaitOne($TimeoutMs, $false)
        if ($wait -and $client.Connected) {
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

function Get-TailscaleIPv4 {
    try {
        foreach ($nic in [System.Net.NetworkInformation.NetworkInterface]::GetAllNetworkInterfaces()) {
            if ($nic.OperationalStatus -ne [System.Net.NetworkInformation.OperationalStatus]::Up) {
                continue
            }
            foreach ($ua in $nic.GetIPProperties().UnicastAddresses) {
                $ipStr = $ua.Address.IPAddressToString
                if ($ipStr -match '^100\.(6[4-9]|[7-9]\d|1[01]\d|12[0-7])\.\d+\.\d+$') {
                    return $ipStr
                }
            }
        }
    } catch {
    }

    $tsExe = 'C:\Program Files\Tailscale\tailscale.exe'
    if (Test-Path -LiteralPath $tsExe) {
        $prevPref = $ErrorActionPreference
        $ErrorActionPreference = 'Continue'
        $out = & $tsExe ip -4 2>$null
        $code = $LASTEXITCODE
        $ErrorActionPreference = $prevPref
        if ($code -eq 0 -and $null -ne $out) {
            foreach ($line in @($out)) {
                $cand = ([string]$line).Trim()
                if ($cand -match '^100\.\d+\.\d+\.\d+$') {
                    return $cand
                }
            }
        }
    }
    return $null
}

function Get-LanIPv4 {
    try {
        $ips = Get-NetIPAddress -AddressFamily IPv4 -ErrorAction SilentlyContinue |
            Where-Object {
                $_.IPAddress -notlike '127.*' -and
                $_.IPAddress -notlike '169.254.*' -and
                $_.IPAddress -notlike '100.*' -and
                $_.InterfaceAlias -notmatch 'WSL|vEthernet|Docker|Loopback'
            }
        if ($ips) {
            return ($ips | Select-Object -First 1).IPAddress
        }
    } catch {
    }
    return '127.0.0.1'
}

function Get-ProxyBindStatus {
    param([int]$Port = 7897)
    try {
        $listeners = Get-NetTCPConnection -LocalPort $Port -State Listen -ErrorAction SilentlyContinue
        if (-not $listeners) {
            return 'OFF (not listening)'
        }
        $addrs = @($listeners | Select-Object -ExpandProperty LocalAddress)
        if ($addrs -contains '0.0.0.0' -or $addrs -contains '::') {
            return "ON (0.0.0.0:$Port - Allow LAN enabled, Docker reachable)"
        }
        return "ON (127.0.0.1:$Port ONLY - enable Clash 'Allow LAN' before using CONTAINER_HTTP_PROXY)"
    } catch {
        return 'UNKNOWN'
    }
}

function Show-RamAndBasaltGuidance {
    param([string]$Mode)
    $basaltUp = Test-TcpPortFast -TargetHost '127.0.0.1' -Port 8080 -TimeoutMs 250
    Write-Host ""
    Write-Host "[32GB RAM GUARD] Running Docker mode '$Mode' alongside Basalt:" -ForegroundColor Cyan
    Write-Host "  -> Recommended Basalt launcher : D:\ai-lab\basalt\start-stq16g.ps1 (~185 tok/s, 1.8 GiB RAM experts)" -ForegroundColor Green
    Write-Host "  -> Avoid pairing start-nvfp4.ps1 with Docker on 32GB RAM (save NVFP4 for '.\stack.ps1 api-only')." -ForegroundColor Yellow
    if (-not $basaltUp) {
        Write-Host "  -> Notice: Basalt (:8080) is not running yet. Start it in another terminal:" -ForegroundColor Yellow
        Write-Host "     powershell -ExecutionPolicy Bypass -File D:\ai-lab\basalt\start-stq16g.ps1" -ForegroundColor White
    }
    Write-Host ""
}

function Mask-Secret {
    param([string]$Value)
    if ([string]::IsNullOrEmpty($Value)) {
        return '<NOT_SET>'
    }
    if ($Value.Length -le 12) {
        return '********'
    }
    return ($Value.Substring(0, 10) + '...' + $Value.Substring($Value.Length - 4))
}

function Show-Status {
    $envMap = Read-DotEnv -Path $EnvFile
    $masterKey = $envMap['LITELLM_MASTER_KEY']
    $envBasaltKey = $envMap['BASALT_API_KEY']

    $fileBasaltKey = ''
    if (Test-Path -LiteralPath $BasaltKeyFile) {
        $fileBasaltKey = [System.IO.File]::ReadAllText($BasaltKeyFile, [System.Text.Encoding]::UTF8).Trim()
    }
    $keySyncState = 'MISSING (.basalt_api_key not found)'
    if ($fileBasaltKey.Length -gt 0) {
        if ($envBasaltKey -eq $fileBasaltKey) {
            $keySyncState = 'IN SYNC (' + (Mask-Secret $fileBasaltKey) + ')'
        } else {
            $keySyncState = 'DRIFT DETECTED (auto-synced on next stack launch)'
        }
    }

    $tsIp = Get-TailscaleIPv4
    $lanIp = Get-LanIPv4
    $shareHost = if ($null -ne $tsIp) { $tsIp } else { '<TAILSCALE_IP>' }

    Write-Host "=============================================================================" -ForegroundColor Cyan
    Write-Host " AI-LAB PHASE 3 MULTI-PC STACK STATUS (D:\ai-lab\stack)" -ForegroundColor Cyan
    Write-Host "=============================================================================" -ForegroundColor Cyan

    # --- Network & Keys ---
    $tsLabel = if ($null -ne $tsIp) { "$tsIp (Tailscale Mesh Active)" } else { "Not connected yet (install/login Tailscale)" }
    Write-Host ("  Tailscale IPv4   : " + $tsLabel)
    Write-Host ("  Local LAN IPv4   : " + $lanIp)
    Write-Host ("  Host Proxy :7897 : " + (Get-ProxyBindStatus -Port 7897))
    Write-Host ("  Basalt Key Sync  : " + $keySyncState)
    Write-Host ("  LiteLLM Master   : " + (Mask-Secret $masterKey) + " (full key in D:\ai-lab\stack\.env)")

    # --- Hardware Telemetry (RAM / Commit / GPU VRAM) ---
    try {
        $os = Get-CimInstance Win32_OperatingSystem -ErrorAction SilentlyContinue
        if ($null -ne $os) {
            $totalRamGiB = [math]::Round($os.TotalVisibleMemorySize / 1MB, 2)
            $freeRamGiB  = [math]::Round($os.FreePhysicalMemory / 1MB, 2)
            $usedRamGiB  = [math]::Round($totalRamGiB - $freeRamGiB, 2)
            $commitLimit = [math]::Round($os.TotalVirtualMemorySize / 1MB, 2)
            $commitFree  = [math]::Round($os.FreeVirtualMemory / 1MB, 2)
            $commitUsed  = [math]::Round($commitLimit - $commitFree, 2)
            Write-Host ("  System RAM       : ${usedRamGiB} / ${totalRamGiB} GiB used (${freeRamGiB} GiB free)")
            Write-Host ("  Windows Commit   : ${commitUsed} / ${commitLimit} GiB committed")
        }
    } catch {
    }

    $nvSmi = Get-Command 'nvidia-smi.exe' -ErrorAction SilentlyContinue
    if ($null -ne $nvSmi) {
        $prevPref = $ErrorActionPreference
        $ErrorActionPreference = 'Continue'
        $gpuLine = & $nvSmi.Source --query-gpu=name,memory.used,memory.total,utilization.gpu --format=csv,noheader,nounits 2>$null
        $ErrorActionPreference = $prevPref
        if ($LASTEXITCODE -eq 0 -and -not [string]::IsNullOrWhiteSpace($gpuLine)) {
            $parts = ([string]$gpuLine).Split(',')
            if ($parts.Count -ge 4) {
                $gName = $parts[0].Trim()
                $gUsed = $parts[1].Trim()
                $gTot  = $parts[2].Trim()
                $gUtil = $parts[3].Trim()
                Write-Host ("  GPU VRAM         : ${gName} -> ${gUsed} / ${gTot} MiB (${gUtil}% util)")
            }
        }
    }

    # --- Live Service Health ---
    Write-Host "-----------------------------------------------------------------------------" -ForegroundColor DarkGray
    Write-Host "  LIVE ENDPOINT HEALTH:" -ForegroundColor White
    $services = @(
        @{ Label = 'Basalt Engine (:8080)       '; Port = 8080; Scope = '0.0.0.0 (LAN/Tailscale/Docker)' },
        @{ Label = 'LiteLLM Gateway (:4000)     '; Port = 4000; Scope = '0.0.0.0 (LAN/Tailscale/Local)' },
        @{ Label = 'Open WebUI (:3000)          '; Port = 3000; Scope = '0.0.0.0 (LAN/Tailscale/Local)' },
        @{ Label = 'SearXNG JSON/Web (:8888)    '; Port = 8888; Scope = '127.0.0.1 (Local + Open WebUI)' },
        @{ Label = 'Postgres + pgvector (:5432) '; Port = 5432; Scope = '127.0.0.1 (litellm + rag_dev)' },
        @{ Label = 'Arize Phoenix (:6006)       '; Port = 6006; Scope = '0.0.0.0 (Traces UI + :4317 OTLP)' },
        @{ Label = 'n8n Automation (:5678)      '; Port = 5678; Scope = '0.0.0.0 (Workflows, Asia/HK)' }
    )
    foreach ($svc in $services) {
        $up = Test-TcpPortFast -TargetHost '127.0.0.1' -Port $svc.Port -TimeoutMs 200
        $badge = if ($up) { '[ONLINE] ' } else { '[OFFLINE]' }
        $color = if ($up) { 'Green' } else { 'DarkGray' }
        Write-Host ("    " + $badge + " " + $svc.Label + " -> " + $svc.Scope) -ForegroundColor $color
    }

    if (Test-DockerDaemonRunning) {
        Write-Host "-----------------------------------------------------------------------------" -ForegroundColor DarkGray
        Write-Host "  DOCKER CONTAINERS:" -ForegroundColor White
        $dockerExe = Resolve-DockerBin
        & $dockerExe compose -f $ComposeFile --env-file $EnvFile @AllProfileArgs ps
    }

    # --- Copy-Paste Multi-PC Connection Cards ---
    $displayKey = if (-not [string]::IsNullOrEmpty($masterKey)) { $masterKey } else { '<LITELLM_MASTER_KEY>' }
    $displayBasaltKey = if (-not [string]::IsNullOrEmpty($fileBasaltKey)) { $fileBasaltKey } elseif (-not [string]::IsNullOrEmpty($envBasaltKey)) { $envBasaltKey } else { '<BASALT_API_KEY>' }

    Write-Host "=============================================================================" -ForegroundColor Cyan
    Write-Host " COPY-PASTE MULTI-PC CONNECTION CARDS (Mint friend keys: .\stack.ps1 new-key <Name>)" -ForegroundColor Cyan
    Write-Host "=============================================================================" -ForegroundColor Cyan

    Write-Host ""
    Write-Host "  [1] Browser Workspace (Open WebUI + CNKI/OpenAlex/ArXiv Search + Bilingual PDF RAG)" -ForegroundColor Yellow
    Write-Host "      Local Host URL   : http://localhost:3000"
    Write-Host "      Tailscale / Remote: http://${shareHost}:3000"
    Write-Host "      LiteLLM Admin UI : http://${shareHost}:4000/ui  (Login key: $displayKey)"

    Write-Host ""
    Write-Host "  [2] Cursor / Claude Code / Continue / OpenAI SDK (Coding & Tool Calling)" -ForegroundColor Yellow
    Write-Host "      OpenAI Base URL  : http://${shareHost}:4000/v1"
    Write-Host "      API Key          : <use '.\stack.ps1 new-key laptop' or master: $displayKey>"
    Write-Host "      Model (Reasoning): qwen4-35b-a3b"
    Write-Host "      Model (Instant)  : qwen4-fast"
    Write-Host "      Api-Only Direct  : http://${shareHost}:8080/v1  (Basalt key: $displayBasaltKey)"

    Write-Host ""
    Write-Host "  [3] Cherry Studio / Chatbox (Multi-PC Desktop Chat + Screenshot Vision)" -ForegroundColor Yellow
    Write-Host "      Provider Type    : OpenAI Compatible"
    Write-Host "      API Host / URL   : http://${shareHost}:4000/v1   (Note: in Cherry Studio if '/v1' auto-appends, use http://${shareHost}:4000)"
    Write-Host "      API Key          : <virtual key or $displayKey>"
    Write-Host "      Models           : qwen4-35b-a3b (Enable Vision + Tools), qwen4-fast"

    Write-Host ""
    Write-Host "  [4] Zotero 7 / Zotero 8 + Jasminum + PapersGPT / Zotero AI Reader" -ForegroundColor Yellow
    Write-Host "      API Endpoint     : http://${shareHost}:4000/v1"
    Write-Host "      chat/completions : http://${shareHost}:4000/v1/chat/completions"
    Write-Host "      API Key          : <virtual key or $displayKey>"
    Write-Host "      Model Name       : qwen4-35b-a3b  (Vision passthrough enabled for PDF page-1 metadata!)"

    Write-Host ""
    Write-Host "  [5] HK AI Engineer / LLMOps Portfolio Dev (Local Host)" -ForegroundColor Yellow
    Write-Host "      pgvector DB URL  : postgresql://ailab:<POSTGRES_PASSWORD>@127.0.0.1:5432/rag_dev"
    Write-Host "      Arize Phoenix UI : http://${shareHost}:6006  (OTLP HTTP: http://127.0.0.1:6006/v1/traces | gRPC: 127.0.0.1:4317)"
    Write-Host "      n8n Workflows    : http://${shareHost}:5678"
    $metricsPath = Join-Path $StackDir 'data\open-webui\telemetry\chat_metrics.jsonl'
    if (Test-Path -LiteralPath $metricsPath) {
        $mLines = @([System.IO.File]::ReadAllLines($metricsPath, [System.Text.Encoding]::UTF8) | Where-Object { $_.Trim().Length -gt 0 })
        if ($mLines.Count -gt 0) {
            try {
                $lastRec = $mLines[$mLines.Count - 1] | ConvertFrom-Json
                Write-Host "      WebUI Telemetry  : $($mLines.Count) turns recorded (last: $($lastRec.decode_tok_s) tok/s, TTFT $($lastRec.ttft_ms)ms, ctx $($lastRec.total_tokens)/$($lastRec.context_limit) -> run '.\stack.ps1 metrics')" -ForegroundColor Green
            } catch {
            }
        }
    }
    Write-Host "=============================================================================" -ForegroundColor Cyan
}

function Ensure-WebuiTelemetryInstalled {
    $installer = Join-Path $StackDir 'install-webui-telemetry.ps1'
    $webuiDb   = Join-Path $StackDir 'data\open-webui\webui.db'
    if ((Test-Path -LiteralPath $installer) -and (Test-Path -LiteralPath $webuiDb)) {
        try {
            & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $installer | Out-Null
        } catch {
        }
    }
}

function Show-Metrics {
    param([string]$TailArg)
    $limit = 15
    if (-not [string]::IsNullOrWhiteSpace($TailArg)) {
        $parsed = 0
        if ([int]::TryParse($TailArg, [ref]$parsed) -and $parsed -gt 0) {
            $limit = $parsed
        }
    }
    $metricsFile = Join-Path $StackDir 'data\open-webui\telemetry\chat_metrics.jsonl'
    Write-Host "=============================================================================" -ForegroundColor Cyan
    Write-Host " AI-LAB OPEN WEBUI CHAT TELEMETRY ($metricsFile)" -ForegroundColor Cyan
    Write-Host "=============================================================================" -ForegroundColor Cyan
    if (-not (Test-Path -LiteralPath $metricsFile)) {
        Write-Host "  No recorded turns yet. Send a chat message in Open WebUI (http://localhost:3000) first!" -ForegroundColor Yellow
        return
    }
    $rawLines = @([System.IO.File]::ReadAllLines($metricsFile, [System.Text.Encoding]::UTF8) | Where-Object { $_.Trim().Length -gt 0 })
    if ($rawLines.Count -eq 0) {
        Write-Host "  Metrics file exists but has 0 entries yet." -ForegroundColor Yellow
        return
    }

    $records = New-Object System.Collections.Generic.List[object]
    foreach ($ln in $rawLines) {
        try {
            $records.Add(($ln | ConvertFrom-Json))
        } catch {
        }
    }
    if ($records.Count -eq 0) {
        Write-Host "  No valid JSONL records parsed." -ForegroundColor Yellow
        return
    }

    $sumTps = 0.0; $maxTps = 0.0; $sumTtft = 0.0; $sumPrompt = 0; $sumComp = 0; $sumReason = 0; $maxCtxPct = 0.0
    foreach ($r in $records) {
        $tps = [double]$r.decode_tok_s
        $ttft = [double]$r.ttft_ms
        $sumTps += $tps
        if ($tps -gt $maxTps) { $maxTps = $tps }
        $sumTtft += $ttft
        $sumPrompt += [int]$r.prompt_tokens
        $sumComp += [int]$r.completion_tokens
        $sumReason += [int]$r.reasoning_tokens
        $cp = [double]$r.context_pct
        if ($cp -gt $maxCtxPct) { $maxCtxPct = $cp }
    }
    $avgTps  = [math]::Round($sumTps / $records.Count, 1)
    $peakTps = [math]::Round($maxTps, 1)
    $avgTtft = [math]::Round($sumTtft / $records.Count, 1)
    $peakPct = [math]::Round($maxCtxPct, 2)

    Write-Host "  Total Recorded Turns : $($records.Count)"
    Write-Host "  Decode Speed (tok/s) : Avg ${avgTps} tok/s | Peak ${peakTps} tok/s" -ForegroundColor Green
    Write-Host "  First-Token (TTFT)   : Avg ${avgTtft} ms"
    Write-Host "  Cumulative Tokens    : Prompt ${sumPrompt} | Completion ${sumComp} (Reasoning ${sumReason})"
    Write-Host "  Peak 128K Context    : ${peakPct}% of 131,072 tokens"
    Write-Host "-----------------------------------------------------------------------------" -ForegroundColor DarkGray
    Write-Host ("  Latest " + [math]::Min($limit, $records.Count) + " Turns:") -ForegroundColor White

    $slice = $records | Select-Object -Last $limit
    foreach ($r in $slice) {
        $tsShort = ([string]$r.timestamp)
        if ($tsShort.Length -ge 19) { $tsShort = $tsShort.Substring(0, 19).Replace('T', ' ') }
        $line = [string]::Format(
            "  [{0}] {1,-14} | {2,6:F1} tok/s | TTFT {3,6:F0}ms | In {4} (Cache {5}) + Out {6} (Think {7}) | Ctx {8}/{9} ({10:F2}%)",
            $tsShort,
            $r.model,
            [double]$r.decode_tok_s,
            [double]$r.ttft_ms,
            $r.prompt_tokens,
            $r.cached_tokens,
            $r.completion_tokens,
            $r.reasoning_tokens,
            $r.total_tokens,
            $r.context_limit,
            [double]$r.context_pct
        )
        Write-Host $line
    }
    Write-Host "=============================================================================" -ForegroundColor Cyan
}

function New-VirtualKey {
    param([string]$KeyAlias)
    if ([string]::IsNullOrWhiteSpace($KeyAlias)) {
        Write-Host "[ERROR] Please specify a client/friend name, e.g.:" -ForegroundColor Red
        Write-Host "        .\stack.ps1 new-key macbook-pro" -ForegroundColor Yellow
        Write-Host "        .\stack.ps1 new-key lab-partner-alice" -ForegroundColor Yellow
        exit 1
    }

    $envMap = Read-DotEnv -Path $EnvFile
    $masterKey = $envMap['LITELLM_MASTER_KEY']
    if ([string]::IsNullOrWhiteSpace($masterKey)) {
        throw "LITELLM_MASTER_KEY is missing in $EnvFile"
    }

    if (-not (Test-TcpPortFast -TargetHost '127.0.0.1' -Port 4000 -TimeoutMs 400)) {
        Write-Host "[ERROR] LiteLLM Gateway is not listening on 127.0.0.1:4000." -ForegroundColor Red
        Write-Host "        Start the stack first with: .\stack.ps1 daily" -ForegroundColor Yellow
        exit 1
    }

    $payloadObj = @{
        key_alias = $KeyAlias
        models    = @('qwen4-35b-a3b', 'local-qwen4', 'qwen4-fast')
        metadata  = @{
            client     = $KeyAlias
            issued_via = 'stack.ps1'
        }
    }
    $jsonBody = $payloadObj | ConvertTo-Json -Depth 5
    $headers = @{
        'Authorization' = "Bearer $masterKey"
        'Content-Type'  = 'application/json'
    }

    Write-Host "[KEYGEN] Minting virtual API key for '$KeyAlias' via LiteLLM (:4000)..." -ForegroundColor Cyan
    try {
        $resp = Invoke-RestMethod -Method Post -Uri 'http://127.0.0.1:4000/key/generate' -Headers $headers -Body $jsonBody -TimeoutSec 15
    } catch {
        Write-Host "[ERROR] Failed to generate key from LiteLLM: $($_.Exception.Message)" -ForegroundColor Red
        exit 1
    }

    $mintedKey = $resp.key
    $tsIp = Get-TailscaleIPv4
    $shareHost = if ($null -ne $tsIp) { $tsIp } else { '<TAILSCALE_IP>' }

    Write-Host ""
    Write-Host "+---------------------------------------------------------------------------+" -ForegroundColor Green
    Write-Host "| VIRTUAL API KEY CREATED - SHARE THIS CARD WITH '$KeyAlias'" -ForegroundColor Green
    Write-Host "+---------------------------------------------------------------------------+" -ForegroundColor Green
    Write-Host "  Client Alias     : $KeyAlias"
    Write-Host "  Virtual API Key  : $mintedKey" -ForegroundColor Yellow
    Write-Host "  OpenAI Base URL  : http://${shareHost}:4000/v1"
    Write-Host "  Open WebUI URL   : http://${shareHost}:3000"
    Write-Host "  Reasoning Model  : qwen4-35b-a3b  (128K ctx + Vision + Tool Calling)"
    Write-Host "  Instant Model    : qwen4-fast     (Thinking off, instant response)"
    Write-Host "+---------------------------------------------------------------------------+" -ForegroundColor Green
}

function Show-Help {
    Write-Host "AI-Lab Modular Stack CLI (D:\ai-lab\stack\stack.ps1)" -ForegroundColor Cyan
    Write-Host ""
    Write-Host "Commands:"
    Write-Host "  .\stack.ps1 daily            Start core + research (Postgres/pgvector, LiteLLM, SearXNG, Open WebUI)"
    Write-Host "  .\stack.ps1 api-only         Stop containers + 'wsl --shutdown' (100% RAM for Basalt NVFP4)"
    Write-Host "  .\stack.ps1 dev              Start core + phoenix + n8n (LLMOps tracing & workflow dev)"
    Write-Host "  .\stack.ps1 full             Start all 4 profiles (core + research + phoenix + n8n)"
    Write-Host "  .\stack.ps1 stop             Stop all containers + 'wsl --shutdown'"
    Write-Host "  .\stack.ps1 new-key <Name>   Mint a per-device / friend virtual API key via LiteLLM"
    Write-Host "  .\stack.ps1 status           Show hardware telemetry, service health, & copy-paste connection cards"
    Write-Host "  .\stack.ps1 metrics [Count]  Show recorded Open WebUI speed (tok/s), TTFT, token, & 128K context metrics"
    Write-Host "  .\stack.ps1 logs [Service]   Follow container logs (e.g. '.\stack.ps1 logs litellm')"
}

# =============================================================================
# Main Command Dispatch
# =============================================================================
switch ($Command) {
    'daily' {
        Ensure-StackDirs
        $null = Sync-BasaltApiKey
        Show-RamAndBasaltGuidance -Mode 'daily (core + research)'
        Ensure-DockerReady
        Write-Host "[UP] Launching 'core' + 'research' profiles..." -ForegroundColor Cyan
        Invoke-Compose -ComposeArgs @('--profile', 'core', '--profile', 'research', 'up', '-d', '--remove-orphans')
        Ensure-WebuiTelemetryInstalled
        Write-Host ""
        Show-Status
    }
    'dev' {
        Ensure-StackDirs
        $null = Sync-BasaltApiKey
        Show-RamAndBasaltGuidance -Mode 'dev (core + phoenix + n8n)'
        Ensure-DockerReady
        Write-Host "[UP] Launching 'core' + 'phoenix' + 'n8n' profiles..." -ForegroundColor Cyan
        Invoke-Compose -ComposeArgs @('--profile', 'core', '--profile', 'phoenix', '--profile', 'n8n', 'up', '-d', '--remove-orphans')
        Write-Host ""
        Show-Status
    }
    'full' {
        Ensure-StackDirs
        $null = Sync-BasaltApiKey
        Show-RamAndBasaltGuidance -Mode 'full (core + research + phoenix + n8n)'
        Ensure-DockerReady
        Write-Host "[UP] Launching ALL profiles ('core' + 'research' + 'phoenix' + 'n8n')..." -ForegroundColor Cyan
        Invoke-Compose -ComposeArgs ($AllProfileArgs + @('up', '-d', '--remove-orphans'))
        Ensure-WebuiTelemetryInstalled
        Write-Host ""
        Show-Status
    }
    'api-only' {
        Write-Host "[API-ONLY] Shutting down Docker containers and WSL2 to free 100% RAM for Basalt..." -ForegroundColor Cyan
        if (Test-DockerDaemonRunning) {
            Invoke-Compose -ComposeArgs ($AllProfileArgs + @('down', '--remove-orphans'))
        } else {
            Write-Host "[DOCKER] Docker daemon is already stopped." -ForegroundColor DarkGray
        }
        Stop-WslCleanly
        $tsIp = Get-TailscaleIPv4
        $shareHost = if ($null -ne $tsIp) { $tsIp } else { '<TAILSCALE_IP>' }
        Write-Host ""
        Write-Host "[READY] WSL2 RAM reclaimed! You can now run max-precision NVFP4 (or fast STQ-16GB):" -ForegroundColor Green
        Write-Host "  Max quality (api-only) : powershell -ExecutionPolicy Bypass -File D:\ai-lab\basalt\start-nvfp4.ps1" -ForegroundColor Yellow
        Write-Host "  Fast decode (~185 t/s) : powershell -ExecutionPolicy Bypass -File D:\ai-lab\basalt\start-stq16g.ps1" -ForegroundColor White
        Write-Host "  Direct Basalt Endpoint : http://${shareHost}:8080/v1  (Key file: D:\ai-lab\basalt\.basalt_api_key)" -ForegroundColor Cyan
    }
    'stop' {
        Write-Host "[STOP] Stopping all AI-Lab Docker containers and shutting down WSL2..." -ForegroundColor Cyan
        if (Test-DockerDaemonRunning) {
            Invoke-Compose -ComposeArgs ($AllProfileArgs + @('down', '--remove-orphans'))
        } else {
            Write-Host "[DOCKER] Docker daemon is already stopped." -ForegroundColor DarkGray
        }
        Stop-WslCleanly
        Write-Host "[STOP] Stack stopped cleanly. (If Basalt is running, use D:\ai-lab\basalt\stop-basalt.ps1 to stop it.)" -ForegroundColor Green
    }
    'new-key' {
        New-VirtualKey -KeyAlias $Name
    }
    'metrics' {
        Show-Metrics -TailArg $Name
    }
    'logs' {
        Ensure-DockerReady
        if ([string]::IsNullOrWhiteSpace($Name)) {
            Invoke-Compose -ComposeArgs ($AllProfileArgs + @('logs', '-f', '--tail', '100'))
        } else {
            Invoke-Compose -ComposeArgs ($AllProfileArgs + @('logs', '-f', '--tail', '100', $Name))
        }
    }
    'status' {
        Show-Status
    }
    'help' {
        Show-Help
    }
}
