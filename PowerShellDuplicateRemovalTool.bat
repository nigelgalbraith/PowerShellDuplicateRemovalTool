@echo off
powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -File "%~dp0PowerShellDuplicateRemovalTool.ps1"
if errorlevel 1 pause
