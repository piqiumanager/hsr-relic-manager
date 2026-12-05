# Calls the real worker functions against an in-memory native double. No P/Invoke.
$ErrorActionPreference='Stop';$root=Split-Path $PSScriptRoot -Parent
Add-Type -AssemblyName System.Drawing
Add-Type -ReferencedAssemblies System.Drawing -TypeDefinition @'
using System;using System.Drawing;
public static class RelicNative {
 public static string Screen,Keys="";
 public static int RelicTabClicks;
 public static bool AcceptRelicTab=true;
 public static void ClickGrid(object w,int x,int y){
  RelicTabClicks++;
  if(Screen=="bag-other"&&AcceptRelicTab&&x==826&&y==65)Screen="bag";
 }
 public static bool HasRosterOverviewButton(Bitmap b){return Screen=="detail";}
 public static void TapNavigation(object w,string key){
  Keys+=key+",";
  if(key=="Escape"&&Screen=="grid")Screen="detail";
  else if(key=="Escape"&&(Screen=="detail"||Screen=="phone"))Screen="main";
  else if(key=="B"&&Screen=="main")Screen="bag";
 }
 public static int Clicks,Unlocks,DelayFrames;public static bool Marked,Locked,PendingMark,AcceptClick=true,AcceptUnlock=true;
 public static Bitmap Capture(object window){if(PendingMark&&DelayFrames--<=0){Marked=true;PendingMark=false;}var b=new Bitmap(40,40);using(var g=Graphics.FromImage(b))g.Clear(Marked?Color.Red:Color.Gray);return b;}
 public static Bitmap Crop(Bitmap b,int x,int y,int width,int height){return (Bitmap)b.Clone();}
 public static void ClickDiscard(object w,int x,int y){Clicks++;if(AcceptClick)PendingMark=true;}
 public static void ClickVerifiedControl(object w,int x,int y){Unlocks++;if(AcceptUnlock)Locked=!Locked;}
 public static void HoverControl(object w,int x,int y){}
 public static int RedPixels(Bitmap b){return b.GetPixel(0,0).R>200?100:0;}
}
'@
. (Join-Path $root 'marker-core.ps1');. (Join-Path $root 'live-core.ps1')
$t=$null;$e=$null;$ast=[Management.Automation.Language.Parser]::ParseFile((Join-Path $root 'live.ps1'),[ref]$t,[ref]$e)
if($e.Count){throw $e[0].Message}
foreach($f in $ast.FindAll({param($n)$n-is[Management.Automation.Language.FunctionDefinitionAst]},$true)){Invoke-Expression $f.Extent.Text}
$realAsk=${function:Ask-LiveScore}
$window=$null;$layout=@{discardRect=@{x=0;y=0;width=40;height=40};discardPoint=@(2,2);unlockRect=@{x=0;y=0;width=40;height=40}};$utf8=New-Object Text.UTF8Encoding($false);$plan=@{allowUnlockLowPotential=$true}
$JobDirectory=Join-Path $root ('work/live-executor-'+[Guid]::NewGuid().ToString('N'));[IO.Directory]::CreateDirectory($JobDirectory)|Out-Null
$template=@{set_id='117';slot='Head';mainstat='HP';pieceName='synthetic';level=12;mainstat_value=587;substats=@(@{key='ATK';value=55},@{key='SPD';value=6},@{key='CRIT DMG';value=5.1},@{key='DEF';value=16});preview_substats=@();numericFingerprint='numbers';lock=$false;discard=$false;location=''}
$script:checks=0
function Assert($condition,$label){if(-not$condition){throw $label};$script:checks++}
function Reset-Case([string]$Name){$script:case=$Name;$script:selectedTemplate=$template;$script:reads=0;$script:state=@{scanned=1;marked=0;unlocked=0;pending=0};[RelicNative]::Clicks=0;[RelicNative]::Unlocks=0;[RelicNative]::Locked=$false;[RelicNative]::Marked=$false;[RelicNative]::PendingMark=$false;[RelicNative]::DelayFrames=0;[RelicNative]::AcceptClick=$true;[RelicNative]::AcceptUnlock=$true;$script:plan.allowUnlockLowPotential=$true;$script:plan.allowEquippedDiscard=$false}
function Check-Stop {if($script:case-eq'cancel'-or($script:case-eq'cancel-during-score'-and$script:reads-gt 0)-or($script:case-eq'cancel-after-unlock'-and[RelicNative]::Unlocks-gt 0)){throw(New-Object OperationCanceledException)}}
function Check-Inventory {return $script:case-ne'left-inventory'}
function Read-Selected($b,$index){
 $script:reads++;$r=ConvertFrom-Json (ConvertTo-Json $selectedTemplate -Depth 10);$r.discard=[RelicNative]::Marked;$r.lock=[RelicNative]::Locked;$r.numericFingerprint='different pixels'
 if($r.discard){$r.lock=$null}
 switch($script:case){'locked'{$r.lock=$true};'equipped'{$r.location='equipped'};'changed-before'{$r.substats[0].value=76};'changed-after'{if($script:reads-eq 2){$r.mainstat_value=112}};'changed-after-unlock'{if($script:reads-eq 2){$r.mainstat_value=112}}};return $r
}
function Ask-LiveScore($raw,$intent){
 $action=if($plan.replacementMark){'keep'}elseif($intent-eq'verify-lock-before' -and $script:case-ne'lock-below-floor'){'lockMaxed'}elseif($raw.discard){'skip'}else{'markDiscard'}
 return @{action=$action;verified=$true;averagePotential=79.9;currentScore=81;currentLower=81;unlockFirst=$raw.lock;observation=$raw;raw=$raw}
}
Reset-Case 'success';[RelicNative]::DelayFrames=2;Mark-LiveRelic $template $template;Assert ($state.marked-eq 1-and[RelicNative]::Clicks-eq 1) 'One delayed red mark is confirmed even though the lock becomes unreadable'
Reset-Case 'full-level';$maxed=$template.Clone();$maxed.level=15;$maxed.mainstat_value=705;$script:selectedTemplate=$maxed;$bad=$false;try{Mark-LiveRelic $maxed $maxed}catch{$bad=$true};Assert ($bad-and$state.marked-eq 0-and[RelicNative]::Clicks-eq 0-and[RelicNative]::Unlocks-eq 0) 'The executor rejects a +15 before any native action'
$lockedTarget=$template.Clone();$lockedTarget.lock=$true
Reset-Case 'unlock-success';[RelicNative]::Locked=$true;$record=$lockedTarget.Clone();Mark-LiveRelic $lockedTarget $lockedTarget $record;Assert ([RelicNative]::Unlocks-eq 1-and[RelicNative]::Clicks-eq 1-and$state.unlocked-eq 1-and$state.marked-eq 1-and$record.lock-eq$false) 'Confirmed unlock followed by exactly one discard; snapshot lock is updated'
Reset-Case 'unlock-no-change';[RelicNative]::Locked=$true;[RelicNative]::AcceptUnlock=$false;Mark-LiveRelic $lockedTarget $lockedTarget
Assert ($state.pending-eq 1-and[RelicNative]::Clicks-eq 0-and[RelicNative]::Unlocks-eq 1) 'A refused unlock is recorded and never followed by a discard click'
foreach($name in @('changed-after-unlock','unauthorized-unlock','cancel-after-unlock')){Reset-Case $name;[RelicNative]::Locked=$true;if($name-eq'unauthorized-unlock'){$plan.allowUnlockLowPotential=$false};$bad=$false;try{Mark-LiveRelic $lockedTarget $lockedTarget}catch{$bad=$true};Assert ($bad-and[RelicNative]::Clicks-eq 0-and$state.marked-eq 0-and[RelicNative]::Unlocks-eq$(if($name-eq'unauthorized-unlock'){0}else{1})) ('Unlock failure never discards or retries: '+$name)}
foreach($name in @('locked','equipped','changed-before','cancel','cancel-during-score','left-inventory')){Reset-Case $name;$bad=$false;try{Mark-LiveRelic $template $template}catch{$bad=$true};Assert ($bad-and[RelicNative]::Clicks-eq 0-and$state.marked-eq 0) ('Protected preflight: '+$name)}
Reset-Case 'no-visual-change';[RelicNative]::AcceptClick=$false;$record=$template.Clone();Mark-LiveRelic $template $template $record
Assert ([RelicNative]::Clicks-eq 1-and$state.marked-eq 0-and$state.pending-eq 1-and$record.markReview-and-not$record.discard) 'Unconfirmed result stays pending with no second click'
Reset-Case 'equipped-low';$equipped=$lockedTarget.Clone();$equipped.location='live-equipped';$script:selectedTemplate=$equipped
$plan.allowEquippedDiscard=$true;[RelicNative]::Locked=$true;$record=$equipped.Clone();Mark-LiveRelic $equipped $equipped $record
Assert ($state.marked-eq 1-and[RelicNative]::Unlocks-eq 1-and$record.discard-and$record.location-eq'live-equipped') 'Equipped low relic is unlocked and marked without changing equipment placement'
Reset-Case 'changed-after';$bad=$false;try{Mark-LiveRelic $template $template}catch{$bad=$true};Assert ($bad-and[RelicNative]::Clicks-eq 1-and$state.marked-eq 0) 'Post-click changed identity rejected'
$maxed.rarity=5
Reset-Case 'lock-success';$plan.allowLockHighMaxed=$true;$script:selectedTemplate=$maxed;$record=$maxed.Clone()
Lock-LiveMaxed $maxed $record
Assert ($record.lock-and$state.lockedMaxed-eq 1-and[RelicNative]::Unlocks-eq 1-and[RelicNative]::Clicks-eq 0) 'High maxed relic locks once, verified by rereading the same relic'
Reset-Case 'lock-below-floor';$script:selectedTemplate=$maxed;$bad=$false
try{Lock-LiveMaxed $maxed $maxed.Clone()}catch{$bad=$true}
Assert ($bad-and[RelicNative]::Unlocks-eq 0-and[RelicNative]::Clicks-eq 0) 'A score recheck without lock authorization produces no click'
Reset-Case 'lock-no-change';$script:selectedTemplate=$maxed;[RelicNative]::AcceptUnlock=$false;$record=$maxed.Clone()
Lock-LiveMaxed $maxed $record
Assert (-not$record.lock-and$state.pending-eq 1-and[RelicNative]::Unlocks-eq 1) 'An unconfirmed lock is not retried nor recorded as locked'
$DataRoot=$JobDirectory;$reportId='live-20261205-010203-deadbeef';$reportDir=Join-Path (Join-Path $DataRoot 'marker-runs') $reportId
[IO.Directory]::CreateDirectory($reportDir)|Out-Null
foreach($locked in @($false,$true)){
 Reset-Case 'replacement-success';$record=$maxed.Clone();$record.lock=$locked;[RelicNative]::Locked=$locked;$script:selectedTemplate=$record
 $candidate=@{oldId='original';oldKey=(Get-MaxedVisibleRelicKey $record);newIndex=0;owner='1501';expectedLock=$locked;setId='117';slot='Head'}
 $plan.replacementMark=$true;$plan.replacementJobId=$reportId;$plan.replacements=@($candidate);$script:replacementHandled=@{}
 $raw=$record.Clone()
 Process-LiveReplacement $raw $null
 Process-LiveReplacement $raw $null
 Assert ($state.marked-eq 1-and[RelicNative]::Clicks-eq 1-and[RelicNative]::Unlocks-eq[int]$locked) 'One verified replacement is red marked once and unlocked if needed'
}
$reportLines=@(Get-Content -LiteralPath (Join-Path $reportDir 'replacement-actions.jsonl'))
Assert ($reportLines.Count-eq 2-and(ConvertFrom-Json $reportLines[0]).oldId-ceq'original') 'Verified red mark persists to the original report'
Reset-Case 'replacement-still-equipped';$record=$maxed.Clone();$record.location='live-equipped';$bad=$false
try{Mark-LiveRelic $record $record $null $candidate}catch{$bad=$true}
Assert ($bad-and[RelicNative]::Clicks-eq 0-and[RelicNative]::Unlocks-eq 0) 'Still-equipped old piece is never unlocked or marked'
$plan.replacementMark=$false;$plan.allowLockHighMaxed=$false
# Exercise the real file-based scoring handoff, including stale-response rejection.
Reset-Case 'score'
function Save-State($name,$message){if($name-eq'awaitingScore'){$req=$script:state.request;$answer=@{requestId=$(if($script:case-eq'stale-score'){'old'}else{$req.requestId});action='keep'};[IO.File]::WriteAllText((Join-Path $JobDirectory ('decision-'+$req.requestId+'.json')),(ConvertTo-Json $answer -Compress),$utf8)}}
$plan=@{characters=@()};$observation=$template.Clone();$observation._uid='synthetic'
$answer=& $realAsk $observation;Assert ($answer.action-eq'keep') 'Live scoring IPC accepted matching request'
Reset-Case 'stale-score';$bad=$false;try{& $realAsk $observation}catch{$bad=$true};Assert $bad 'Live scoring IPC rejects old response'
function Ask-LiveScore($raw){return @{action='markDiscard';verified=$true;raw=$raw.Clone();observation=$raw}}
function Mark-LiveRelic($raw){$script:state.marked++;$script:applied++}
$script:records=New-Object 'Collections.Generic.List[object]';$script:state=@{scanned=1;matched=0;marked=0;unrecognized=0;skipped=0};$script:applied=0;$PreviewOnly=$true
Process-LiveRecord $template;Assert ($script:applied-eq 0-and$script:state.matched-eq 1) 'Preview cannot apply a discard decision'
$PreviewOnly=$false;Process-LiveRecord $template;Assert ($script:applied-eq 1-and$script:state.marked-eq 1) 'Active mode applies exactly one verified discard'
function Check-Inventory([switch]$AnyTab) {return ([RelicNative]::Screen-eq'bag'-or($AnyTab-and[RelicNative]::Screen-eq'bag-other'))}
function Read-RosterGridFrame($frame){if([RelicNative]::Screen-eq'grid'){return @{cards=@(1)}}}
function Read-RosterMenuFrame($frame){return @{kind=$(if([RelicNative]::Screen-eq'phone'){'menu'}elseif([RelicNative]::Screen-eq'login'){'login'}else{'unknown'})}}
function Start-Sleep {}
foreach($case in @(@('bag',''),@('bag-other',''),@('main','B,'),@('phone','Escape,B,'),@('grid','Escape,Escape,B,'))){
    [RelicNative]::Screen=$case[0];[RelicNative]::Keys=''
    Open-LiveInventory
    Assert ((Check-Inventory -AnyTab)-and[RelicNative]::Keys-ceq$case[1]) ('Bag navigation from '+$case[0])
}
[RelicNative]::Screen='login';[RelicNative]::Keys='';$bad=$false
try{Open-LiveInventory}catch{$bad=$true}
Assert ($bad-and[RelicNative]::Keys-eq'') 'Login screen receives no input'
$layout.relicTab=@(826,65)
[RelicNative]::Screen='bag-other'; [RelicNative]::RelicTabClicks=0
Open-LiveRelicTab
Assert ([RelicNative]::Screen-eq'bag'-and[RelicNative]::RelicTabClicks-eq 1) 'An open bag on the materials page is switched to relics once'
Open-LiveRelicTab
Assert ([RelicNative]::RelicTabClicks-eq 1) 'An already open relics page receives no click'
[RelicNative]::Screen='bag-other';[RelicNative]::AcceptRelicTab=$false;$bad=$false
try{Open-LiveRelicTab}catch{$bad=$_.Exception.Message-like'*确认进入*'}
Assert ($bad-and[RelicNative]::RelicTabClicks-eq 2) 'No further action after the relic tab click fails to change the header'
function Read-LiveInventoryAccount { return $script:observedUid }
Reset-Case 'saved-account'
$script:observedUid='900000001'
Confirm-LiveInventoryAccount '900000001'
Assert (-not $state.requiresBagRead) 'A confirmed current UID permits the saved export'
foreach($current in @($null,'900000002')){
    $script:observedUid=$current
    $bad=$false
    try{Confirm-LiveInventoryAccount '900000001'}catch{$bad=$true}
    Assert ($bad-and[RelicNative]::Clicks-eq 0-and[RelicNative]::Unlocks-eq 0) 'An unreadable or different account stops before changing relics'
    Assert ([bool]$state.requiresBagRead-eq[bool]$current) 'Only a confirmed account mismatch requires a fresh export'
}
Write-Output ('Actual live worker function checks passed: '+$script:checks+'; native input is an in-memory double, real game input: 0')
