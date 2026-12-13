@echo off
title Satori - Uninstaller
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0files\uninstall.ps1"
echo.
pause
