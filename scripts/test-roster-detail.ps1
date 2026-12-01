$ErrorActionPreference='Stop';$root=Split-Path $PSScriptRoot -Parent;$checks=0
. (Join-Path $root 'roster-core.ps1');. (Join-Path $root 'roster-navigation.ps1');. (Join-Path $root 'roster-menu.ps1')
$JobDirectory=Join-Path $root ('work/detail-'+[Guid]::NewGuid().ToString('N'));[IO.Directory]::CreateDirectory($JobDirectory)|Out-Null
Add-Type -AssemblyName System.Drawing
Add-Type -ReferencedAssemblies System.Drawing -TypeDefinition @'
using System;using System.Drawing.Imaging;
public sealed class DetailFrame:IDisposable {public void Dispose(){} public void Save(string p,ImageFormat f){}}
public static class RelicNative {
 public static int Captures,Clicks,Screen;public static bool Info;
 public static DetailFrame Capture(object w){Captures++;return new DetailFrame();}
 public static int[] RosterAvatarSlots(object b){return new int[]{630,730};}
 public static void ClickVerifiedControl(object w,int x,int y){Clicks++;Info=y==623;Screen=y==1006?0:y==623?2:1;}
 public static void TapNavigation(object w,string key){if(key=="Escape")Screen=1;}
 public static bool HasRosterOverviewButton(object b){return Screen==1;}
 public static bool RosterGridCardSelected(object b,int x,int y){return Screen==0;}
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
function Read-RosterRegion($b,$r,$n,$mode=0,[switch]$SplitFields){
 if($n-eq'intro'){return ,@(@{text=$(if($script:validProtagonistIntro){'角色简介 登上星穹列车，星核带来的危机'}else{'角色简介 再次登上命运的舞台，谁是阿哈？我才是阿哈！'})})}
 return ,@(@{text=$(if($script:changeInfoHeader-and[RelicNative]::Info){'另一个昵称'}elseif($script:nameRecoversInContrast-and$mode-eq 0){'阮每'}elseif($script:customProtagonist){'示例昵称'}else{'阮·梅'});y=15},@{text=$(if($script:customProtagonist){'记忆'}else{'同谐'});y=63},@{text=$(if($script:badSummaryFrames-contains[RelicNative]::Captures){'unreadable'}elseif($script:customProtagonist){'等级80左0'}else{'等级80/80'});y=130})
}
[RelicNative]::Captures=0;$script:invalidFrames=0;$script:badSummaryFrames=@(2);$character=Read-RosterCharacter
Assert ($character.id-ceq'1303'-and[RelicNative]::Captures-eq 4) 'A bad summary breaks the consecutive confirmation sequence'
$script:badSummaryFrames=@()
[RelicNative]::Captures=0;$script:invalidFrames=1;$character=Read-RosterCharacter
Assert ($character.id-ceq'1303'-and[RelicNative]::Captures-eq 3) 'A transient detail OCR miss during character switching is retried, then two stable summaries are required'
[RelicNative]::Captures=0;$script:invalidFrames=1;$slots=Get-RosterSlots
Assert ($slots.Count-eq 2-and[RelicNative]::Captures-eq 2) 'Portrait detection retries a transient page OCR miss'
Assert ([RelicNative]::Clicks-eq 0) 'Read-only recognition tests never invoke native game input'
$script:nameRecoversInContrast=$true;$script:invalidFrames=0;[RelicNative]::Captures=0;$character=Read-RosterCharacter
Assert ($character.id-ceq'1303'-and[RelicNative]::Captures-eq 6-and[RelicNative]::Clicks-eq 0) 'Whole/field contrast methods are tried before an ordinary OCR miss enters protagonist verification';$script:nameRecoversInContrast=$false
$script:customProtagonist=$true;$script:validProtagonistIntro=$true;$script:invalidFrames=0;[RelicNative]::Captures=0
$character=Read-RosterCharacter
Assert ($character.id-ceq'8007'-and$character.level-eq 80-and[RelicNative]::Captures-eq 13) 'Two stable custom-name observations plus verified introduction identify only the observed protagonist form'
Assert ([RelicNative]::Clicks-eq 2) 'Protagonist verification opens information and returns to details'
$script:changeInfoHeader=$true;[RelicNative]::Captures=0;[RelicNative]::Clicks=0;$bad=$false;try{Read-RosterCharacter}catch{$bad=$_.Exception.Message-match'简介核验期间'}
Assert ($bad-and[RelicNative]::Clicks-eq 2) 'Information from a switched character cannot validate the previous name';$script:changeInfoHeader=$false
$script:validProtagonistIntro=$false;[RelicNative]::Captures=0;[RelicNative]::Clicks=0;$bad=$false;try{Read-RosterCharacter}catch{$bad=$true}
Assert ($bad-and[RelicNative]::Clicks-eq 2) 'Unknown names with unrelated introductions are never guessed as the protagonist'
$script:customProtagonist=$false;$script:badSummaryFrames=@(1..12);[RelicNative]::Captures=0;[RelicNative]::Clicks=0;$bad=$false;try{Read-RosterCharacter}catch{$bad=$true}
Assert ($bad-and[RelicNative]::Clicks-eq 0) 'Unreadable current level fails without opening irrelevant information tabs'
function Read-RosterGridFrame($frame){if([RelicNative]::Screen-eq 0){return @{signature='fixture-grid'}}}
function Read-RosterGridHeader($frame,$mode){
    if([RelicNative]::Screen-ne 1){throw 'The profile tab has no character header'}
    return @{name='示例昵称';path='记忆'}
}
[RelicNative]::Screen=0
[RelicNative]::Clicks=0
$script:validProtagonistIntro=$true
$character=Read-RosterGridProtagonist @{x=96;bottom=262} @{name='示例昵称';path='记忆'}
Assert ($character.id-ceq'8007'-and[RelicNative]::Screen-eq 0-and[RelicNative]::Clicks-eq 3) 'The grid confirms the nickname before and after the headerless profile tab, then restores the list'
Write-Output ('Roster detail checks passed: '+$checks+'; page geometry, missing lower OCR lines, transition retries and stop; actual game input: 0.')
