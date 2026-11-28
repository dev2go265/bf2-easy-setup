@echo off
rem Battlefield 2 Easy Setup for Windows - double-click to install, double-click again any time to update in place.
rem Asks Windows for administrator rights (needed for Program Files), then runs windows\Install-BF2.ps1.
net session >nul 2>&1
if %errorlevel% neq 0 (
  powershell -NoProfile -Command "Start-Process -FilePath '%~f0' -Verb RunAs"
  exit /b
)
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0windows\Install-BF2.ps1" %*
