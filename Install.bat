@echo off
title Satori - Installer
if not exist "%~dp0files\install.ps1" (
  echo.
  echo   Satori files not found next to this file.
  echo   Extract the whole zip first ^(right-click ^> Extract All^), then run Install.bat from the extracted folder.
  echo.
  pause
  exit /b 1
)
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0files\install.ps1"
echo.
pause
