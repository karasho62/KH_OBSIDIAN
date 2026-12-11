$ErrorActionPreference = 'SilentlyContinue'
$killed = @()
Get-Process -Name "basalt","basalt-vision" -ErrorAction SilentlyContinue | ForEach-Object {
    $killed += "$($_.ProcessName)($($_.Id))"
    Stop-Process -Id $_.Id -Force
}
Get-CimInstance Win32_Process -Filter "Name='python.exe'" -ErrorAction SilentlyContinue |
    Where-Object { $_.ExecutablePath -like 'D:\ai-lab\basalt\.venv*' } |
    ForEach-Object {
        $killed += "python($($_.ProcessId))"
        Stop-Process -Id $_.ProcessId -Force
    }
if ($killed.Count -gt 0) {
    Write-Host "Stopped Basalt processes: $($killed -join ', ')" -ForegroundColor Yellow
} else {
    Write-Host "No running Basalt process found."
}
