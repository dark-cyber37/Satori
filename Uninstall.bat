@echo off
title Satori - Uninstaller
if not exist "%~dp0files\uninstall.ps1" (
  echo.
  echo   Satori files not found next to this file.
  echo   Extract the whole zip first ^(right-click ^> Extract All^), then run Uninstall.bat from the extracted folder.
  echo.
  pause
  exit /b 1
)
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0files\uninstall.ps1"
echo.
pause
