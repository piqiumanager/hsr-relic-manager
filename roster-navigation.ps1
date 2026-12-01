# Read-only game navigation, shared by account scanning and the pre-run account check.
function Test-RosterRailPosition($Left,$Right){
    $a=@($Left);$b=@($Right);if($a.Count-ne$b.Count){return $false}
    for($i=0;$i-lt$a.Count;$i++){if([Math]::Abs($a[$i]-$b[$i])-gt 4){return $false}}
    return $true
}
function Read-RosterRegion($Bitmap,$Rect,[string]$Name,[int]$Mode=0,[switch]$SplitFields){
    $b=[RelicNative]::Crop($Bitmap,$Rect.x,$Rect.y,$Rect.width,$Rect.height)
    try{
        if($Name-eq'summary'){
            $g=[Drawing.Graphics]::FromImage($b);try{$g.FillRectangle([Drawing.Brushes]::Black,4,8,32,85)}finally{$g.Dispose()}
            $b.Save((Join-Path $JobDirectory 'roster-summary.png'),[Drawing.Imaging.ImageFormat]::Png)
            if(-not$SplitFields){return ,(Read-RosterMappedRegion $b @{x=0;y=0;width=$b.Width;height=$b.Height} 'summary-full' $Mode)}
            $result=@()
            foreach($field in @(@{name='name';x=0;y=0;width=340;height=55},@{name='path';x=35;y=55;width=200;height=50},@{name='level';x=0;y=105;width=340;height=75})){
                $part=Read-RosterMappedRegion $b $field ('summary-'+$field.name) $Mode;foreach($line in $part){$result+=,$line}
            }
            return ,$result
        }
        if($Name-eq'intro'){
            return ,(Read-RosterMappedRegion $b @{x=0;y=0;width=$b.Width;height=$b.Height} $Name $Mode)
        }
        $file=Join-Path $JobDirectory ('roster-'+$Name+'.png');$b.Save($file,[Drawing.Imaging.ImageFormat]::Png);return ,(Read-MarkerOcr $file)
    }finally{$b.Dispose()}
}
function Open-GameAccountMenu {
    $previous=$null;$sawMenu=$false;$escapes=0;$unknownFrames=0;$lastKind='unknown';$uidFailed=$false;$timer=[Diagnostics.Stopwatch]::StartNew()
    for($attempt=0;$attempt-lt 16;$attempt++){
        if($timer.Elapsed.TotalSeconds-ge 25){break}
        Check-Stop;$frame=[RelicNative]::Capture($window)
        try{
            $menu=Read-RosterMenuFrame $frame;$lastKind=$menu.kind;Check-Stop
            if($menu.kind-eq'login'){throw '当前停在游戏登录页，请先进入游戏主界面，再读取角色。'}
            $uid=$null
            if($menu.kind-eq'menu'){$sawMenu=$true;$unknownFrames=0}
            if($menu.rolePoint){try{$uid=Read-RosterFooterUid $frame}catch{$uidFailed=$true};Check-Stop}
            $record=@{attempt=$attempt+1;kind=$menu.kind;anchors=$menu.anchorCount;roles=$menu.roleCount;uidReadable=[bool]$uid;passes=$menu.diagnostics}
            [IO.File]::AppendAllText((Join-Path $JobDirectory 'menu-diagnostics.jsonl'),(ConvertTo-Json $record -Depth 8 -Compress)+"`n",(New-Object Text.UTF8Encoding($false)))
            if($uid-and$menu.rolePoint){
                if($previous-and$previous.accountUid-ceq$uid-and[Math]::Abs($previous.rolePoint[0]-$menu.rolePoint[0])-le 12-and[Math]::Abs($previous.rolePoint[1]-$menu.rolePoint[1])-le 12){return @{accountUid=$uid;rolePoint=$menu.rolePoint}}
                $previous=@{accountUid=$uid;rolePoint=$menu.rolePoint}
            }else{$previous=$null}
        }finally{$frame.Dispose()}
        # Never toggle a recognized phone menu closed just because OCR or its animation needs another frame.
        if(-not$sawMenu-and$lastKind-eq'unknown'){$unknownFrames++;if($unknownFrames-ge 3-and$escapes-lt 3){Check-Stop;[RelicNative]::TapNavigation($window,'Escape');$escapes++;$unknownFrames=0;Start-Sleep -Milliseconds 650;continue}}
        Start-Sleep -Milliseconds 250
    }
    if($uidFailed){throw '手机菜单已识别，但左下角 UID 未能稳定读取；未应用账号名单，请重试读取。'}
    if($sawMenu){throw '手机菜单已识别，但“角色”文字尚未稳定识别；已保留当前菜单，请重试读取。'}
    throw '尚未识别到游戏手机菜单，请停在游戏主界面后重试读取。'
}
function Assert-RosterAccount([string]$ExpectedUid){
    $menu=Open-GameAccountMenu
    if($menu.accountUid-cne$ExpectedUid){throw '当前游戏账号与已读取的五星名单不一致，请到“账号角色”重新读取。'}
    Check-Stop;[RelicNative]::TapNavigation($window,'Escape');Start-Sleep -Milliseconds 450
}
function Read-RosterDetailFrame($Frame){
    $best=@{valid=$false;anchorCount=0;anchors=@();detailPoint=$null};$passes=@()
    foreach($mode in @(0,1,2)){
        $lines=Read-RosterMappedRegion $Frame @{x=200;y=120;width=150;height=460} ('tabs-'+$mode) $mode
        $current=Get-RosterDetailState $lines;$passes+=,@{mode=$mode;anchors=$current.anchors}
        if($current.anchorCount-gt$best.anchorCount){$best=$current};if($current.valid){$best=$current;break}
    }
    [IO.File]::AppendAllText((Join-Path $JobDirectory 'detail-diagnostics.jsonl'),(ConvertTo-Json @{valid=$best.valid;anchors=$best.anchors;passes=$passes} -Depth 6 -Compress)+"`n",(New-Object Text.UTF8Encoding($false)))
    if(-not$best.valid){$Frame.Save((Join-Path $JobDirectory 'roster-detail-unrecognized.png'),[Drawing.Imaging.ImageFormat]::Png)}
    return $best
}
function Assert-RosterDetailScreen($Frame){
    if(-not(Read-RosterDetailFrame $Frame).valid){throw '角色菜单文字尚未稳定识别，未确认角色详情页。'}
}
function Wait-RosterDetailPage {
    for($retry=0;$retry-lt 8;$retry++){
        Check-Stop;$frame=[RelicNative]::Capture($window)
        try{$detail=Read-RosterDetailFrame $frame}finally{$frame.Dispose()}
        if($detail.valid){return $detail};Start-Sleep -Milliseconds 300
    }
    throw '角色详情页未能稳定识别，请查看本次角色读取记录。'
}
function Read-RosterCharacter($GridCard=$null) {
    $last=$null;$parseError=$null;$unknownSignature='';$unknownRepeats=0;$unknownObservation=$null;$unknownStable=$null
    for($retry=0;$retry-lt 12;$retry++){
        $strategy=[int][Math]::Floor($retry/2);$summaryMode=[int][Math]::Floor($strategy/2);$splitFields=($strategy%2-eq 1);Check-Stop;$frame=[RelicNative]::Capture($window)
        try{
            if($GridCard){$valid=[RelicNative]::RosterGridCardSelected($frame,$GridCard.x,$GridCard.bottom)}else{$valid=(Read-RosterDetailFrame $frame).valid}
            if($valid){$lines=Read-RosterRegion $frame @{x=1480;y=112;width=410;height=180} 'summary' $summaryMode -SplitFields:$splitFields}else{$lines=$null;$last=$null}
        }finally{$frame.Dispose()}
        if(-not$lines){$unknownRepeats=0;$unknownSignature='';Start-Sleep -Milliseconds 250;continue}
        try{$item=ConvertFrom-RosterSummary $lines $data}catch{
            $item=$null;$parseError=$_;$last=$null
            if($_.Exception.Message-like'角色名未能唯一识别*'){
                $unknownObservation=Get-RosterSummaryObservation $lines;$signature=$unknownObservation.name+'|'+$unknownObservation.path+'|'+$unknownObservation.level
                if($signature-ceq$unknownSignature){$unknownRepeats++}else{$unknownSignature=$signature;$unknownRepeats=1}
                if($unknownRepeats-ge 2){$unknownStable=@{lines=$lines;observed=$unknownObservation;mode=$summaryMode;split=$splitFields}}
            }else{$unknownRepeats=0;$unknownSignature=''}
        }
        if($item){$unknownStable=$null;$unknownRepeats=0;$unknownSignature='';if($last-and$last.id-ceq$item.id-and$last.level-eq$item.level){return $item};$last=$item}
        Start-Sleep -Milliseconds 200
    }
    if(-not$unknownStable){if(-not$lines){throw '切换角色后页面未能稳定识别，读取未完成。'};if($parseError){throw $parseError};throw '角色名称或等级持续变化，未得到稳定结果。'}
    if($GridCard){return Read-RosterGridProtagonist $GridCard $unknownStable}
    return Read-RosterProtagonistIntro $unknownStable $parseError
}
function Read-RosterProtagonistIntro($Summary,$ParseError){
    $unknownStable=$Summary
    $lines=$unknownStable.lines;$unknownObservation=$unknownStable.observed
    # The protagonist can have a custom nickname. Confirm its information text; never guess by name/path.
    Check-Stop;[RelicNative]::ClickVerifiedControl($window,243,623);Start-Sleep -Milliseconds 350
    $confirmed=$false
    try{
        foreach($mode in @(0,1,2)){
            Check-Stop;$frame=[RelicNative]::Capture($window)
            try{
                $current=Get-RosterSummaryIdentity (Read-RosterRegion $frame @{x=1480;y=112;width=410;height=180} 'summary' $unknownStable.mode -SplitFields:$unknownStable.split)
                if($current.name-cne$unknownObservation.name-or$current.path-cne$unknownObservation.path){throw '角色信息在简介核验期间发生变化，读取未完成。'}
                $intro=Read-RosterRegion $frame @{x=1480;y=330;width=410;height=230} 'intro' $mode
            }finally{$frame.Dispose()}
            if(Test-RosterTrailblazerIntro $intro $unknownObservation.path){$confirmed=$true;break}
        }
    }finally{Check-Stop;[RelicNative]::ClickVerifiedControl($window,243,155);Start-Sleep -Milliseconds 350}
    if($confirmed){return ConvertFrom-RosterSummary $lines $data $true}
    if($ParseError){throw $ParseError}
    throw '无法通过简介确认该角色为开拓者，名单未应用。'
}
function Select-RosterAvatar([int]$X){
    Check-Stop;if($X-lt 470-or$X-gt 1440){throw '头像位置超出角色顶栏。'}
    [RelicNative]::ClickVerifiedControl($window,$X,65);[RelicNative]::HoverControl($window,1450,620);Start-Sleep -Milliseconds 200
    return Read-RosterCharacter
}
function Get-RosterSlots {
    for($retry=0;$retry-lt 6;$retry++){
        Check-Stop;$frame=[RelicNative]::Capture($window)
        try{
            if((Read-RosterDetailFrame $frame).valid){$slots=@([RelicNative]::RosterAvatarSlots($frame));if($slots.Count-ge 1-and$slots.Count-le 13){return ,$slots}}
        }finally{$frame.Dispose()}
        Start-Sleep -Milliseconds 250
    }
    throw '角色顶栏或详情菜单未能稳定识别，读取未完成。'
}

function ConvertTo-RosterGridPage($Positions,$Thumb){
    if($Positions.Count-lt 2-or$Positions.Count-gt 40-or$Positions.Count%2-ne 0){return $null}
    $cards=New-Object 'Collections.Generic.List[object]'
    for($i=0;$i-lt$Positions.Count;$i+=2){
        $cards.Add(@{x=[int]$Positions[$i];bottom=[int]$Positions[$i+1]})
    }
    $rows=New-Object 'Collections.Generic.List[object]'
    foreach($card in ($cards|Sort-Object {$_.bottom})){
        if($rows.Count-eq 0-or$card.bottom-$rows[$rows.Count-1].y-gt 7){
            $rows.Add(@{y=$card.bottom;cards=(New-Object 'Collections.Generic.List[object]')})
        }
        $rows[$rows.Count-1].cards.Add($card)
    }
    if($rows.Count-gt 5){return $null}
    $ordered=@()
    for($i=0;$i-lt$rows.Count;$i++){
        $row=$rows[$i];$rowCards=@($row.cards|Sort-Object {$_.x})
        if($rowCards.Count-gt 4-or($i-lt$rows.Count-1-and$rowCards.Count-ne 4)){return $null}
        if($i-gt 0-and[Math]::Abs($row.y-$rows[$i-1].y-158)-gt 9){return $null}
        $columns=@(96,230,365,499)
        for($j=0;$j-lt$rowCards.Count;$j++){if($rowCards[$j].x-ne$columns[$j]){return $null}}
        foreach($card in $rowCards){$card.anchor=$row.y}
        $ordered+=$rowCards
    }
    $firstRowAtTop=[Math]::Abs($rows[0].y-262)-le 10
    return @{cards=$ordered;thumb=@($Thumb);top=($firstRowAtTop-and($Thumb.Count-eq 0-or$Thumb[0]-le 148))}
}
function Read-RosterGridFrame($Frame){
    $positions=@([RelicNative]::RosterGridCards($Frame));if($positions.Count-eq 0){return $null}
    $page=ConvertTo-RosterGridPage $positions @([RelicNative]::RosterGridThumb($Frame));if(-not$page){return $null}
    foreach($mode in @(0,1,2)){
        $lines=Read-RosterMappedRegion $Frame @{x=165;y=52;width=280;height=66} ('grid-title-'+$mode) $mode
        $text=Normalize-RosterText (($lines|ForEach-Object{$_.text})-join'')
        if($text-match'角色列表|角色清[单單]'){
            foreach($card in $page.cards){
                $card.rarity=[RelicNative]::RosterGridCardRarity($Frame,$card.x,$card.bottom)
                $card.art=[RelicNative]::RosterGridPortraitSignature($Frame,$card.x,$card.anchor)
            }
            $page.signature=(@($page.thumb)+@($page.cards|ForEach-Object{$_.anchor})+@($page.cards|ForEach-Object{$_.art}))-join':'
            $page.title=$text;return $page
        }
    }
    return $null
}
function Wait-RosterGridPage {
    for($attempt=0;$attempt-lt 6;$attempt++){
        Check-Stop;$frame=[RelicNative]::Capture($window)
        try{$page=Read-RosterGridFrame $frame;if($page){return $page};if($attempt-eq 5){$frame.Save((Join-Path $JobDirectory 'roster-grid-unrecognized.png'),[Drawing.Imaging.ImageFormat]::Png)}}finally{$frame.Dispose()}
        Start-Sleep -Milliseconds 280
    }
    throw '未确认左下角打开的角色清单，读取已停止。'
}
function Test-RosterOverviewEntry($Frame){
    if(-not[RelicNative]::HasRosterOverviewButton($Frame)){return $false}
    foreach($mode in @(0,1)){
        $lines=Read-RosterMappedRegion $Frame @{x=95;y=33;width=220;height=36} ('detail-title-'+$mode) $mode
        if((Normalize-RosterText (($lines|ForEach-Object{$_.text})-join''))-match'角色详情'){return $true}
    }
    $detail=Read-RosterDetailFrame $Frame
    return ($detail.valid-or$detail.anchorCount-ge 4)
}
function Open-RosterGridFromDetail {
    for($attempt=0;$attempt-lt 6;$attempt++){
        Check-Stop;$frame=[RelicNative]::Capture($window)
        try{
            $grid=Read-RosterGridFrame $frame;if($grid){return $grid}
            $ready=Test-RosterOverviewEntry $frame
        }finally{$frame.Dispose()}
        if($ready){
            Check-Stop;[RelicNative]::ClickVerifiedControl($window,65,1006);Start-Sleep -Milliseconds 350
            return Wait-RosterGridPage
        }
        Start-Sleep -Milliseconds 250
    }
    throw '未识别到角色详情左下角的四格按钮。'
}
function Read-RosterGridAccount {
    $uid=$null
    for($attempt=0;$attempt-lt 6;$attempt++){
        Check-Stop;$frame=[RelicNative]::Capture($window)
        try{
            if(-not(Read-RosterGridFrame $frame)){throw '核对账号时角色清单已关闭。'}
            try{$current=Read-RosterFooterUid $frame}catch{$current=$null}
            if($current-and$uid-ceq$current){return $current};$uid=$current
        }finally{$frame.Dispose()}
        Start-Sleep -Milliseconds 200
    }
    throw '角色清单左下角 UID 未能稳定读取，名单未应用。'
}
function Read-RosterGridHeader($Frame,[int]$Mode){
    $names=Read-RosterMappedRegion $Frame @{x=1514;y=117;width=315;height=43} 'grid-character-name' $Mode
    $name=Normalize-RosterText (($names|ForEach-Object{$_.text})-join'')
    if(-not$name){throw '五星角色名称未识别。'}
    $path=$null
    if(-not(Resolve-RosterGridIdentity @{name=$name;path=$null} $data)){
        $paths=Read-RosterMappedRegion $Frame @{x=1515;y=163;width=208;height=44} 'grid-character-path' $Mode
        try{$path=Get-RosterPath $paths}catch{}
    }
    return @{name=$name;path=$path}
}
function Read-RosterGridCharacter($Card){
    $last=$null;$lastUnknown=$null;$stableUnknown=$null
    for($attempt=0;$attempt-lt 9;$attempt++){
        Check-Stop;$frame=[RelicNative]::Capture($window)
        try{
            $identity=$null
            $mode=[int][Math]::Floor($attempt/3)
            if([RelicNative]::RosterGridCardSelected($frame,$Card.x,$Card.bottom)){
                try{$identity=Read-RosterGridHeader $frame $mode}catch{}
            }
        }finally{$frame.Dispose()}
        $item=if($identity){Resolve-RosterGridIdentity $identity $data}
        if($item-and$last-and$item.id-ceq$last.id){return $item}
        $last=$item
        if($item){$stableUnknown=$null}
        $unknown=if($identity-and$identity.path-and-not$item){$identity}
        if($unknown-and$lastUnknown-and$unknown.name-ceq$lastUnknown.name-and$unknown.path-ceq$lastUnknown.path){$stableUnknown=$unknown}
        $lastUnknown=$unknown
        Start-Sleep -Milliseconds 160
    }
    if($stableUnknown){return Read-RosterGridProtagonist $Card $stableUnknown}
    throw '五星角色名称未能稳定匹配，请查看角色读取记录。'
}
function Confirm-RosterDetailIdentity($Expected){
    for($attempt=0;$attempt-lt 6;$attempt++){
        Check-Stop;$frame=[RelicNative]::Capture($window)
        try{
            if([RelicNative]::HasRosterOverviewButton($frame)){
                $identity=$null
                try{$identity=Read-RosterGridHeader $frame ($attempt%3)}catch{}
                if($identity-and$identity.name-ceq$Expected.name-and$identity.path-ceq$Expected.path){return}
            }
        }finally{$frame.Dispose()}
        Start-Sleep -Milliseconds 220
    }
    throw '未能确认返回的是同一位五星角色，名单未应用。'
}
function Read-RosterGridProtagonist($Selected,$Identity){
    Check-Stop
    $frame=[RelicNative]::Capture($window)
    try{
        $prior=Read-RosterGridFrame $frame
        if(-not$prior-or-not[RelicNative]::RosterGridCardSelected($frame,$Selected.x,$Selected.bottom)){
            throw '核对开拓者时，原角色卡片已不在当前清单。'
        }
    }finally{$frame.Dispose()}
    Check-Stop;[RelicNative]::TapNavigation($window,'Escape');Start-Sleep -Milliseconds 350
    Confirm-RosterDetailIdentity $Identity
    Check-Stop;[RelicNative]::ClickVerifiedControl($window,243,623);Start-Sleep -Milliseconds 450
    $confirmed=$false
    try{
        for($attempt=0;$attempt-lt 6;$attempt++){
            Check-Stop;$frame=[RelicNative]::Capture($window)
            try{
                $intro=Read-RosterRegion $frame @{x=1300;y=165;width=585;height=665} 'intro' ($attempt%3)
                if(Test-RosterTrailblazerIntro $intro $Identity.path){$confirmed=$true;break}
            }finally{$frame.Dispose()}
            Start-Sleep -Milliseconds 200
        }
    }finally{Check-Stop;[RelicNative]::ClickVerifiedControl($window,243,155);Start-Sleep -Milliseconds 350}
    Confirm-RosterDetailIdentity $Identity
    if(-not$confirmed){throw '未能通过角色简介确认开拓者。'}
    $item=Resolve-RosterGridIdentity $Identity $data -Trailblazer
    $restored=Open-RosterGridFromDetail
    if($restored.signature-cne$prior.signature){throw '核对开拓者后未恢复原角色清单位置，名单未应用。'}
    return $item
}
function Select-RosterGridCard($Card){
    if($Card.rarity-ne 5){throw '卡片星级未确认为五星。'}
    Check-Stop
    $frame=[RelicNative]::Capture($window)
    try{
        $page=Read-RosterGridFrame $frame
        $matches=if($page){@($page.cards|Where-Object{$_.x-eq$Card.x-and[Math]::Abs($_.bottom-$Card.bottom)-le 7})}
        $matches=@($matches|Where-Object{$_})
        if($matches.Count-ne 1-or$matches[0].rarity-ne 5-or-not[RelicNative]::SameRosterGridPortrait($Card.art,$matches[0].art)){throw '点击前五星角色卡片已变化，读取已停止。'}
    }finally{$frame.Dispose()}
    Check-Stop
    [RelicNative]::ClickVerifiedControl($window,$Card.x,($Card.bottom-78))
    [RelicNative]::HoverControl($window,640,940);Start-Sleep -Milliseconds 300
    # Selection enlarges the white outline a few pixels. Re-locate the same row afterwards.
    $frame=[RelicNative]::Capture($window)
    try{
        $positions=@([RelicNative]::RosterGridCards($frame));$selected=$null
        for($i=0;$i-lt$positions.Count;$i+=2){
            if($positions[$i]-eq$Card.x-and[Math]::Abs($positions[$i+1]-$Card.bottom)-le 7-and[RelicNative]::RosterGridCardSelected($frame,$Card.x,$positions[$i+1])){
                $selected=@{x=$Card.x;bottom=$positions[$i+1]};break
            }
        }
    }finally{$frame.Dispose()}
    if(-not$selected){throw '点击后未确认正确角色卡片已选中，读取已停止。'}
    return Read-RosterGridCharacter $selected
}
function Open-OwnedRosterGrid {
    Check-Stop;$frame=[RelicNative]::Capture($window)
    try{
        $grid=Read-RosterGridFrame $frame;if($grid){return $grid}
        $hasOverview=[RelicNative]::HasRosterOverviewButton($frame)
    }finally{$frame.Dispose()}
    if(-not$hasOverview){
        $menu=Open-GameAccountMenu;Check-Stop
        [RelicNative]::ClickVerifiedControl($window,$menu.rolePoint[0],$menu.rolePoint[1]);Start-Sleep -Milliseconds 650
    }
    return Open-RosterGridFromDetail
}
