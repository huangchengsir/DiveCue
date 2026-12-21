$ErrorActionPreference='Stop'
$compiler="$env:SystemRoot\Microsoft.NET\Framework64\v4.0.30319\csc.exe"
$dir=New-Item -ItemType Directory -Path (Join-Path "$PSScriptRoot\..\build" ("launcher test "+[guid]::NewGuid().ToString('N')))
$exe=Join-Path $dir.FullName 'LaunchFixture.exe'
& $compiler /nologo /platform:x64 /codepage:65001 /optimize+ /warnaserror+ "/out:$exe" "$PSScriptRoot\..\native\StandardLaunch.cs" "$PSScriptRoot\..\test\LaunchFixture.cs"
if($LASTEXITCODE){throw 'Launcher test compilation failed'}
Push-Location $dir.FullName
try{
    & $exe
    if($LASTEXITCODE){throw 'Launcher test failed'}
}finally{Pop-Location}
