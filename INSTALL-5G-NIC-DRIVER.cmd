@echo off
setlocal
echo ========================================================================
echo AI-Lab - One-Click Realtek RTL8126 5GbE Windows 11 WHQL Driver Installer
echo ========================================================================
echo.
echo Driver Package : D:\ai-lab\backups\rtl8126-win11\rt26cx21x64.inf
echo Target Device  : PCI\VEN_10EC^&DEV_8126 (Realtek PCIe 5GbE Controller)
echo Action         : pnputil.exe /add-driver "D:\ai-lab\backups\rtl8126-win11\*.inf" /install
echo                  + Enable Wake on Magic Packet + Disable OS Power-Off
echo.

net session >nul 2>&1
if %errorlevel% equ 0 (
    echo [INFO] Already running with Administrator privileges.
    powershell.exe -NoProfile -ExecutionPolicy Bypass -File "D:\ai-lab\backups\rtl8126-win11\install-rtl8126-driver.ps1"
    set "EXIT_CODE=%errorlevel%"
    echo.
    echo [EXIT CODE] %EXIT_CODE%
    echo.
    pause
    exit /b %EXIT_CODE%
)

echo [INFO] Requesting UAC Administrator elevation for PowerShell...
powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "try { $p = Start-Process -FilePath 'powershell.exe' -Verb RunAs -ArgumentList '-NoProfile -ExecutionPolicy Bypass -File D:\ai-lab\backups\rtl8126-win11\install-rtl8126-driver.ps1' -Wait -PassThru; exit $p.ExitCode } catch { Write-Host ('[UAC CANCELLED / FAILED] ' + $_.Exception.Message) -ForegroundColor Yellow; exit 1 }"
set "EXIT_CODE=%errorlevel%"
echo.
if exist "D:\ai-lab\backups\rtl8126-win11\install-rtl8126.log" (
    echo ---------------- Output from Elevated Driver Installer -----------------
    type "D:\ai-lab\backups\rtl8126-win11\install-rtl8126.log"
    echo ------------------------------------------------------------------------
) else (
    echo [WARN] Log file D:\ai-lab\backups\rtl8126-win11\install-rtl8126.log was not generated.
)
echo [EXIT CODE] %EXIT_CODE%
echo.
pause
exit /b %EXIT_CODE%
