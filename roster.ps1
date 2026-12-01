param([string]$JobDirectory,[string]$DataRoot)
$ErrorActionPreference='Stop';$base=$PSScriptRoot;$utf8=New-Object Text.UTF8Encoding($false)
$state=@{kind='roster';state='starting';scanned=0;ownedFiveStar=0;pages=0;message='正在读取当前账号角色…'}
$characters=New-Object 'Collections.Generic.List[object]';$visited=@{}
function Check-Stop {if((Test-Path -LiteralPath (Join-Path $JobDirectory 'stop'))-or[RelicNative]::StopPressed()){throw(New-Object OperationCanceledException('已停止角色读取，未应用不完整名单。'))}}
function Save-RosterState([string]$Status,[string]$Message){$state.state=$Status;$state.message=$Message;[IO.File]::WriteAllText((Join-Path $JobDirectory 'status.json.tmp'),(ConvertTo-Json $state -Depth 20 -Compress),$utf8);Move-Item -LiteralPath (Join-Path $JobDirectory 'status.json.tmp') -Destination (Join-Path $JobDirectory 'status.json') -Force}
function Save-AccountRoster($Value){$file=Join-Path $DataRoot 'account-roster.json';[IO.File]::WriteAllText($file+'.tmp',(ConvertTo-Json $Value -Depth 25 -Compress),$utf8);Move-Item -LiteralPath ($file+'.tmp') -Destination $file -Force}
function Add-RosterCharacter($Item){
    if(-not$Item-or$Item.rarity-ne 5){throw '五星卡片未匹配到角色，名单未应用。'}
    if($visited.ContainsKey($Item.id)){throw '不同卡片读成同一位五星角色，名单未应用。'}
    $visited[$Item.id]=$true
    $characters.Add($Item)
    $state.scanned=$characters.Count
    $state.ownedFiveStar=$characters.Count
    Save-RosterState 'running' ('已读取五星角色 '+$characters.Count+' 位。')
}
function Move-RosterGridToTop($Page){
    if($Page.top){return $Page}
    for($i=0;$i-lt 3;$i++){
        Check-Stop;[RelicNative]::ScrollRosterGrid($window,12000);Start-Sleep -Milliseconds 450
        $next=Wait-RosterGridPage
        if($next.top){return $next}
        if($next.signature-ceq$Page.signature){break}
        $Page=$next
    }
    throw '未能确认角色清单已回到顶部，名单未应用。'
}
function Test-RosterGridCard($A,$B){
    return ($A.x-eq$B.x-and(-not$A.rarity-or-not$B.rarity-or$A.rarity-eq$B.rarity)-and[RelicNative]::SameRosterGridPortrait($A.art,$B.art))
}
function Get-RosterGridOverlap($Before,$After){
    for($count=[Math]::Min($Before.Count,$After.Count);$count-ge 1;$count--){
        $offset=$Before.Count-$count;$matches=$true
        for($i=0;$i-lt$count;$i++){
            if(-not(Test-RosterGridCard $Before[$offset+$i] $After[$i])){$matches=$false;break}
        }
        if($matches){return $count}
    }
    return 0
}
function Read-RosterGridNewCards($Page,[int]$Overlap){
    $unknown=@()
    for($i=$Overlap;$i-lt$Page.cards.Count;$i++){
        Check-Stop;$card=$Page.cards[$i]
        if($card.rarity-eq 4){continue}
        if($card.rarity-ne 5){$unknown+=,$card;continue}
        Add-RosterCharacter (Select-RosterGridCard $card)
    }
    if(-not$unknown.Count){return}
    # Once a confirmed gold card is selected, the formerly selected card exposes its colored stripe.
    $updated=Wait-RosterGridPage
    foreach($card in $unknown){
        Check-Stop
        $found=@($updated.cards|Where-Object{[Math]::Abs($_.anchor-$card.anchor)-le 7-and(Test-RosterGridCard $card $_)})
        if($found.Count-ne 1-or$found[0].rarity-notin @(4,5)){throw '有角色卡片星级未确认，名单未应用。'}
        if($found[0].rarity-eq 5){Add-RosterCharacter (Select-RosterGridCard $found[0])}
    }
}
function Invoke-RosterTraversal($Page){
    $Page=Move-RosterGridToTop $Page;$previous=$null;$moved=$false;$seenPositions=@{}
    for($pageNumber=1;$pageNumber-le 100;$pageNumber++){
        Check-Stop;$state.pages=$pageNumber;$overlap=0
        if($previous){
            $overlap=Get-RosterGridOverlap $previous.cards $Page.cards
            if(-not$overlap){throw '相邻角色清单无法连续核对，名单未应用。'}
        }
        Read-RosterGridNewCards $Page $overlap
        $stablePage=Wait-RosterGridPage
        if((Get-RosterGridOverlap $Page.cards $stablePage.cards)-ne$Page.cards.Count-or$stablePage.cards.Count-ne$Page.cards.Count){
            throw '读取时角色清单位置发生变化，名单未应用。'
        }
        if($seenPositions.ContainsKey($stablePage.signature)){throw '角色清单重复回到已读取位置，名单未应用。'}
        $seenPositions[$stablePage.signature]=$true
        $next=$stablePage
        for($attempt=0;$attempt-lt 2;$attempt++){
            Check-Stop;[RelicNative]::ScrollRosterGrid($window,-120);Start-Sleep -Milliseconds 400
            $next=Wait-RosterGridPage
            if($next.signature-cne$stablePage.signature){break}
        }
        if($next.signature-ceq$stablePage.signature){
            if($next.thumb.Count-eq 2-and$next.thumb[1]-ge 920){return}
            if(-not$moved-and$next.top-and$next.thumb.Count-eq 0-and$next.cards.Count-lt 20){return}
            throw '角色清单未能继续滚动，且无法确认已到底部。'
        }
        if($next.thumb.Count-eq 2-and$stablePage.thumb.Count-eq 2-and$next.thumb[0]-lt$stablePage.thumb[0]-2){throw '角色清单滚动方向与预期不一致。'}
        $moved=$true;$previous=$stablePage;$Page=$next
    }
    throw '角色清单滚动次数超过上限，名单未应用。'
}
try{
    [IO.Directory]::CreateDirectory($JobDirectory)|Out-Null;Save-RosterState 'starting' '正在连接游戏并读取账号角色…'
    Add-Type -AssemblyName System.Drawing;Add-Type -AssemblyName System.Windows.Forms
    Add-Type -Path (Join-Path $base 'marker-native.cs') -ReferencedAssemblies System.Drawing,System.Windows.Forms
    . (Join-Path $base 'marker-core.ps1');. (Join-Path $base 'roster-core.ps1');. (Join-Path $base 'roster-menu.ps1');. (Join-Path $base 'roster-navigation.ps1')
    [RelicNative]::SetProcessDPIAware()|Out-Null;Initialize-MarkerOcr
    $window=[RelicNative]::FindGame();if($window.Width-ne 1920-or$window.Height-ne 1080){throw '角色读取需要 1920×1080 客户区。'}
    $data=ConvertFrom-Json ([IO.File]::ReadAllText((Join-Path $base 'source/data.json'),$utf8));[RelicNative]::Activate($window)
    $page=Open-OwnedRosterGrid;$uid=Read-RosterGridAccount
    Invoke-RosterTraversal $page;Check-Stop
    if((Read-RosterGridAccount)-cne$uid){throw '读取期间账号发生变化，名单未应用。'}
    $result=@{state='complete';complete=$true;source='game-character-ocr';accountUid=$uid;characters=$characters.ToArray();visitedCount=$visited.Count;pages=$state.pages;readAt=[DateTime]::UtcNow.ToString('o');digest=(Get-RosterDigest $uid $characters.ToArray())}
    Assert-AccountRoster $result $data|Out-Null;Save-AccountRoster $result;Save-RosterState 'complete' ('已读取已有五星 '+$characters.Count+' 位，筛选与强化均只按这些角色评分。')
}catch{
    $cause=$_.Exception.GetBaseException();$status=if($cause-is[OperationCanceledException]){'stopped'}else{'failed'}
    [IO.File]::WriteAllText((Join-Path $JobDirectory 'failure.log'),($_.ToString()+"`n"+$_.ScriptStackTrace),$utf8)
    Save-AccountRoster @{state=$status;complete=$false;source='game-character-ocr';characters=$characters.ToArray();message=$cause.Message}
    Save-RosterState $status $cause.Message;if($status-eq'failed'){exit 1}
}
