$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot -Parent
$checks=0
Add-Type -TypeDefinition @'
using System;
public static class RelicNative {
    public static int Page, Last, WheelCalls, Step, Misses;
    public static bool Stuck, FailsToRewind;
    public static void ScrollRosterGrid(object window, int delta) {
        WheelCalls++;
        if (Stuck || Misses-- > 0) return;
        if (delta > 0 && FailsToRewind) return;
        Page = delta > 0 ? 0 : Math.Min(Last, Math.Max(0, Page + Step));
    }
}
'@
$tokens=$null
$errors=$null
$ast=[Management.Automation.Language.Parser]::ParseFile((Join-Path $root 'roster.ps1'),[ref]$tokens,[ref]$errors)
if($errors.Count){throw $errors[0].Message}
foreach($f in $ast.FindAll({param($n)$n-is[Management.Automation.Language.FunctionDefinitionAst]},$true)){
    if($f.Name-in @('Move-RosterGridToTop','Test-RosterGridOverlap','Invoke-RosterTraversal','Add-RosterCharacter')){Invoke-Expression $f.Extent.Text}
}
function Assert($value,$message){if(-not$value){throw $message};$script:checks++}
function Check-Stop {
    if($script:cancelAfterScroll-and[RelicNative]::WheelCalls-gt 0){throw (New-Object OperationCanceledException('Stopped test'))}
}
function Start-Sleep {}
function Save-RosterState($status,$message){$state.state=$status}
function Wait-RosterGridPage {
    Check-Stop
    $index=[RelicNative]::Page
    $thumb=if($pages.Count-eq 1){@()}elseif($index-eq [RelicNative]::Last){@(751,930)}else{@((125+180*$index),(303+180*$index))}
    return @{cards=@($pages[$index]);top=($index-eq 0);signature=('page'+$index);thumb=@($thumb|Where-Object{$null-ne$_})}
}
function Select-RosterGridCard($card) {
    Check-Stop
    $id=if($script:repeatedCard){$pages[0][0]}else{$card}
    return @{id=[string]$id;rarity=$(if($id%4-eq 0){4}else{5});name=('Test '+$id);level=80}
}
function Reset($list) {
    $script:pages=$list
    $script:visited=@{}
    $script:characters=New-Object 'Collections.Generic.List[object]'
    $script:state=@{scanned=0;ownedFiveStar=0;pages=0}
    $script:cancelAfterScroll=$false
    $script:repeatedCard=$false
    [RelicNative]::Page=0
    [RelicNative]::Last=$list.Count-1
    [RelicNative]::WheelCalls=0
    [RelicNative]::Step=1
    [RelicNative]::Misses=0
    [RelicNative]::Stuck=$false
    [RelicNative]::FailsToRewind=$false
}
function Start-Model {Invoke-RosterTraversal (Wait-RosterGridPage)}
function Assert-Failure([string]$messagePattern,[string]$message) {
    $failed=$false
    try{Start-Model}catch{$failed=$_.Exception.Message-like $messagePattern}
    Assert $failed $message
}
foreach($start in 0..2){
    Reset @(@(1..20),@(5..24),@(9..27))
    [RelicNative]::Page=$start
    Start-Model
    Assert ($visited.Count-eq 27-and$characters.Count-eq 21-and$state.pages-eq 3) "Reads all 27 cards from starting page $start and keeps five-star members only"
}
Reset (,@(1..3));Start-Model
Assert ($visited.Count-eq 3-and[RelicNative]::WheelCalls-eq 2) 'A short first page must stay in place after both scroll checks'
Reset (,@(1..20))
Assert-Failure '*无法确认已到底部*' 'A full grid without a detected scrollbar cannot certify a motionless page'
Reset @(@(1..20),@(5..24));[RelicNative]::Misses=1
Start-Model
Assert ($visited.Count-eq 24) 'One lost scroll is retried before deciding that the list has stopped'
Reset @(@(1..20),@(5..24));[RelicNative]::Stuck=$true
Assert-Failure '*无法确认已到底部*' 'A motionless top scrollbar cannot be treated as the end'
Reset @(@(1..20),@(5..24));[RelicNative]::Page=1;[RelicNative]::FailsToRewind=$true
Assert-Failure '*已回到顶部*' 'A blocked rewind fails before selecting cards'
Assert ($visited.Count-eq 0-and[RelicNative]::WheelCalls-eq 1) 'A blocked rewind does not keep scrolling'
Reset @(@(1..20),@(17..36),@(33..48));[RelicNative]::Step=2
Assert-Failure '*相邻角色清单无法连续核对*' 'A jump over a page cannot produce a complete roster'
Reset @(@(1..20),@(5..24),(@(9..24)+@(1,25,26)))
Assert-Failure '*已离开的角色*' 'An earlier card cannot reappear after ordered overlap'
Assert (-not(Test-RosterGridOverlap @(1,2,3) @(3,2,4))) 'Partial overlap cannot hide backward movement'
Reset @(@(1..20),@(5..24));$script:repeatedCard=$true
Assert-Failure '*两张卡片读成同一角色*' 'A click stuck on one card cannot produce a complete roster'
Reset @(@(1..20),@(5..24));$script:cancelAfterScroll=$true
Assert-Failure 'Stopped test' 'Cancel stops after one scroll'
$native=[IO.File]::ReadAllText((Join-Path $root 'roster.ps1'))
Assert ($native-notmatch'DragRosterBar|ClickDiscard|Confirm-Enhancement|Mark-LiveRelic') 'Account scan cannot drag the top rail or mutate relics'
Write-Output ('Roster traversal checks passed: '+$checks+'; simulated vertical grid only.')
