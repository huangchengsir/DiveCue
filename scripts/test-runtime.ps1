param([Parameter(Mandatory)][string]$OutDir,[switch]$Legacy)
$ErrorActionPreference='Stop'
$test=New-Item -ItemType Directory -Path (Join-Path $OutDir ("check fixture "+[guid]::NewGuid().ToString('N')))
$work=New-Item -ItemType Directory -Path (Join-Path $test.FullName 'net10')
foreach($name in 'DiveCueHost.exe','relay.exe'){
    Copy-Item -LiteralPath (Join-Path $OutDir $name) -Destination $test.FullName
}
function Assert-CheckResult([string]$Scenario,[int]$Expected){
    Set-Content -LiteralPath (Join-Path $work.FullName 'scenario.txt') -Value $Scenario -Encoding Ascii
    $time=[Diagnostics.Stopwatch]::StartNew()
    $result=(& "$($test.FullName)\relay.exe" check-net10 | ConvertFrom-Json)
    Write-Output "$Scenario code=$($result.code) elapsed=$($time.ElapsedMilliseconds) ms"
    if($LASTEXITCODE -or $null -eq $result.code -or $result.code -ne $Expected -or $result.ok -ne ($Expected -eq 0)){throw "Unexpected $Scenario result"}
}
if(!$Legacy){
    Assert-CheckResult 'missing' 10
    # Run the fixture through the real packaged host in a path with spaces.
    foreach($name in 'host','shared','DiveCueWorker.deps.json','DiveCueWorker.runtimeconfig.json'){
        Copy-Item -LiteralPath (Join-Path "$OutDir\net10" $name) -Destination $work.FullName -Recurse
    }
    Copy-Item -LiteralPath "$OutDir\net10\dotnet.exe" -Destination $work.FullName
    Assert-CheckResult 'missing-assembly' 10
}
$file=if($Legacy){'DiveCueWorker.exe'}else{'DiveCueWorker.dll'}
& "$env:SystemRoot\Microsoft.NET\Framework64\v4.0.30319\csc.exe" /nologo /target:winexe /platform:x64 "/out:$($work.FullName)\$file" "$PSScriptRoot\..\test\RuntimeFixture.cs"
if($LASTEXITCODE){throw 'Fixture compile failed'}
if($Legacy){
    Assert-CheckResult 'exit' 6
    Assert-CheckResult 'slow' 6
}else{
    # Inspect the real session launch configuration without requesting UAC.
    & "$env:SystemRoot\Microsoft.NET\Framework64\v4.0.30319\csc.exe" /nologo /target:exe /platform:x64 /codepage:65001 /main:WorkerLaunchFixture /r:System.Windows.Forms.dll /r:System.Security.dll /r:System.Web.Extensions.dll "/out:$($test.FullName)\WorkerLaunchFixture.exe" "$PSScriptRoot\..\native\RelayClient.cs" "$PSScriptRoot\..\test\WorkerLaunchFixture.cs"
    if($LASTEXITCODE){throw 'Launch fixture compile failed'}
    & "$($test.FullName)\WorkerLaunchFixture.exe"
    if($LASTEXITCODE){throw 'Unexpected .NET worker arguments'}
    Assert-CheckResult 'engine' -2146233082
    Assert-CheckResult 'exit' -532462766
    Assert-CheckResult 'slow' 0
    Assert-CheckResult 'late' 0
    Assert-CheckResult 'disconnect' 15
    Assert-CheckResult 'bad' 7
    Assert-CheckResult 'hang' 12
}
