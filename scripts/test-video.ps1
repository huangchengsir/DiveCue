param([string]$BridgeDir="$PSScriptRoot\..\third_party\skydive-bridge-windows",
      [string]$OutDir="$PSScriptRoot\..\build\bin")
$ErrorActionPreference='Stop'
$source=(Resolve-Path -LiteralPath $BridgeDir).Path
$dest=(Resolve-Path -LiteralPath $OutDir).Path
$compiler="$env:SystemRoot\Microsoft.NET\Framework64\v4.0.30319\csc.exe"
$files=@('Bridge.cs','Composer.cs','Desktop.cs','Fixture.cs') | ForEach-Object {Join-Path $source "src\$_"}
& $compiler /nologo "/define:RECORD_FIXTURE;TRAY" /platform:x64 /codepage:65001 /optimize+ /r:System.Windows.Forms.dll /r:System.Drawing.dll /r:System.Security.dll /r:System.Web.Extensions.dll "/link:$dest\UIA.dll" "/out:$dest\RecordFixture.exe" "$PSScriptRoot\..\native\RelayCheck.cs" "$PSScriptRoot\..\native\RelayTray.cs" "$PSScriptRoot\..\native\RelayClient.cs" "$PSScriptRoot\..\native\PanelRecorder.cs" "$PSScriptRoot\..\native\ApiTool.cs" @files
if($LASTEXITCODE){throw 'Test fixture compilation failed'}
& "$dest\RecordFixture.exe" --sample
if($LASTEXITCODE){throw 'Video recording failed'}
