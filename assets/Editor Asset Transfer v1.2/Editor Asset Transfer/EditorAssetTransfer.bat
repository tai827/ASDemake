@echo off
title EditorAssetTransfer
rem Opens the Editor Asset Transfer window. Command line use: see README.txt
powershell -NoProfile -ExecutionPolicy Bypass -STA -File "%~dp0tools\EditorAssetTransfer.ps1" %*
if errorlevel 1 pause
