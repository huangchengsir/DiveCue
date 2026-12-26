param([string]$OutDir="$PSScriptRoot\..\build\bin")
$ErrorActionPreference='Stop'
$out=New-Item -ItemType Directory -Force -Path $OutDir
$compiler="$env:SystemRoot\Microsoft.NET\Framework64\v4.0.30319\csc.exe"
if(!(Test-Path (Join-Path $out.FullName 'app_icon.ico'))){& "$PSScriptRoot\brand.ps1" -OutDir $out.FullName}
$opts=@("/win32icon:$($out.FullName)\app_icon.ico",'/nologo','/platform:x64','/codepage:65001','/optimize+','/warnaserror+','/r:System.Security.dll','/r:System.Web.Extensions.dll','/r:System.Windows.Forms.dll')
& $compiler @opts /target:winexe /define:TOOL_UI /main:SkydiveBridge.ApiTool /r:System.Drawing.dll "/out:$($out.FullName)\RelayTools.exe" "$PSScriptRoot\..\native\RelayClient.cs" "$PSScriptRoot\..\native\ApiTool.cs"
if($LASTEXITCODE){throw 'Tool UI compilation failed'}
& $compiler @opts /target:winexe /define:LAUNCHER "/out:$($out.FullName)\SkydiveRelay.exe" "$PSScriptRoot\..\native\RelayClient.cs" "$PSScriptRoot\..\native\StandardLaunch.cs"
if($LASTEXITCODE){throw 'Launcher compilation failed'}
Copy-Item -LiteralPath "$($out.FullName)\SkydiveRelay.exe" -Destination "$($out.FullName)\DiveCue.exe" -Force
& $compiler @opts "/out:$($out.FullName)\relay.exe" "$PSScriptRoot\..\native\RelayClient.cs"
if($LASTEXITCODE){throw 'CLI compilation failed'}
[IO.File]::WriteAllText((Join-Path $out.FullName 'node-path.txt'),(Get-Command node.exe -CommandType Application|Select-Object -First 1).Source)
[IO.File]::WriteAllText((Join-Path $out.FullName 'source-path.txt'),(Resolve-Path "$PSScriptRoot\..\relay").Path)
& $compiler @opts /r:System.IO.Compression.dll "/out:$($out.FullName)\DiveCueUpdate.exe" "$PSScriptRoot\..\native\Updater.cs"
if($LASTEXITCODE){throw 'Updater compilation failed'}
