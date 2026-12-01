$ErrorActionPreference='Stop';$root=Split-Path $PSScriptRoot -Parent;$utf8=New-Object Text.UTF8Encoding($false)
. (Join-Path $root 'marker-core.ps1');. (Join-Path $root 'roster-core.ps1');Initialize-MarkerOcr;Add-Type -AssemblyName System.Drawing
$data=ConvertFrom-Json ([IO.File]::ReadAllText((Join-Path $root 'source/data.json'),$utf8));$dir=Join-Path $root ('work/roster-ocr-'+[Guid]::NewGuid().ToString('N'));[IO.Directory]::CreateDirectory($dir)|Out-Null
$b=New-Object Drawing.Bitmap(410,180);$g=[Drawing.Graphics]::FromImage($b);$font=New-Object Drawing.Font('Microsoft YaHei',22)
try{$g.Clear([Drawing.Color]::Black);$g.DrawString('阮·梅',$font,[Drawing.Brushes]::White,50,7);$g.DrawString('同谐',$font,[Drawing.Brushes]::White,50,63);$g.DrawString('等级80/80',$font,[Drawing.Brushes]::White,50,123);$file=Join-Path $dir 'summary.png';$b.Save($file,[Drawing.Imaging.ImageFormat]::Png)}finally{$g.Dispose();$font.Dispose();$b.Dispose()}
$lines=Read-MarkerOcr $file;$r=ConvertFrom-RosterSummary $lines $data;if($r.id-ne'1303'-or$r.level-ne 80){throw 'Generated Chinese character summary failed'}
$b=New-Object Drawing.Bitmap(1920,1080);$g=[Drawing.Graphics]::FromImage($b);$font=New-Object Drawing.Font('Microsoft YaHei',24)
try{$g.Clear([Drawing.Color]::Black);$g.DrawString('角色',$font,[Drawing.Brushes]::White,1300,400);$g.DrawString('背包',$font,[Drawing.Brushes]::White,1550,400);$g.DrawString('UID:900000001',$font,[Drawing.Brushes]::White,25,1020);$file=Join-Path $dir 'menu.png';$b.Save($file,[Drawing.Imaging.ImageFormat]::Png)}finally{$g.Dispose();$font.Dispose();$b.Dispose()}
$lines=Read-MarkerOcr $file;$uid=Get-RosterAccountUid $lines;$entries=Get-RosterMenuEntries $lines
if($uid-ne'900000001'-or@($entries|Where-Object{(Normalize-RosterText $_.text)-ceq'角色'}).Count-ne 1-or@($entries|Where-Object{(Normalize-RosterText $_.text)-ceq'背包'}).Count-ne 1){throw ('Generated menu OCR failed: '+(ConvertTo-Json $lines -Depth 6 -Compress))}
. (Join-Path $root 'roster-navigation.ps1');. (Join-Path $root 'roster-menu.ps1')
Add-Type -AssemblyName System.Windows.Forms;Add-Type -Path (Join-Path $root 'marker-native.cs') -ReferencedAssemblies System.Drawing,System.Windows.Forms
$JobDirectory=$dir;$b=New-Object Drawing.Bitmap(1920,1080);$g=[Drawing.Graphics]::FromImage($b);$font=New-Object Drawing.Font('Microsoft YaHei',18,[Drawing.FontStyle]::Regular,[Drawing.GraphicsUnit]::Pixel)
try{
 $g.Clear([Drawing.Color]::FromArgb(24,30,45));$g.DrawString('阮·梅',$font,[Drawing.Brushes]::White,1530,127);$g.DrawString('同谐',$font,[Drawing.Brushes]::LightGray,1530,175);$g.DrawString('等级80/80',$font,[Drawing.Brushes]::White,1530,235)
 $lines=Read-RosterRegion $b @{x=1480;y=112;width=410;height=180} 'summary';$r=ConvertFrom-RosterSummary $lines $data
 if($r.id-ne'1303'-or$r.level-ne 80){throw 'Production enlarged summary OCR failed on small character labels'}
 foreach($label in @(@('详情',140),@('光锥',235),@('行迹',330),@('遗器',425),@('星魂',520))){$g.DrawString($label[0],$font,[Drawing.Brushes]::White,210,$label[1])}
 $detail=Read-RosterDetailFrame $b;if(-not$detail.valid){throw 'Production character-menu OCR failed on generated page'}
}finally{$g.Dispose();$font.Dispose();$b.Dispose()}
foreach($case in @(@('saber','毁灭','1014'),@('archer','巡猎','1015'),@('银狼LV.999','欢愉','1506'),@('星神*阿哈','欢愉','1511'))){
 $b=New-Object Drawing.Bitmap(1920,1080);$g=[Drawing.Graphics]::FromImage($b);$font=New-Object Drawing.Font('Microsoft YaHei',18,[Drawing.FontStyle]::Regular,[Drawing.GraphicsUnit]::Pixel);$pathFont=New-Object Drawing.Font('Microsoft YaHei',22,[Drawing.FontStyle]::Regular,[Drawing.GraphicsUnit]::Pixel)
 try{
  $g.Clear([Drawing.Color]::FromArgb(24,30,45));$g.TextRenderingHint=[Drawing.Text.TextRenderingHint]::AntiAliasGridFit;$g.DrawString($case[0],$font,[Drawing.Brushes]::White,1530,127);$g.DrawString($case[1],$pathFont,[Drawing.Brushes]::LightGray,1530,175)
  $g.DrawString('等级80',$font,[Drawing.Brushes]::White,1530,235);$capX=1530+$g.MeasureString('等级80',$font).Width-3;$g.DrawString('/80',$font,[Drawing.Brushes]::DimGray,$capX,235);$g.DrawString('0',$font,[Drawing.Brushes]::Gray,1850,235)
  $matched=$false;$attempts=@();foreach($strategy in @(0..5)){$mode=[int][Math]::Floor($strategy/2);$splitFields=($strategy%2-eq 1);try{$lines=Read-RosterRegion $b @{x=1480;y=112;width=410;height=180} 'summary' $mode -SplitFields:$splitFields;$r=ConvertFrom-RosterSummary $lines $data;if($r.id-ceq$case[2]-and$r.level-eq 80){$matched=$true;break}}catch{$attempts+=,@{mode=$mode;split=$splitFields;error=$_.Exception.Message;lines=$lines}}}
  if(-not$matched){Write-Output (ConvertTo-Json -InputObject $attempts -Depth 7 -Compress);throw ('Production OCR failed on catalog name/current-level fixture '+$case[2])}
 }finally{$g.Dispose();$font.Dispose();$pathFont.Dispose();$b.Dispose()}
}
Write-Output 'Roster Windows Simplified Chinese OCR passed: production detail/summary regions, dim level cap, distant icon, Latin names and star/asterisk catalog names; generated images, no game input.'
