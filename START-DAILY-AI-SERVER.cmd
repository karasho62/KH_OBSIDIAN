@echo off
setlocal
title AI-Lab - Start Daily Multi-PC AI Server (Basalt + Docker Stack)
echo =============================================================================
echo  AI-Lab Daily Multi-PC Server Launcher (D:\ai-lab\START-DAILY-AI-SERVER.cmd)
echo  Starting Basalt (Qwen4-35B-A3B STQ-16GB) + Daily Docker Stack...
echo =============================================================================
echo.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "D:\ai-lab\stack\start-daily-all.ps1"
set "EXIT_CODE=%ERRORLEVEL%"
echo.
if not "%EXIT_CODE%"=="0" (
    echo [ERROR] Startup exited with code %EXIT_CODE%. Please review output above.
) else (
    echo [OK] All Daily AI-Lab services are ONLINE and ready across Tailscale!
)
echo.
pause
endlocal & exit /b %EXIT_CODE%
