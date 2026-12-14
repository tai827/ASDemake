@echo off
rem Pash's Modloader - Mod Converter. Double-click, or drag a mod folder / .zip onto this file.
powershell.exe -NoProfile -ExecutionPolicy Bypass -STA -File "%~dp0tools\ModConverter.ps1" %*
if errorlevel 1 pause
