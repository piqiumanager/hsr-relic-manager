$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot -Parent
. (Join-Path $root 'layout-1080.ps1')
. (Join-Path $root 'marker-core.ps1')
. (Join-Path $root 'live-core.ps1')
. (Join-Path $root 'upgrade-core.ps1')
$parseErrors=$null
$ast=[Management.Automation.Language.Parser]::ParseFile((Join-Path $root 'live.ps1'),[ref]$null,[ref]$parseErrors)
if($parseErrors){throw $parseErrors[0].Message}
foreach($f in $ast.FindAll({param($node)$node-is[Management.Automation.Language.FunctionDefinitionAst]},$true)){
    . ([scriptblock]::Create($f.Extent.Text))
}

Add-Type @'
using System;
public sealed class SortFrame : IDisposable {
  public bool Ascending;
  public void Dispose() {}
}
public static class RelicNative {
  public static bool Ascending, Level, Menu, IgnoreDirection, RejectLevel;
  public static int MenuClicks, DirectionClicks, FirstClicks;
  public static SortFrame Capture(object window){return new SortFrame { Ascending=Ascending };}
  public static SortFrame Crop(SortFrame frame,int x,int y,int width,int height){return new SortFrame { Ascending=frame.Ascending };}
  public static double Difference(SortFrame a,SortFrame b){return a.Ascending==b.Ascending?0:10;}
  public static void ScrollToTop(object window,int x,int y){}
  public static void ClickGrid(object window,int x,int y){
    if(x!=136||y!=217)throw new Exception("unexpected grid position");
    FirstClicks++;
  }
  public static void ClickVerifiedControl(object window,int x,int y){
    if(x==249&&y==989){Menu=true;MenuClicks++;return;}
    if(Menu&&x==239&&y==830){Menu=false;Level=!RejectLevel;return;}
    if(Level&&x==485&&y==989){DirectionClicks++;if(!IgnoreDirection)Ascending=!Ascending;return;}
    throw new Exception("unexpected sort position");
  }
}
'@
$layout=Get-RelicLayout1080 1920 1080
$window=$null
function Check-Stop {}
function Start-Sleep {}
function Read-Region($frame,$rect,$name){return ,@(@{text=('遗器数量 '+$levels.Count+'/3000')})}
function Read-RosterMappedRegion($frame,$rect,$name){
    if($name-eq'relic-sort-caption'){return ,@(@{text=$(if([RelicNative]::Level){'等级'}else{'获得时间'})})}
    if(-not[RelicNative]::Menu){throw 'The sort menu did not open'}
    return ,@(@{text='稀有度';x=215;y=746;width=48;height=20},@{text='等级';x=217;y=820;width=44;height=20})
}
function Read-LiveLevelFromFrame($frame){
    if($null-ne$script:unreadable -and $script:unreadable){throw 'OCR failed'}
    if($frame.Ascending){return $levels[0]}
    return $levels[-1]
}
function Reset-SortModel($values,[bool]$Ascending,[bool]$Level=$true){
    $script:levels=@($values);$script:state=@{};$script:unreadable=$false
    [RelicNative]::Ascending=$Ascending;[RelicNative]::Level=$Level;[RelicNative]::Menu=$false
    [RelicNative]::MenuClicks=[RelicNative]::DirectionClicks=[RelicNative]::FirstClicks=0
    [RelicNative]::IgnoreDirection=[RelicNative]::RejectLevel=$false
}
function Assert($condition,$message){if(-not$condition){throw $message}}
function Assert-Rejected([scriptblock]$action,$message){
    try{&$action|Out-Null}catch{return}
    throw $message
}

Reset-SortModel @(0,3,9,15) $false $false
$order=Initialize-LiveInventoryPass -LowestFirst
Assert ($order.first-eq 0-and[RelicNative]::Level-and[RelicNative]::Ascending-and[RelicNative]::DirectionClicks-eq 1) 'Choose the level sort and start at +0 from a date-sorted descending inventory'
$order=Initialize-LiveInventoryPass -LowestFirst
Assert ($order.first-eq 0-and[RelicNative]::DirectionClicks-eq 1-and[RelicNative]::MenuClicks-eq 1) 'A retry or resort keeps +0 first without toggling again'

Reset-SortModel @(3,6,12,15) $true
$order=Initialize-LiveInventoryPass -LowestFirst
Assert ($order.first-eq 3-and[RelicNative]::Ascending-and[RelicNative]::DirectionClicks-eq 2) 'When there is no +0, choose the lowest remaining level'

Reset-SortModel @(0,6,15) $false
[RelicNative]::IgnoreDirection=$true
Assert-Rejected {Initialize-LiveInventoryPass -LowestFirst} 'An ignored direction control must stop initialization'
Reset-SortModel @(0,6,15) $false $false
[RelicNative]::RejectLevel=$true
Assert-Rejected {Initialize-LiveInventoryPass -LowestFirst} 'An ignored sort menu click must stop initialization'
Reset-SortModel @(0,3) $true
$script:unreadable=$true
Assert-Rejected {Initialize-LiveInventoryPass -LowestFirst} 'Unrecognized level must stop initialization'
Reset-SortModel @() $false
Assert ($null-eq(Initialize-LiveInventoryPass -LowestFirst)-and[RelicNative]::FirstClicks-eq 0) 'Empty inventory does not receive sort clicks'
Reset-SortModel @(15) $false
Assert ((Initialize-LiveInventoryPass -LowestFirst).first-eq 15-and[RelicNative]::DirectionClicks-eq 0) 'One remaining item does not require reversing'

$order=@{first=0;last=$null}
$index=0
foreach($level in @(0,0,3,15)){
    $index++
    Assert-LiveInventoryLevel $order @{verified=$true;observation=@{level=$level}} $index
}
Assert-Rejected {Assert-LiveInventoryLevel $order @{verified=$true;observation=@{level=12}} 5} 'A drop in level cannot reach the execution path'
$order=@{first=0;last=$null}
Assert-Rejected {Assert-LiveInventoryLevel $order @{verified=$true;observation=@{level=6}} 1} 'A different opening item cannot reach the execution path'
Assert ((Get-LiveDisplayedLevel @(@{text='等 级 ＋ ０'}))-eq 0) 'A spaced full-width +0 is recognized'
Assert ($null-eq(Get-LiveDisplayedLevel @(@{text='等级 +15 → +3'}))) 'A level projection is not mistaken for an inventory level'

function Save-State($name,$message){$script:state.state=$name}
function Save-LiveFailure($errorRecord,[bool]$retry){return 1}
$JobDirectory=Join-Path $root ('work/sort-recovery-'+[Guid]::NewGuid().ToString('N'))
$script:plan=@{loadout=$true}
Reset-SortModel @(0,3,12,15) $true
$script:state.passes=1;$script:attempts=0
$exit=Invoke-LiveWithRecovery {
    $script:attempts++
    $startingOrder=Initialize-LiveInventoryPass -LowestFirst
    Assert ($startingOrder.first-eq 0-and[RelicNative]::Ascending) 'A recovered pass begins at +0 even if the game reverted the sort'
    if($attempts-eq 1){
        [RelicNative]::Ascending=$false
        throw 'Simulated navigation failure'
    }
    $script:state.scanComplete=$true
}
Assert ($exit-eq 0-and$attempts-eq 2-and[RelicNative]::DirectionClicks-eq 1) 'The production recovery loop re-verifies the sort'

function Ask-LiveScore($raw){
    return @{verified=$true;action='markDiscard';observation=@{level=3};raw=$raw}
}
function Mark-LiveRelic{ $script:marked++ }
$script:records=New-Object 'Collections.Generic.List[object]'
$script:marked=0;$script:state.scanned=2
Assert-Rejected {Process-LiveRecord @{rarity=5} @{first=0;last=6}} 'An out-of-order relic must not reach the mark operation'
Assert ($marked-eq 0-and$records.Count-eq 0) 'An out-of-order result has no side effect'
Write-Output 'Inventory order regression passed: +0 first, lowest remaining, verified direction, early rejection, and recovery. Game input: 0.'
