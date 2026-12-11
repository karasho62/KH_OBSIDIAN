param(
    [switch]$NoOpen,
    [Parameter(ValueFromRemainingArguments = $true)]
    [string[]]$ExtraArgs
)

$ErrorActionPreference = 'Stop'
$BasaltRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
$CudaBin = Join-Path $BasaltRoot ".venv\Lib\site-packages\nvidia\cu13\bin\x86_64"

if (-not (Test-Path $CudaBin)) {
    throw "CUDA 13 runtime bin dir not found: $CudaBin"
}

$env:PATH = "$CudaBin;$env:PATH"
Set-Location $BasaltRoot

$modelFile = Join-Path $BasaltRoot "models\Qwen4-35B-A3B-STQ-3.000bpw-16GB.basalt"
if (-not (Test-Path $modelFile)) {
    throw "Model file not found: $modelFile"
}

$ApiKeyFile = Join-Path $BasaltRoot ".basalt_api_key"
if (-not (Test-Path $ApiKeyFile)) {
    throw "Basalt API key file not found: $ApiKeyFile"
}

$CacheDir = Join-Path $BasaltRoot "cache\stq16g"
if (-not (Test-Path $CacheDir)) {
    New-Item -ItemType Directory -Force -Path $CacheDir | Out-Null
}

$TailscaleExe = "C:\Program Files\Tailscale\tailscale.exe"
$TailscaleIp = $null
if (Test-Path $TailscaleExe) {
    $prevEap = $ErrorActionPreference
    $ErrorActionPreference = 'SilentlyContinue'
    try {
        $tsOut = & $TailscaleExe ip -4 2>$null
        if ($LASTEXITCODE -eq 0 -and $tsOut) {
            $candidate = ($tsOut | Select-Object -First 1).ToString().Trim()
            if ($candidate -match '^\d{1,3}(\.\d{1,3}){3}$') {
                $TailscaleIp = $candidate
            }
        }
    } catch {
        $TailscaleIp = $null
    } finally {
        $ErrorActionPreference = $prevEap
    }
}

$ConfigPath = Join-Path $BasaltRoot "config.stq16g.json"
$argsList = @("serve", "--config", $ConfigPath)

$hasCustomKeyArg = $false
if ($ExtraArgs) {
    foreach ($arg in $ExtraArgs) {
        if ($arg -eq "--api-key" -or $arg -eq "--api-key-file" -or $arg -like "--api-key=*" -or $arg -like "--api-key-file=*") {
            $hasCustomKeyArg = $true
            break
        }
    }
}
if (-not $hasCustomKeyArg) {
    $argsList += @("--api-key-file", $ApiKeyFile)
}
if (-not $NoOpen) {
    $argsList += "--open"
}
if ($ExtraArgs) {
    $argsList += $ExtraArgs
}

Write-Host "================================================================" -ForegroundColor Green
Write-Host " Basalt v0.7.3 | Qwen4-35B-A3B (STQ-3.0bpw-16GB | 128K | 0.0.0.0:8080)" -ForegroundColor Green
Write-Host "----------------------------------------------------------------" -ForegroundColor DarkGray
Write-Host " Local URL     : http://127.0.0.1:8080/v1  (UI: http://127.0.0.1:8080/)"
Write-Host " Docker Bridge : http://host.docker.internal:8080/v1"
if ($TailscaleIp) {
    Write-Host " Tailscale URL : http://$($TailscaleIp):8080/v1  (UI: http://$($TailscaleIp):8080/)" -ForegroundColor Green
} else {
    Write-Host " Tailscale URL : (Tailscale IPv4 not available yet)" -ForegroundColor Yellow
}
Write-Host " API Key File  : $ApiKeyFile"
Write-Host " Disk Cache    : $CacheDir (16 GiB NVMe)"
Write-Host "================================================================" -ForegroundColor Green

& (Join-Path $BasaltRoot "bin\basalt.exe") @argsList
