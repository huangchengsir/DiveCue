$ErrorActionPreference='Stop'
$compiler="$env:SystemRoot\Microsoft.NET\Framework64\v4.0.30319\csc.exe"
$dest=New-Item -Force -ItemType Directory -Path (Join-Path "$PSScriptRoot\..\build" ("relay-queries-"+[guid]::NewGuid().ToString('N')))
$opts=@('/nologo','/platform:x64','/define:TOOL_UI;RECORD_FIXTURE','/codepage:65001','/warnaserror+','/r:System.Security.dll','/r:System.Web.Extensions.dll','/r:System.Windows.Forms.dll','/r:System.Drawing.dll')
$src=@("$PSScriptRoot\..\native\ApiTool.cs","$PSScriptRoot\..\native\RelayClient.cs")
& $compiler @opts /target:winexe /main:SkydiveBridge.ApiTool "/out:$($dest.FullName)\RelayTools.exe" @src
if($LASTEXITCODE){throw 'Query helper compilation failed'}
& $compiler @opts /main:SkydiveBridge.QueryFixture "/out:$($dest.FullName)\Fixture.exe" @src "$PSScriptRoot\..\test\QueryFixture.cs"
if($LASTEXITCODE){throw 'Query fixture compilation failed'}
& node "$PSScriptRoot\..\test\query-fixture.mjs" $dest.FullName
if($LASTEXITCODE){throw 'Query integration failed'}
