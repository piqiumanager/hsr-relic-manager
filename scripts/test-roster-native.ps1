$ErrorActionPreference='Stop';$root=Split-Path $PSScriptRoot -Parent;Add-Type -AssemblyName System.Drawing;Add-Type -AssemblyName System.Windows.Forms
Add-Type -Path (Join-Path $root 'marker-native.cs') -ReferencedAssemblies System.Drawing,System.Windows.Forms
$checks=0;function Assert($v,$m){if(-not$v){throw $m};$script:checks++}
foreach($centers in @(@(490,590,690,790,890,990,1090,1190,1290,1390),@(534,636,738,840,942,1044,1146,1248,1350),@(490))){
 $b=New-Object Drawing.Bitmap(1920,1080);$g=[Drawing.Graphics]::FromImage($b);$g.Clear([Drawing.Color]::FromArgb(23,28,42));$pen=New-Object Drawing.Pen([Drawing.Color]::FromArgb(175,187,205),3)
 try{foreach($x in $centers){$g.FillEllipse([Drawing.Brushes]::DarkSlateGray,($x-34),31,68,68);$g.DrawEllipse($pen,($x-35),30,70,70)};$slots=@([RelicNative]::RosterAvatarSlots($b));Assert ($slots.Count-eq$centers.Count) 'All portrait centers detected';foreach($x in $centers){Assert (@($slots|Where-Object{[Math]::Abs($_-$x)-le 4}).Count-eq 1) 'Portrait center accuracy'}
 }finally{$pen.Dispose();$g.Dispose();$b.Dispose()}
}
$b=New-Object Drawing.Bitmap(1920,1080);try{Assert (@([RelicNative]::RosterAvatarSlots($b)).Count-eq 0) 'Blank screen has no portraits'}finally{$b.Dispose()}
$b=New-Object Drawing.Bitmap(1920,1080);$g=[Drawing.Graphics]::FromImage($b)
try{
 $g.Clear([Drawing.Color]::MidnightBlue)
 $g.FillEllipse([Drawing.Brushes]::White,41,982,48,48)
 Assert (-not[RelicNative]::HasRosterOverviewButton($b)) 'A blank bright circle cannot trigger a click'
 foreach($point in @(@(53,994),@(53,1007),@(66,1007))){$g.FillRectangle([Drawing.Brushes]::Black,$point[0],$point[1],11,11)}
 Assert ([RelicNative]::HasRosterOverviewButton($b)) 'Three dark tiles and the pale fourth tile locate the overview button'
 $g.FillRectangle([Drawing.Brushes]::Black,66,994,11,11)
 Assert (-not[RelicNative]::HasRosterOverviewButton($b)) 'A different four-dark-tile glyph is rejected'
}finally{$g.Dispose();$b.Dispose()}
. (Join-Path $root 'roster-navigation.ps1')
$b=New-Object Drawing.Bitmap(1920,1080);$g=[Drawing.Graphics]::FromImage($b)
try{
 $g.Clear([Drawing.Color]::FromArgb(30,40,62))
 foreach($y in @(262,420,578,736,894)){
  foreach($x in @(96,230,365,499)){
   $g.FillRectangle([Drawing.Brushes]::SlateBlue,($x-55),($y-130),110,106)
   $stripe=if($y-eq 262-and$x-eq 230){[Drawing.Brushes]::White}else{[Drawing.Brushes]::Goldenrod}
   $g.FillRectangle($stripe,($x-55),$y,110,2)
  }
 }
 $g.FillRectangle([Drawing.Brushes]::Silver,573,128,4,180)
 $positions=@([RelicNative]::RosterGridCards($b));$thumb=@([RelicNative]::RosterGridThumb($b))
 $page=ConvertTo-RosterGridPage $positions $thumb
 Assert ($page.top-and$page.cards.Count-eq 20) 'Five rows and four columns are read in screen order'
 Assert ($page.cards[0].x-eq 96-and$page.cards[4].bottom-eq 420) 'Positions map to each card row'
 Assert ([RelicNative]::RosterGridCardSelected($b,230,262)) 'White border confirms selection'
 Assert ([RelicNative]::RosterGridCardRarity($b,96,262)-eq 5) 'The gold card can be filtered before selecting it'
 $g.FillRectangle([Drawing.Brushes]::DimGray,170,177,120,43)
 Assert ([RelicNative]::RosterGridCardRarity($b,230,262)-eq 0) 'A white highlight without evidence is not a five-star card'
 $violet=New-Object Drawing.SolidBrush([Drawing.Color]::FromArgb(160,104,217))
 try{$g.FillRectangle($violet,310,262,110,2)}finally{$violet.Dispose()}
 Assert ([RelicNative]::RosterGridCardRarity($b,365,262)-eq 4) 'Purple rarity is identified before OCR'
 Assert (-not[RelicNative]::RosterGridCardSelected($b,96,262)) 'An unselected card cannot confirm selection'
 Assert (($thumb-join',')-ceq'128,307') 'Scrollbar thumb bounds are read independently'
 Assert (-not(ConvertTo-RosterGridPage @($positions|Select-Object -Skip 2) $thumb)) 'A missing card in a middle row invalidates the page'
 Assert (-not(ConvertTo-RosterGridPage $positions @(440,620)).top) 'A middle position cannot masquerade as the top'
 $g.FillRectangle([Drawing.Brushes]::Orange,196,157,69,71)
 Assert ([RelicNative]::RosterGridPortraitSignature($b,96,262)-cne[RelicNative]::RosterGridPortraitSignature($b,230,262)) 'Different cards at the same row have different scroll signatures'
}finally{$g.Dispose();$b.Dispose()}
Write-Output ('Roster geometry checks passed: '+$checks+'; generated images only, no native input.')
