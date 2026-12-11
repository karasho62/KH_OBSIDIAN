# =============================================================================
# AI-Lab Open WebUI Global Telemetry Filter Installer
# Path: D:\ai-lab\stack\install-webui-telemetry.ps1
# Pure 7-bit ASCII | UTF-8 without BOM | Windows PowerShell 5.1
#
# Idempotently upserts D:\ai-lab\stack\open-webui-functions\ailab_telemetry_filter.py
# into Open WebUI v0.14.0 (webui.db) as an active global Filter function
# (id='ailab_telemetry', is_active=1, is_global=1).
# =============================================================================

[CmdletBinding()]
param(
    [switch]$RestartContainer
)

$ErrorActionPreference = 'Stop'

$StackDir    = 'D:\ai-lab\stack'
$FilterFile  = Join-Path $StackDir 'open-webui-functions\ailab_telemetry_filter.py'
$TelemetryDir = Join-Path $StackDir 'data\open-webui\telemetry'
$Container   = 'ailab-open-webui'

if (-not (Test-Path -LiteralPath $FilterFile)) {
    throw "Missing filter source file: $FilterFile"
}

if (-not (Test-Path -LiteralPath $TelemetryDir)) {
    New-Item -ItemType Directory -Path $TelemetryDir -Force | Out-Null
}

$dockerExe = $null
$cmd = Get-Command 'docker' -ErrorAction SilentlyContinue
if ($null -ne $cmd) {
    $dockerExe = $cmd.Source
} elseif (Test-Path -LiteralPath 'C:\Program Files\Docker\Docker\resources\bin\docker.exe') {
    $dockerExe = 'C:\Program Files\Docker\Docker\resources\bin\docker.exe'
}
if ($null -eq $dockerExe) {
    throw "Docker CLI not found. Start Docker Desktop and the daily stack first."
}

$runningState = (& $dockerExe inspect -f '{{.State.Running}}' $Container 2>$null)
if ($LASTEXITCODE -ne 0 -or ([string]$runningState).Trim() -ne 'true') {
    throw "Container '$Container' is not running. Start it first with: .\stack.ps1 daily"
}

Write-Host "[TELEMETRY] Copying ailab_telemetry_filter.py into $Container..." -ForegroundColor Cyan
& $dockerExe cp $FilterFile "${Container}:/tmp/ailab_telemetry_filter.py"
if ($LASTEXITCODE -ne 0) {
    throw "Failed to copy filter source into $Container"
}

$pyUpsert = @'
import asyncio
import pathlib
import sqlite3
import sys

sys.path.insert(0, '/app/backend')

from open_webui.models.functions import FunctionForm, FunctionMeta, Functions
from open_webui.utils.plugin import load_function_module_by_id


async def main():
    src_path = pathlib.Path('/tmp/ailab_telemetry_filter.py')
    content = src_path.read_text(encoding='utf-8').replace('\r\n', '\n')

    # 1. Validate & compile inside Open WebUI's native plugin loader
    module, func_type, frontmatter, _ = await load_function_module_by_id('ailab_telemetry', content)
    assert func_type == 'filter', f'Expected filter type, got {func_type}'

    # 2. Resolve admin user_id (or fallback to 'system' if no user registered yet)
    conn = sqlite3.connect('/app/backend/data/webui.db')
    row = conn.execute("SELECT id FROM user WHERE role='admin' ORDER BY created_at ASC LIMIT 1").fetchone()
    if row is None:
        row = conn.execute("SELECT id FROM user ORDER BY created_at ASC LIMIT 1").fetchone()
    conn.close()
    user_id = row[0] if row else 'system'

    meta = FunctionMeta(
        description=frontmatter.get(
            'description',
            'Real-time & recorded tok/s, TTFT, token breakdown, and 128K context telemetry.',
        ),
        manifest=frontmatter,
    )
    form = FunctionForm(
        id='ailab_telemetry',
        name=frontmatter.get('title', 'AI-Lab Real-Time Speed, TTFT, Token & Context Telemetry'),
        content=content,
        meta=meta,
        commit_message='Upsert AI-Lab global telemetry filter',
    )

    existing = await Functions.get_function_by_id('ailab_telemetry')
    if existing is None:
        await Functions.insert_new_function(user_id, 'filter', form, module=module)

    updated = await Functions.update_function_by_id(
        'ailab_telemetry',
        {
            'name': form.name,
            'type': 'filter',
            'content': content,
            'meta': meta.model_dump(),
            'is_active': True,
            'is_global': True,
            'commit_message': 'Activate AI-Lab global telemetry filter',
        },
        user_id=user_id,
        module=module,
    )
    print(
        f'UPSERT_OK id={updated.id} type={updated.type} '
        f'is_active={updated.is_active} is_global={updated.is_global} version_id={updated.version_id}'
    )


asyncio.run(main())
'@

Write-Host "[TELEMETRY] Upserting global filter 'ailab_telemetry' into Open WebUI v0.14.0 database..." -ForegroundColor Cyan
$pyNormalized = $pyUpsert.Replace("`r`n", "`n")
$out = $pyNormalized | & $dockerExe exec -i $Container python3 -
if ($LASTEXITCODE -ne 0) {
    throw "Open WebUI function upsert failed."
}
Write-Host "            $out" -ForegroundColor Green

if ($RestartContainer) {
    Write-Host "[TELEMETRY] Restarting $Container to clear any cached worker modules..." -ForegroundColor Cyan
    & $dockerExe restart $Container | Out-Null
}

Write-Host "[TELEMETRY] [OK] Global telemetry filter active (JSONL output -> D:\ai-lab\stack\data\open-webui\telemetry\chat_metrics.jsonl)." -ForegroundColor Green
