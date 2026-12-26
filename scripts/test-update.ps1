param([Parameter(Mandatory)][string]$Zip)
$ErrorActionPreference='Stop'
$compiler="$env:SystemRoot\Microsoft.NET\Framework64\v4.0.30319\csc.exe"
$dir=New-Item -ItemType Directory -Path (Join-Path "$PSScriptRoot\..\build" ("test update "+[guid]::NewGuid().ToString('N').Substring(0,8)))
$exe=Join-Path $dir.FullName 'TestUpdate.exe'
& $compiler /nologo /platform:x64 /codepage:65001 /warnaserror+ /r:System.Windows.Forms.dll /r:System.Web.Extensions.dll /r:System.IO.Compression.dll /main:UpdateFixture "/out:$exe" "$PSScriptRoot\..\native\Updater.cs" "$PSScriptRoot\..\test\UpdateFixture.cs"
if($LASTEXITCODE){throw 'Update fixture compilation failed'}
$tag='v'+(Get-Content "$PSScriptRoot\..\package.json" -Raw | ConvertFrom-Json).version
& $exe $dir.FullName (Resolve-Path -LiteralPath $Zip).Path $tag
if($LASTEXITCODE){throw 'Update checks failed'}
