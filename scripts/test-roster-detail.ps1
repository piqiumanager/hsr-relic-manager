$ErrorActionPreference='Stop';$root=Split-Path $PSScriptRoot -Parent;$checks=0
. (Join-Path $root 'roster-core.ps1');. (Join-Path $root 'roster-navigation.ps1');. (Join-Path $root 'roster-menu.ps1')
$JobDirectory=Join-Path $root ('work/detail-'+[Guid]::NewGuid().ToString('N'));[IO.Directory]::CreateDirectory($JobDirectory)|Out-Null
Add-Type -AssemblyName System.Drawing
Add-Type -ReferencedAssemblies System.Drawing -TypeDefinition @'
using System;using System.Drawing.Imaging;
public sealed class DetailFrame:IDisposable {public void Dispose(){} public void Save(string p,ImageFormat f){}}
public static class RelicNative {
 public static int Captures,Clicks;
 public static DetailFrame Capture(object w){Captures++;return new DetailFrame();}
 public static int[] RosterAvatarSlots(object b){return new int[]{630,730};}
 public static void ClickVerifiedControl(object w,int x,int y){Clicks++;}
}
'@
function Assert($v,$name){if(-not$v){throw $name};$script:checks++}
function Line($text,$cy){return @{text=$text;x=208;y=$cy-12;width=66;height=24}}
$top=@((Line '． 详 情 一 乛' 155),(Line 'V 光 锥' 250),(Line '． 行 迹' 345))
Assert (Get-RosterDetailState $top).valid 'Three spatial anchors identify detail page even when lower OCR lines are missing'
Assert ((Get-RosterDetailState $top).anchorCount-eq 3) 'Duplicate decorations do not add anchors'
Assert (Get-RosterDetailState @($top+(Line '遗 器' 440)+(Line '星 魂' 535))).valid 'All five visible menu labels accepted'
Assert (-not(Get-RosterDetailState @($top[0],$top[1])).valid) 'Two labels alone cannot establish page identity'
Assert (-not(Get-RosterDetailState @((Line '光锥' 250),(Line '行迹' 345),(Line '遗器' 440))).valid) 'Details entry must be positively located before clicking'
Assert (-not(Get-RosterDetailState @((Line '详情' 250),(Line '光锥' 345),(Line '行迹' 440))).valid) 'Wrong vertical layout rejected'
$wrong=@($top|ForEach-Object{$v=$_.Clone();$v.x=1400;$v});Assert (-not(Get-RosterDetailState $wrong).valid) 'The same labels elsewhere on screen are insufficient'
$wrong=@($top|ForEach-Object{$v=$_.Clone();$v.x=[double]::NaN;$v});Assert (-not(Get-RosterDetailState $wrong).valid) 'Invalid OCR geometry rejected'
Assert (-not(Get-RosterDetailState @(@{text='详情 光锥 行迹';x=208;y=143;width=140;height=24})).valid) 'A sentence containing menu labels cannot impersonate their rows'
Assert (-not(Get-RosterDetailState @(@{text='详情'},@{text='光锥'},@{text='行迹'})).valid) 'Missing OCR geometry rejected'
function Start-Sleep {}
function Check-Stop {if($script:cancel){throw(New-Object OperationCanceledException('Stopped detail model'))}}
function Read-RosterMappedRegion($b,$r,$n,$mode){$script:modes+=,$mode;if($mode-eq 0){return ,@($top[0],$top[1])};return ,$top}
$script:cancel=$false;$script:modes=@();$detail=Read-RosterDetailFrame (New-Object DetailFrame)
Assert ($detail.valid-and($script:modes-join',')-ceq'0,1') 'Contrast fallback is tried when enlarged raw OCR lacks anchors'
Assert ($detail.detailPoint[0]-eq 241-and$detail.detailPoint[1]-eq 155) 'Observed detail text maps to its real game click point'
function Read-RosterDetailFrame($b){return @{valid=([RelicNative]::Captures-gt$script:invalidFrames);detailPoint=@(241,155)}}
[RelicNative]::Captures=0;$script:invalidFrames=2;$detail=Wait-RosterDetailPage
Assert ($detail.valid-and[RelicNative]::Captures-eq 3) 'Opening animation is retried before page entry fails'
Assert ([RelicNative]::Clicks-eq 0) 'Waiting and verification do not click unknown pages'
[RelicNative]::Captures=0;$script:invalidFrames=100;$bad=$false;try{Wait-RosterDetailPage}catch{$bad=$true};Assert ($bad-and[RelicNative]::Captures-eq 8) 'Unrecognized page has a bounded failure'
[RelicNative]::Captures=0;$script:cancel=$true;$bad=$false;try{Wait-RosterDetailPage}catch{$bad=$_.Exception-is[OperationCanceledException]};Assert ($bad-and[RelicNative]::Captures-eq 0) 'Stop is honored before capture or input';$script:cancel=$false
$data=ConvertFrom-Json ([IO.File]::ReadAllText((Join-Path $root 'source/data.json')))
function Read-RosterRegion($b,$r,$n){return ,@(@{text='阮·梅';y=15},@{text='同谐';y=63},@{text=$(if($script:badSummaryFrames-contains[RelicNative]::Captures){'unreadable'}else{'等级80/80'});y=130})}
[RelicNative]::Captures=0;$script:invalidFrames=0;$script:badSummaryFrames=@(2);$character=Read-RosterCharacter
Assert ($character.id-ceq'1303'-and[RelicNative]::Captures-eq 4) 'A bad summary breaks the consecutive confirmation sequence'
$script:badSummaryFrames=@()
[RelicNative]::Captures=0;$script:invalidFrames=1;$character=Read-RosterCharacter
Assert ($character.id-ceq'1303'-and[RelicNative]::Captures-eq 3) 'A transient detail OCR miss during character switching is retried, then two stable summaries are required'
[RelicNative]::Captures=0;$script:invalidFrames=1;$slots=Get-RosterSlots
Assert ($slots.Count-eq 2-and[RelicNative]::Captures-eq 2) 'Portrait detection retries a transient page OCR miss'
Assert ([RelicNative]::Clicks-eq 0) 'Read-only recognition tests never invoke native game input'
Write-Output ('Roster detail checks passed: '+$checks+'; page geometry, missing lower OCR lines, transition retries and stop; actual game input: 0.')
