@echo off
setlocal
start "" "%~dp0build\bin\DiveCue.exe"
if errorlevel 1 pause
