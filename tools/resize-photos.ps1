# Resize and compress photos for the web page.
#   Source : a work folder under works\  (original photos)
#   Dest   : docs\images\<id>\           (compressed copies)
# Outputs 1.jpg, 2.jpg, ... in name order, plus thumb.jpg made from the first photo.
# Originals are never modified.

param(
  [Parameter(Mandatory = $true)][string]$Source,
  [Parameter(Mandatory = $true)][string]$Dest,
  [int]$Max = 1400,
  [int]$ThumbMax = 800,
  [int]$Quality = 82
)

Add-Type -AssemblyName System.Drawing

function Get-JpegCodec {
  [System.Drawing.Imaging.ImageCodecInfo]::GetImageEncoders() |
    Where-Object { $_.MimeType -eq 'image/jpeg' }
}

# EXIF orientation (tag 274) -> RotateFlipType
function Get-RotateFlip($image) {
  if ($image.PropertyIdList -notcontains 274) { return $null }
  $v = $image.GetPropertyItem(274).Value[0]
  switch ($v) {
    2 { 'RotateNoneFlipX' }
    3 { 'Rotate180FlipNone' }
    4 { 'Rotate180FlipX' }
    5 { 'Rotate90FlipX' }
    6 { 'Rotate90FlipNone' }
    7 { 'Rotate270FlipX' }
    8 { 'Rotate270FlipNone' }
    default { $null }
  }
}

function Save-Resized($srcPath, $outPath, $maxSide) {
  $img = [System.Drawing.Image]::FromFile($srcPath)
  try {
    $rf = Get-RotateFlip $img
    if ($rf) { $img.RotateFlip([System.Drawing.RotateFlipType]::$rf) }

    $w = $img.Width; $h = $img.Height
    $scale = [Math]::Min(1.0, $maxSide / [Math]::Max($w, $h))
    $nw = [int][Math]::Round($w * $scale)
    $nh = [int][Math]::Round($h * $scale)

    $bmp = New-Object System.Drawing.Bitmap($nw, $nh)
    try {
      $g = [System.Drawing.Graphics]::FromImage($bmp)
      try {
        $g.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
        $g.SmoothingMode     = [System.Drawing.Drawing2D.SmoothingMode]::HighQuality
        $g.PixelOffsetMode   = [System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality
        $g.CompositingQuality= [System.Drawing.Drawing2D.CompositingQuality]::HighQuality
        $g.Clear([System.Drawing.Color]::White)
        $g.DrawImage($img, 0, 0, $nw, $nh)
      } finally { $g.Dispose() }

      $eps = New-Object System.Drawing.Imaging.EncoderParameters(1)
      $eps.Param[0] = New-Object System.Drawing.Imaging.EncoderParameter(
        [System.Drawing.Imaging.Encoder]::Quality, [long]$Quality)
      $bmp.Save($outPath, (Get-JpegCodec), $eps)
      $eps.Dispose()
    } finally { $bmp.Dispose() }

    return @{ W = $nw; H = $nh }
  } finally { $img.Dispose() }
}

if (-not (Test-Path -LiteralPath $Source)) { throw "Source not found: $Source" }
if (-not (Test-Path -LiteralPath $Dest))   { New-Item -ItemType Directory -Path $Dest -Force | Out-Null }

$files = Get-ChildItem -LiteralPath $Source -File |
  Where-Object { $_.Extension -match '^\.(jpg|jpeg|png|bmp|gif)$' } |
  Sort-Object Name

if ($files.Count -eq 0) {
  Write-Output "No usable image files in: $Source"
  $other = Get-ChildItem -LiteralPath $Source -File | Where-Object { $_.Extension -match '^\.(heic|heif)$' }
  if ($other) { Write-Output ("HEIC files found ({0}). Convert them to JPEG first." -f $other.Count) }
  return
}

$id = Split-Path $Dest -Leaf
$entries = @()
$i = 0
foreach ($f in $files) {
  $i++
  $out = Join-Path $Dest "$i.jpg"
  $r = Save-Resized $f.FullName $out $Max
  $kb = [math]::Round((Get-Item -LiteralPath $out).Length / 1KB)
  Write-Output ("{0} -> {1}.jpg  {2}x{3}  {4} KB" -f $f.Name, $i, $r.W, $r.H, $kb)
  $entries += ('      {{s:"images/{0}/{1}.jpg", w:{2}, h:{3}}}' -f $id, $i, $r.W, $r.H)

  if ($i -eq 1) {
    $tOut = Join-Path $Dest "thumb.jpg"
    $t = Save-Resized $f.FullName $tOut $ThumbMax
    $tkb = [math]::Round((Get-Item -LiteralPath $tOut).Length / 1KB)
    Write-Output ("{0} -> thumb.jpg  {1}x{2}  {3} KB" -f $f.Name, $t.W, $t.H, $tkb)
  }
}
Write-Output ("Done. {0} photo(s)." -f $i)
Write-Output ""
Write-Output "--- snippet for index.html ---"
Write-Output ('    thumb:"images/{0}/thumb.jpg",' -f $id)
Write-Output "    photos:["
Write-Output ($entries -join ",`r`n")
Write-Output "    ],"
