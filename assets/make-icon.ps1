param([Parameter(Mandatory=$true)][string]$OutputPath)
Add-Type -AssemblyName System.Drawing
$b=New-Object Drawing.Bitmap 256,256
$g=[Drawing.Graphics]::FromImage($b)
$g.SmoothingMode='AntiAlias'
$g.Clear([Drawing.Color]::Transparent)
function Col($x){[Drawing.ColorTranslator]::FromHtml($x)}
function RoundRect($x,$y,$w,$h,$r){$p=New-Object Drawing.Drawing2D.GraphicsPath;$p.AddArc($x,$y,$r,$r,180,90);$p.AddArc(($x+$w-$r),$y,$r,$r,270,90);$p.AddArc(($x+$w-$r),($y+$h-$r),$r,$r,0,90);$p.AddArc($x,($y+$h-$r),$r,$r,90,90);$p.CloseFigure();$p}
$bg=RoundRect 8 8 240 240 90
$brush=New-Object Drawing.Drawing2D.LinearGradientBrush ([Drawing.Rectangle]::new(8,8,240,240)),(Col '#183D72'),(Col '#071D36'),45
$g.FillPath($brush,$bg)
$cloud=New-Object Drawing.Drawing2D.GraphicsPath
$cloud.AddBezier(65,132,36,112,58,62,92,72)
$cloud.AddBezier(92,72,106,30,171,37,178,80)
$cloud.AddBezier(178,80,217,73,225,136,184,136)
$cloud.AddLine(184,136,169,136)
$pen=New-Object Drawing.Pen (Col '#DCEAFF'),10
$pen.StartCap='Round';$pen.EndCap='Round';$pen.LineJoin='Round'
$g.DrawPath($pen,$cloud)
$g.DrawLine($pen,65,132,88,136)
$mint=New-Object Drawing.Pen (Col '#83E5D5'),12
$mint.StartCap='Round';$mint.EndCap='Round';$mint.LineJoin='Round'
$g.DrawLine($mint,128,86,128,166)
$g.DrawLines($mint,[Drawing.Point[]]@([Drawing.Point]::new(99,137),[Drawing.Point]::new(128,166),[Drawing.Point]::new(157,137)))
$tray=RoundRect 51 179 154 34 14
$tb=New-Object Drawing.SolidBrush (Col '#254A6D')
$g.FillPath($tb,$tray)
$tp=New-Object Drawing.Pen (Col '#83E5D5'),4
$g.DrawPath($tp,$tray)
$g.DrawLine($tp,70,196,142,196)
$dot=New-Object Drawing.SolidBrush (Col '#B4F7EC')
$g.FillEllipse($dot,175,192,8,8)
$mem=New-Object IO.MemoryStream
$b.Save($mem,[Drawing.Imaging.ImageFormat]::Png)
$png=$mem.ToArray()
$f=[IO.File]::Create($OutputPath)
$w=New-Object IO.BinaryWriter $f
try{$w.Write([uint16]0);$w.Write([uint16]1);$w.Write([uint16]1);$w.Write([byte]0);$w.Write([byte]0);$w.Write([byte]0);$w.Write([byte]0);$w.Write([uint16]1);$w.Write([uint16]32);$w.Write([uint32]$png.Length);$w.Write([uint32]22);$w.Write($png)}finally{$w.Dispose();$mem.Dispose();$g.Dispose();$b.Dispose()}
