param([string]$OutDir="$PSScriptRoot\..\build\bin",[string]$FFmpeg='ffmpeg.exe')
$ErrorActionPreference='Stop'
$dest=(Resolve-Path -LiteralPath $OutDir).Path
$compiler="$env:SystemRoot\Microsoft.NET\Framework64\v4.0.30319\csc.exe"
& $compiler /nologo /platform:x64 /codepage:65001 /optimize+ /r:System.Windows.Forms.dll /r:System.Drawing.dll "/out:$dest\DesktopVideo.exe" "$PSScriptRoot\..\native\PanelRecorder.cs" "$PSScriptRoot\..\test\DesktopVideo.cs"
if($LASTEXITCODE){throw 'Desktop fixture compilation failed'}
$clip=& "$dest\DesktopVideo.exe"
if($LASTEXITCODE -or !$clip){throw 'Capture failed. Keep the synthetic window visible in the active session.'}
$raw="$clip.rgb"
& $FFmpeg -v error -xerror -i $clip -vf 'scale=16:9' -vsync 0 -pix_fmt rgb24 -f rawvideo $raw
if($LASTEXITCODE){throw 'Cannot decode video'}
$bytes=[IO.File]::ReadAllBytes($raw)
$stride=16*9*3
$blue=$red=0
for($i=0;$i -lt $bytes.Length;$i+=$stride){
    $top=$i+24
    $bottom=$top+7*16*3
    if($bytes[$top] -lt 180 -or $bytes[$top+2] -lt 180){throw 'Missing white top stripe, image flipped or obscured'}
    if($bytes[$bottom+1] -gt 175){throw 'Captured after stop or unexpected frame'}
    if($bytes[$bottom+2] -gt 160 -and !$red){$blue++}
    if($bytes[$bottom] -gt 175){$red++}
}
if(!$blue -or !$red){throw 'Missing expected color transition'}
Write-Output "Decoded $blue blue and $red red frames, orientation and stop OK. $clip"
