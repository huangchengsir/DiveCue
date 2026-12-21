param([string]$OutDir="$PSScriptRoot\..\build\bin")
$ErrorActionPreference='Stop'
$dest=New-Item -ItemType Directory -Force -Path $OutDir
$vswhere=Join-Path ([Environment]::GetFolderPath('ProgramFilesX86')) 'Microsoft Visual Studio\Installer\vswhere.exe'
$vs=& $vswhere -latest -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
if(!$vs){throw 'Build requires MSVC x64 with Windows SDK.'}
$setup=Join-Path $vs 'VC\Auxiliary\Build\vcvars64.bat'
$envLines= & cmd.exe /d /c "call ""$setup"" >nul && set"
if($LASTEXITCODE){throw 'MSVC initialization failed'}
foreach($line in $envLines){
    if($line -match '^(PATH|INCLUDE|LIB|LIBPATH)=(.*)$'){[Environment]::SetEnvironmentVariable($Matches[1],$Matches[2],'Process')}
}
& cl.exe /nologo /W4 /WX /O2 /EHsc /MT /std:c++17 /utf-8 "/Fo$($dest.FullName)\PanelEncoder.obj" "/Fe$($dest.FullName)\PanelEncoder.exe" "$PSScriptRoot\..\native\PanelEncoder.cpp" /link mfplat.lib mfreadwrite.lib mfuuid.lib ole32.lib
if($LASTEXITCODE){throw 'Video encoder build failed'}
