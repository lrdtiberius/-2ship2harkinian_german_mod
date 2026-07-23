@echo off
title 2Ship Deutsch Installer 8.0 Release
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Install-2Ship-Deutsch.ps1"

if errorlevel 1 (
    echo.
    echo Die Installation ist fehlgeschlagen.
    echo Details stehen in installer.log.
    pause
)
