param([Parameter(Mandatory)][string]$OutDir,[Parameter(Mandatory)][string]$BridgeDir)
$ErrorActionPreference='Stop'
$dotnet=(Get-Command dotnet.exe -CommandType Application | Select-Object -First 1).Source
$root=Split-Path $dotnet
$version=Get-ChildItem "$root\shared\Microsoft.NETCore.App" -Directory |
    Where-Object Name -Match '^10\.0\.\d+$' | Sort-Object {[version]$_.Name} -Descending | Select-Object -First 1 -ExpandProperty Name
if(!$version){throw 'Requires the Windows x64 .NET 10 SDK with the matching runtime'}
$project="$PSScriptRoot\..\native\net10"
$target=Join-Path $OutDir 'net10'
$stage=New-Item -ItemType Directory -Path (Join-Path $OutDir ('worker-'+[guid]::NewGuid().ToString('N')))
& $dotnet publish "$project\DiveCueWorker.csproj" -c Release -o $stage.FullName "-p:NativeOut=$OutDir" "-p:BridgeDir=$BridgeDir" "-p:RestoreConfigFile=$project\NuGet.Config" -p:DebugType=None
if($LASTEXITCODE){throw 'Worker publish failed'}
Copy-Item -LiteralPath $dotnet -Destination (Join-Path $stage.FullName 'dotnet.exe')
if(Test-Path -LiteralPath (Join-Path $stage.FullName 'DiveCueWorker.exe')){throw 'Unexpected apphost in DLL-only publish'}
foreach($part in 'host\fxr','shared\Microsoft.NETCore.App'){
    $dir=New-Item -ItemType Directory -Path (Join-Path $stage.FullName $part) -Force
    Copy-Item -LiteralPath "$root\$part\$version" -Destination $dir.FullName -Recurse
}
foreach($name in 'LICENSE.txt','ThirdPartyNotices.txt'){
    Copy-Item -LiteralPath "$root\$name" -Destination $stage.FullName
}
if(Test-Path -LiteralPath $target){
    Rename-Item -LiteralPath $target -NewName ('previous-worker-'+[guid]::NewGuid().ToString('N'))
}
Rename-Item -LiteralPath $stage.FullName -NewName net10
& "$OutDir\DiveCueHost.exe" --check-net10
if($LASTEXITCODE){throw "Worker IPC self-check failed ($LASTEXITCODE)"}
Write-Output "Worker .NET $version x64 / UIA / UTF-8 IPC 3/3 OK"
