@echo off
REM Double-click on Windows: runs launch.ps1 without changing the system execution policy.
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0launch.ps1" %*
pause
