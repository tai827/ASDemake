@echo off
title DS Pokemon Importer
rem Opens the importer window. Command line use: see README.txt
powershell -NoProfile -ExecutionPolicy Bypass -STA -File "%~dp0tools\DsPokemonImporter.ps1" %*
if errorlevel 1 pause
