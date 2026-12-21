[CmdletBinding()]
param()
$ErrorActionPreference='Stop'
$exe=Join-Path $PSScriptRoot 'build\bin\RelayCheck.exe'
if(!(Test-Path -LiteralPath $exe)){throw 'Build RelayCheck.exe with build.ps1 first.'}
$user=[Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()
if($user.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)){throw 'Start this script from a normal user session.'}
$existing=$null
if([Threading.Mutex]::TryOpenExisting('Local\SkydiveRelay.Tray',[ref]$existing)){
    $existing.Dispose()
    Write-Output 'DiveCue is already running.'
    return
}
$node=(Get-Command node.exe -CommandType Application | Select-Object -First 1).Source
$directory=Split-Path -Parent (Resolve-Path -LiteralPath $exe).Path
$process=Start-Process -FilePath $node -ArgumentList 'relay/tray.mjs' -WorkingDirectory $PSScriptRoot -WindowStyle Hidden -PassThru -RedirectStandardOutput (Join-Path $directory 'tray-status.log') -RedirectStandardError (Join-Path $directory 'tray-error.log')
Write-Output "DiveCue starting (PID $($process.Id))."
