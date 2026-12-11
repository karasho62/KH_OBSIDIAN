@echo off
setlocal
echo ========================================================================
echo AI-Lab - Instant Live Windows Commit Limit Expansion (No Reboot Needed!)
echo ========================================================================
echo.
echo Elevating D:\ai-lab\fix-commit-limit-now.ps1 to:
echo   1. Set C:\pagefile.sys 24576-32768 MB (100%% boot-guaranteed on NVMe C:)
echo   2. Expand Windows Commit Limit LIVE to ~55-63 GiB via NtCreatePagingFile
echo.
powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "try { $p = Start-Process powershell.exe -Verb RunAs -ArgumentList '-NoProfile -ExecutionPolicy Bypass -File D:\ai-lab\fix-commit-limit-now.ps1' -Wait -PassThru; Write-Host ('[EXIT CODE] ' + $p.ExitCode) } catch { Write-Host ('[UAC CANCELLED / TIMED OUT] ' + $_.Exception.Message) -ForegroundColor Yellow }"
echo.
if exist "D:\ai-lab\backups\fix-commit-limit-now.log" (
    echo ---------------- Tail of fix-commit-limit-now.log ----------------
    powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "Get-Content -LiteralPath 'D:\ai-lab\backups\fix-commit-limit-now.log' -Tail 30"
)
echo.
pause
