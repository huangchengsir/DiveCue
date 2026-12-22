param([string]$BridgeDir = "$PSScriptRoot\third_party\skydive-bridge-windows",
      [string]$OutDir = "$PSScriptRoot\build\bin",
      [switch]$WithNet10,[switch]$Offline,[switch]$SkipConsole)
$ErrorActionPreference='Stop'
$source=(Resolve-Path -LiteralPath $BridgeDir).Path
$out=New-Item -ItemType Directory -Force -Path $OutDir
$compiler="$env:SystemRoot\Microsoft.NET\Framework64\v4.0.30319\csc.exe"
$files=@('Bridge.cs','Composer.cs','Desktop.cs','Fixture.cs') | ForEach-Object {Join-Path $source "src\$_"}
# Compile the UI Automation interop assembly from the Windows system library.
Push-Location $out.FullName
try {
    & $compiler /nologo /platform:x64 /out:Interop.exe "$source\tools\Interop.cs"
    if($LASTEXITCODE){throw 'Interop compilation failed'}
    & .\Interop.exe
    if($LASTEXITCODE -or !(Test-Path -LiteralPath UIA.dll)){throw 'UI Automation interop generation failed'}
} finally { Pop-Location }
& "$PSScriptRoot\scripts\brand.ps1" -OutDir $out.FullName
& $compiler /nologo /define:TRAY "/win32icon:$($out.FullName)\app_icon.ico" /platform:x64 /codepage:65001 /optimize+ /warnaserror+ /r:System.Windows.Forms.dll /r:System.Drawing.dll /r:System.Security.dll /r:System.Web.Extensions.dll "/link:$($out.FullName)\UIA.dll" "/out:$($out.FullName)\DiveCueHost.exe" "$PSScriptRoot\native\DiveCueHost.cs" "$PSScriptRoot\native\RuntimeCheck.cs" "$PSScriptRoot\native\RelayTray.cs" "$PSScriptRoot\native\RelayClient.cs" "$PSScriptRoot\native\PanelRecorder.cs" @files
if($LASTEXITCODE){throw 'Compilation failed'}
Copy-Item -LiteralPath "$source\LICENSE" -Destination "$($out.FullName)\BRIDGE-LICENSE.txt"
Get-FileHash -LiteralPath "$($out.FullName)\DiveCueHost.exe" | Select-Object -ExpandProperty Hash
& "$PSScriptRoot\scripts\build-client.ps1" -OutDir $out.FullName
& "$PSScriptRoot\scripts\build-video.ps1" -OutDir $out.FullName

if($WithNet10){ & "$PSScriptRoot\scripts\build-worker.ps1" -OutDir $out.FullName -BridgeDir $source }
if(!$SkipConsole){ & "$PSScriptRoot\scripts\build-console.ps1" -OutDir $out.FullName -Offline:$Offline }
