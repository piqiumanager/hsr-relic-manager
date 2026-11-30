# Read-only game navigation, shared by account scanning and the pre-run account check.
function Test-RosterRailPosition($Left,$Right){
    $a=@($Left);$b=@($Right);if($a.Count-ne$b.Count){return $false}
    for($i=0;$i-lt$a.Count;$i++){if([Math]::Abs($a[$i]-$b[$i])-gt 4){return $false}}
    return $true
}
function Read-RosterRegion($Bitmap,$Rect,[string]$Name){
    $b=[RelicNative]::Crop($Bitmap,$Rect.x,$Rect.y,$Rect.width,$Rect.height)
    try{
        if($Name-eq'summary'){
            $g=[Drawing.Graphics]::FromImage($b);try{$g.FillRectangle([Drawing.Brushes]::Black,4,8,32,85)}finally{$g.Dispose()}
            return ,(Read-RosterMappedRegion $b @{x=0;y=0;width=$b.Width;height=$b.Height} 'summary' 0)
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
function Read-RosterCharacter {
    $last=$null
    for($retry=0;$retry-lt 6;$retry++){
        Check-Stop;$frame=[RelicNative]::Capture($window)
        try{
            $detail=Read-RosterDetailFrame $frame
            if($detail.valid){$lines=Read-RosterRegion $frame @{x=1480;y=112;width=410;height=180} 'summary'}else{$lines=$null;$last=$null}
        }finally{$frame.Dispose()}
        if(-not$lines){Start-Sleep -Milliseconds 250;continue}
        try{$item=ConvertFrom-RosterSummary $lines $data}catch{$item=$null;$parseError=$_;$last=$null}
        if($item){if($last-and$last.id-ceq$item.id-and$last.level-eq$item.level){return $item};$last=$item}
        Start-Sleep -Milliseconds 200
    }
    if(-not$lines){throw '切换角色后页面未能稳定识别，读取未完成。'}
    # The protagonist can have a custom nickname. Confirm its information text; never guess by name/path.
    Check-Stop;[RelicNative]::ClickVerifiedControl($window,243,623);Start-Sleep -Milliseconds 350
    $frame=[RelicNative]::Capture($window);try{$intro=Read-RosterRegion $frame @{x=1480;y=330;width=410;height=230} 'intro'}finally{$frame.Dispose()}
    Check-Stop;[RelicNative]::ClickVerifiedControl($window,243,155);Start-Sleep -Milliseconds 350
    if(Test-RosterTrailblazerIntro $intro){return ConvertFrom-RosterSummary $lines $data $true}
    if($parseError){throw $parseError};throw '角色名称或等级持续变化，未得到稳定结果。'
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
