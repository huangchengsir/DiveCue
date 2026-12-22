param([switch]$Offline,[string]$OutDir="$PSScriptRoot\..\build\bin")
$ErrorActionPreference='Stop'
$out=New-Item -ItemType Directory -Force -Path $OutDir
Push-Location "$PSScriptRoot\..\console"
try{
    $options=@()
    if($Offline){$options+='--offline'}
    & flutter.bat --no-version-check pub get @options
    if($LASTEXITCODE){throw 'Run flutter pub get to populate your Flutter cache.'}
    & flutter.bat --no-version-check build windows --release --no-pub --no-tree-shake-icons
    if($LASTEXITCODE){throw 'Windows console build failed'}
    foreach($name in 'RelayConsole.exe','flutter_windows.dll','data'){
        Copy-Item -LiteralPath "build\windows\x64\runner\Release\$name" -Destination $out.FullName -Recurse -Force
    }
}finally{Pop-Location}
