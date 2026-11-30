$ErrorActionPreference='Stop';$root=Split-Path $PSScriptRoot -Parent;$JobDirectory=Join-Path $root ('work/menu-ocr-'+[Guid]::NewGuid().ToString('N'));[IO.Directory]::CreateDirectory($JobDirectory)|Out-Null
. (Join-Path $root 'marker-core.ps1');. (Join-Path $root 'roster-core.ps1');. (Join-Path $root 'roster-menu.ps1');Initialize-MarkerOcr
Add-Type -AssemblyName System.Drawing;Add-Type -AssemblyName System.Windows.Forms;Add-Type -Path (Join-Path $root 'marker-native.cs') -ReferencedAssemblies System.Drawing,System.Windows.Forms
$checks=0;function Assert($v,$m){if(-not$v){throw $m};$script:checks++}
foreach($brightness in @(210,85)){
 $b=New-Object Drawing.Bitmap(1920,1080);$g=[Drawing.Graphics]::FromImage($b);$font=New-Object Drawing.Font('Microsoft YaHei',17);$uidFont=New-Object Drawing.Font('Arial',11);$brush=New-Object Drawing.SolidBrush([Drawing.Color]::FromArgb($brightness,$brightness,$brightness))
 try{
  $g.Clear([Drawing.Color]::FromArgb(25,28,35));$g.DrawString('商店',$font,$brush,1300,400);$g.DrawString('好友',$font,$brush,1580,400);$g.DrawString('角色',$font,$brush,1710,650);$g.DrawString('编队',$font,$brush,1320,910);$g.DrawString('UID:900000001',$uidFont,[Drawing.Brushes]::White,38,1043)
  $menu=Read-RosterMenuFrame $b;Assert ($menu.kind-eq'menu'-and$menu.rolePoint) 'Small low-contrast phone labels recovered';Assert ([Math]::Abs($menu.rolePoint[0]-1734)-lt 15-and[Math]::Abs($menu.rolePoint[1]-668)-lt 15) 'Crop scaling maps the click back to the actual role label'
  Assert ((Read-RosterFooterUid $b)-ceq'900000001') 'Small footer UID read consistently across OCR preprocessing'
 }finally{$brush.Dispose();$uidFont.Dispose();$font.Dispose();$g.Dispose();$b.Dispose()}
}
Write-Output ('Roster cropped/contrast/footer Windows OCR checks passed: '+$checks+'; generated images only, actual game input: 0.')
