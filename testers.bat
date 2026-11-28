@echo off
title Strata - testers (manos)
cd /d "%~dp0"
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0tools\testers.ps1"
pause
