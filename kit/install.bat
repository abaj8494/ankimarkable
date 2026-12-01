@echo off
rem Double-click to install ankimarkable on your reMarkable (Windows 10/11).
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0install.ps1" %*
pause
