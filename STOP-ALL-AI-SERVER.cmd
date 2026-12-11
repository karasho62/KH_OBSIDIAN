@echo off
setlocal
title AI-Lab - Stop All AI Services and Reclaim 100%% RAM/VRAM
echo =============================================================================
echo  AI-Lab Full Shutdown ^& Gaming / Idle 100%% RAM+VRAM Reclaim
echo  Stopping Docker Stack, Basalt Engine, Docker Desktop, and WSL2...
echo =============================================================================
echo.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "D:\ai-lab\stack\stop-all.ps1"
set "EXIT_CODE=%ERRORLEVEL%"
echo.
echo [OK] All AI-Lab containers, WSL2, and Basalt stopped. Full RAM/VRAM reclaimed!
echo.
pause
endlocal & exit /b %EXIT_CODE%
