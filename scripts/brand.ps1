# Build the Windows multi-resolution app icon and matching tray glyphs.
param([string]$OutDir="$PSScriptRoot\..\build\bin")
$ErrorActionPreference='Stop'
Add-Type -AssemblyName System.Drawing
$dir=New-Item -ItemType Directory -Force -Path $OutDir
function Write-RelayIcon([string]$Name,[string]$Badge){
    $sizes=16,20,24,32,40,48,64,128,256
    $buffer=[IO.MemoryStream]::new()
    $out=[IO.BinaryWriter]::new($buffer)
    $out.Write([uint16]0);$out.Write([uint16]1);$out.Write([uint16]$sizes.Count)
    $offset=6+16*$sizes.Count
    $chunks=@()
    foreach($size in $sizes){
        $img=[Drawing.Bitmap]::new($size,$size)
        $g=[Drawing.Graphics]::FromImage($img)
        $g.SmoothingMode='AntiAlias'
        $g.ScaleTransform(($size/100.0),($size/100.0))
        $path=[Drawing.Drawing2D.GraphicsPath]::new()
        foreach($corner in @(@(1,1,180),@(53,1,270),@(53,53,0),@(1,53,90))){
            $path.AddArc([float]$corner[0],[float]$corner[1],46.0,46.0,[float]$corner[2],90.0)
        }
        $path.CloseFigure()
        $paint=[Drawing.Drawing2D.LinearGradientBrush]::new([Drawing.Rectangle]::new(0,0,100,100),[Drawing.ColorTranslator]::FromHtml('#6879F9'),[Drawing.ColorTranslator]::FromHtml('#302590'),55.0)
        $g.FillPath($paint,$path)
        $skyBlue=[Drawing.SolidBrush]::new([Drawing.ColorTranslator]::FromHtml('#9CE5FF'))
        $g.FillPolygon([Drawing.Brushes]::White,[Drawing.Point[]]@('18,50','37,21','80,21','61,50','45,50','55,35','44,35','34,50'))
        $g.FillPolygon($skyBlue,[Drawing.Point[]]@('82,50','63,79','20,79','39,50','55,50','45,65','56,65','66,50'))
        if($Badge){
            $g.FillEllipse([Drawing.Brushes]::White,56,56,44,44)
            $fill=[Drawing.SolidBrush]::new([Drawing.ColorTranslator]::FromHtml($Badge))
            $g.FillEllipse($fill,61,61,34,34)
            if($Name -eq 'paused'){
                $g.FillRectangle([Drawing.Brushes]::Black,70,69,5,18)
                $g.FillRectangle([Drawing.Brushes]::Black,81,69,5,18)
            }elseif($Name -eq 'error'){
                $g.FillRectangle([Drawing.Brushes]::White,75,66,6,13)
                $g.FillEllipse([Drawing.Brushes]::White,75,82,6,6)
            }elseif($Name -eq 'busy'){
                $g.FillPolygon([Drawing.Brushes]::White,[Drawing.Point[]]@('73,68','73,88','87,78'))
            }
            $fill.Dispose()
        }
        $g.Dispose();$path.Dispose();$paint.Dispose();$skyBlue.Dispose()
        $data=[IO.MemoryStream]::new()
        $img.Save($data,[Drawing.Imaging.ImageFormat]::Png)
        $img.Dispose()
        $out.Write([byte]($size%256));$out.Write([byte]($size%256))
        $out.Write([uint16]0);$out.Write([uint16]1);$out.Write([uint16]32)
        $out.Write([uint32]$data.Length);$out.Write([uint32]$offset)
        $offset+=$data.Length
        $chunks+=,$data.ToArray()
        if($size -eq 256 -and !$Badge){[IO.File]::WriteAllBytes((Join-Path $dir.FullName 'brand.png'),$data.ToArray())}
        $data.Dispose()
    }
    foreach($chunk in $chunks){$out.Write([byte[]]$chunk)}
    [IO.File]::WriteAllBytes((Join-Path $dir.FullName "$Name.ico"),$buffer.ToArray())
    $out.Dispose();$buffer.Dispose()
}
Write-RelayIcon 'app_icon' ''
Write-RelayIcon 'busy' '#2168DF'
Write-RelayIcon 'ready' '#35CB87'
Write-RelayIcon 'paused' '#FFB638'
Write-RelayIcon 'error' '#DC443C'
