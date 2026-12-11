@echo off
setlocal
echo ========================================================================
echo AI-Lab Phase 3 - One-Click Administrator Prerequisites ^& Docker Setup
echo ========================================================================
echo.
echo Launching elevated PowerShell for D:\ai-lab\setup-admin-prereqs.ps1 ...
echo (Re-running this launcher after a Windows reboot will automatically
echo  skip completed steps and chain into D:\ai-lab\install-docker-d.ps1)
echo.
powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "try { $p = Start-Process powershell.exe -Verb RunAs -ArgumentList '-NoProfile -ExecutionPolicy Bypass -File D:\ai-lab\setup-admin-prereqs.ps1' -Wait -PassThru; Write-Host ('[EXIT CODE] ' + $p.ExitCode) } catch { Write-Host ('[UAC CANCELLED / TIMED OUT] ' + $_.Exception.Message) -ForegroundColor Yellow }"
echo.
if exist "D:\ai-lab\backups\setup-admin-prereqs.log" (
    echo ---------------- Tail of setup-admin-prereqs.log ----------------
    powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "Get-Content -LiteralPath 'D:\ai-lab\backups\setup-admin-prereqs.log' -Tail 35"
) else (
    echo [INFO] D:\ai-lab\backups\setup-admin-prereqs.log was not created yet.
)
if exist "D:\ai-lab\backups\install-docker-d.log" (
    echo.
    echo ---------------- Tail of install-docker-d.log -------------------
    powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "Get-Content -LiteralPath 'D:\ai-lab\backups\install-docker-d.log' -Tail 25"
)
echo.
pause
