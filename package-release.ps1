param([switch]$WithNet10,[string]$OutDir="$PSScriptRoot\build\bin",
      [string]$Destination="$PSScriptRoot\dist")
$ErrorActionPreference='Stop'
$PSNativeCommandUseErrorActionPreference=$true
$node=(Get-Command node.exe -CommandType Application|Select-Object -First 1).Source
if((& $node -p "process.arch==='x64' && parseInt(process.versions.node)>=24") -ne 'true'){throw 'Node 24+ x64 required'}
$dest=New-Item -ItemType Directory -Force -Path $Destination
$build=New-Item -ItemType Directory -Path (Join-Path $dest.FullName ([guid]::NewGuid().ToString('N')))
$folder='DiveCue-win-x64'
$app=New-Item -ItemType Directory -Path (Join-Path $build.FullName $folder)
if($WithNet10){
    Copy-Item -LiteralPath (Join-Path $OutDir 'net10') -Destination $app.FullName -Recurse
}
$runner=$OutDir
foreach($name in 'RelayConsole.exe','flutter_windows.dll','data'){
    Copy-Item -LiteralPath (Join-Path $runner $name) -Destination $app.FullName -Recurse
}
foreach($name in 'app_icon.ico','ready.ico','busy.ico','paused.ico','error.ico','DiveCueHost.exe','DiveCueUpdate.exe','RelayTools.exe','relay.exe','SkydiveRelay.exe','PanelEncoder.exe','BRIDGE-LICENSE.txt'){
    Copy-Item -LiteralPath (Join-Path $OutDir $name) -Destination $app.FullName
}
foreach($name in 'relay.mjs','results.mjs','workflow.mjs','library.mjs','offline.mjs','tray.mjs','history.mjs','history.html','mcp.mjs','mcp-actions.mjs'){
    Copy-Item -LiteralPath (Join-Path "$PSScriptRoot\relay" $name) -Destination $app.FullName
}
foreach($name in 'package.json','package-lock.json','README.md','LICENSE','Invoke-Relay.ps1','THIRD_PARTY.md','SECURITY.md'){
    Copy-Item -LiteralPath (Join-Path $PSScriptRoot $name) -Destination $app.FullName
}
$readmeAssets=New-Item -ItemType Directory -Path (Join-Path $app.FullName 'console')
Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'console/brand.png') -Destination $readmeAssets.FullName
$media=New-Item -ItemType Directory -Path (Join-Path $app.FullName 'docs/media')
foreach($name in 'overview.png','debug.png','flow.png','workflow.gif'){
    Copy-Item -LiteralPath (Join-Path "$PSScriptRoot\docs\media" $name) -Destination $media.FullName
}
# Keep SkydiveRelay.exe for existing autostart entries and automation.
Copy-Item -LiteralPath (Join-Path $app.FullName 'SkydiveRelay.exe') -Destination (Join-Path $app.FullName 'DiveCue.exe')
Copy-Item -LiteralPath $node -Destination $app.FullName
Copy-Item -LiteralPath (Join-Path (Split-Path $node) 'LICENSE') -Destination (Join-Path $app.FullName 'NODE-LICENSE.txt')
Set-Content -LiteralPath (Join-Path $app.FullName 'runtime.mjs') -Value "export const binaries=new URL('./',import.meta.url);" -Encoding utf8NoBOM
Push-Location $app.FullName
try{
    & npm.cmd ci --offline --ignore-scripts --omit=dev --no-audit --no-fund --no-bin-links
    if($LASTEXITCODE){throw 'Populate npm cache from package-lock.json first'}
}finally{Pop-Location}
$zip=Join-Path $build.FullName "$folder.zip"
& tar.exe -a -cf $zip -C $build.FullName $folder
$check=New-Item -ItemType Directory -Path (Join-Path $build.FullName 'relocated package')
& tar.exe -xf $zip -C $check.FullName
Push-Location (Join-Path $check.FullName $folder)
try{
    foreach($required in 'LICENSE','BRIDGE-LICENSE.txt','DiveCue.exe','DiveCueUpdate.exe','RelayConsole.exe','flutter_windows.dll','data\app.so','data\icudtl.dat','data\flutter_assets\brand.png','docs\media\overview.png','docs\media\debug.png','docs\media\flow.png','docs\media\workflow.gif','ready.ico','busy.ico','error.ico','paused.ico'){
        if(!(Test-Path -LiteralPath $required)){throw "Missing desktop component: $required"}
    }
    if($WithNet10){
        $checkResult=(& .\relay.exe check-net10 | ConvertFrom-Json)
        if($LASTEXITCODE -or !$checkResult.ok){throw 'Portable .NET 10 IPC failed'}
        Write-Output 'Relocated .NET worker / UIA / IPC 3/3 OK'
    }
    & .\node.exe --check .\tray.mjs
    & .\node.exe --input-type=module -e "import {path} from './relay.mjs';import {createMcp} from './mcp.mjs';import {renderHistory} from './history.mjs';import {resolve} from 'node:path';import {existsSync} from 'node:fs';if(path!==resolve('DiveCueHost.exe')||!existsSync(path)||!renderHistory([]).includes('html'))throw Error('paths');await createMcp().close();console.log('Portable smoke OK')"
    if($LASTEXITCODE){throw 'Relocation failed'}
}finally{Pop-Location}
Copy-Item -LiteralPath $zip -Destination $dest.FullName -Force
Get-FileHash -LiteralPath (Join-Path $dest.FullName "$folder.zip")|Format-List Path,Hash
