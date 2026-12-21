@echo off
setlocal
cd /d "%~dp0"
if not exist "build\bin\RelayCheck.exe" (
  echo Missing RelayCheck.exe. See README.md for build instructions.
  pause
  exit /b 1
)
echo This check opens RelayCheck and requests UAC once.
echo Leave the keyboard and mouse idle until the three checks finish.
node test/verify.mjs --live --save-log
set "result=%errorlevel%"
echo Check exit code: %result%
pause
exit /b %result%
