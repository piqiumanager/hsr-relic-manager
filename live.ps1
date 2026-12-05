param([string]$JobDirectory,[string]$PlanPath,[string]$DataRoot='',[switch]$PreviewOnly,[switch]$Upgrade,[int]$RecoveryAttempt=0)
$ErrorActionPreference='Stop';$base=$PSScriptRoot;$utf8=New-Object Text.UTF8Encoding($false)
$statusPath=Join-Path $JobDirectory 'status.json';$stopPath=Join-Path $JobDirectory 'stop'
$state=@{kind='live';state='starting';scanned=0;matched=0;marked=0;unlocked=0;attempted=0;equippedLow=0;pending=0;upgrade=[bool]$Upgrade;confirmedSteps=0;submittedSteps=0;kept=0;passes=1;totalInspected=0;skipped=0;unrecognized=0;preview=[bool]$PreviewOnly;message='正在连接当前游戏…'}
function Save-State([string]$Name,[string]$Message){
    $script:state.state=$Name
    $script:state.message=$Message
    Write-LiveFile $statusPath (ConvertTo-Json $script:state -Depth 30 -Compress)
}
function Check-Stop {
    if((Test-Path -LiteralPath $stopPath)-or[RelicNative]::StopPressed()){throw(New-Object OperationCanceledException('已停止现场扫描。'))}
    if($plan.loadout-eq$true-and[IO.File]::Exists((Join-Path $JobDirectory 'pause'))){throw '工具已关闭，重新打开后会继续核对背包。'}
}
function Read-Region($Bitmap,$Rect,[string]$Name){$b=[RelicNative]::Crop($Bitmap,$Rect.x,$Rect.y,$Rect.width,$Rect.height);try{$file=Join-Path $JobDirectory ($Name+'.png');$b.Save($file,[Drawing.Imaging.ImageFormat]::Png);return ,(Read-MarkerOcr $file)}finally{$b.Dispose()}}
function Read-LiveInventoryHeader($Frame){
    $header=Get-LiveInventoryHeader (Read-Region $Frame $layout.header 'header')
    if($header-ne'unknown'){return $header}
    # The gold bag icon sits immediately left of the title and can be joined
    # to the small text by OCR. Re-read both labels without the icon.
    foreach($mode in @(0,1)){
        $lines=Read-RosterMappedRegion $Frame @{x=93;y=34;width=191;height=65} 'inventory-header' $mode
        $header=Get-LiveInventoryHeader $lines
        if($header-ne'unknown'){return $header}
    }
    return 'unknown'
}
function Check-Inventory([switch]$AnyTab){
    Check-Stop;$frame=[RelicNative]::Capture($window)
    try{
        $header=Read-LiveInventoryHeader $frame
        return ($header-eq'relics'-or($AnyTab-and$header-eq'other'))
    }finally{$frame.Dispose()}
}
function Open-LiveInventory {
    $triedBackpack=$false
    for($attempt=0;$attempt-lt 5;$attempt++){
        if(Check-Inventory -AnyTab){return}
        Check-Stop;$frame=[RelicNative]::Capture($window)
        try{
            $menuKind=if([RelicNative]::HasRosterOverviewButton($frame)-or(Read-RosterGridFrame $frame)){'menu'}else{(Read-RosterMenuFrame $frame).kind}
        }finally{$frame.Dispose()}
        if($menuKind-eq'login'){throw '请先进入游戏，再读取背包。'}
        Check-Stop
        if($menuKind-eq'menu'){
            [RelicNative]::TapNavigation($window,'Escape');$triedBackpack=$false
        }else{
            if($triedBackpack){break}
            [RelicNative]::TapNavigation($window,'B');$triedBackpack=$true
        }
        Start-Sleep -Milliseconds 800
    }
    if(Check-Inventory -AnyTab){return}
    throw '未能打开背包，请回到游戏主界面后点击“读取背包”。'
}
function Open-LiveRelicTab {
    if(Check-Inventory){return}
    if(-not(Check-Inventory -AnyTab)){throw '背包画面已切换，请重新读取。'}
    Check-Stop
    [RelicNative]::ClickGrid($window,$layout.relicTab[0],$layout.relicTab[1])
    for($retry=0;$retry-lt 5;$retry++){
        Start-Sleep -Milliseconds 230
        if(Check-Inventory){return}
    }
    throw '背包已经打开，但未能确认进入“遗器”页。'
}
function Read-LiveSortCaption {
    Check-Stop
    $frame=[RelicNative]::Capture($window)
    try{
        $lines=Read-RosterMappedRegion $frame $layout.sortCaption 'relic-sort-caption'
        $caption=Normalize-MarkerText (($lines|ForEach-Object{$_.text})-join'')
        if($caption-in @('等级','稀有度','获得时间','获取时间','获得日期','获取日期')){return $caption}
        throw '未识别到遗器排序栏。'
    }finally{$frame.Dispose()}
}
function Set-LiveLevelSort {
    if((Read-LiveSortCaption)-eq '等级'){return}
    Check-Stop
    [RelicNative]::ClickVerifiedControl($window,$layout.sortMethod[0],$layout.sortMethod[1])
    Start-Sleep -Milliseconds 300
    $frame=[RelicNative]::Capture($window)
    try{
        $lines=Read-RosterMappedRegion $frame $layout.sortMenu 'relic-sort-menu'
        $option=Find-UpgradeControl $lines @('等级') $layout.sortMenu
        $other=Find-UpgradeControl $lines @('稀有度') $layout.sortMenu
        if(-not$option-or-not$other){throw '未能核实遗器排序菜单中的“等级”选项。'}
    }finally{$frame.Dispose()}
    Check-Stop
    [RelicNative]::ClickVerifiedControl($window,$option.cx,$option.cy)
    Start-Sleep -Milliseconds 300
    if((Read-LiveSortCaption)-ne '等级'){throw '未能切换到遗器等级排序。'}
}
function Move-LiveInventoryToStart {
    Check-Stop
    [RelicNative]::ScrollToTop($window,700,450)
    [RelicNative]::ClickGrid($window,$layout.first[0],$layout.first[1])
    Start-Sleep -Milliseconds 350
}
function Read-LiveLevelFromFrame($Frame){
    $rect=$layout.selectedLevel
    $crop=[RelicNative]::Crop($Frame,$rect.x,$rect.y,$rect.width,$rect.height)
    try{
        $font=New-Object Drawing.Font('Microsoft YaHei UI',50,[Drawing.FontStyle]::Regular,[Drawing.GraphicsUnit]::Pixel)
        try{
            foreach($threshold in @(210,180)){
                $digits=[RelicNative]::NumericOcrImage($crop,$threshold)
                try{
                    # Windows OCR can return no result for an isolated +0. Supply a fixed label beside the actual digits.
                    $image=New-Object Drawing.Bitmap(($digits.Width+137),$digits.Height)
                    try{
                        $graphics=[Drawing.Graphics]::FromImage($image)
                        try{
                            $graphics.Clear([Drawing.Color]::White)
                            $graphics.DrawString('等级',$font,[Drawing.Brushes]::Black,16,60)
                            $graphics.DrawImageUnscaled($digits,137,0)
                        }finally{$graphics.Dispose()}
                        $file=Join-Path $JobDirectory ('sort-start-level-'+$threshold+'.png')
                        $image.Save($file,[Drawing.Imaging.ImageFormat]::Png)
                        $level=Get-LiveDisplayedLevel (Read-MarkerOcr $file)
                        if($null-ne$level){return $level}
                    }finally{$image.Dispose()}
                }finally{$digits.Dispose()}
            }
        }finally{$font.Dispose()}
    }finally{$crop.Dispose()}
    throw '未能读出第一件遗器的强化等级。'
}
function Read-LiveStartingLevel {
    Check-Stop
    $frame=[RelicNative]::Capture($window)
    try{return Read-LiveLevelFromFrame $frame}
    finally{$frame.Dispose()}
}
function Capture-LiveSortArrow {
    Check-Stop
    $frame=[RelicNative]::Capture($window);$rect=$layout.sortArrow
    try{return [RelicNative]::Crop($frame,$rect.x,$rect.y,$rect.width,$rect.height)}
    finally{$frame.Dispose()}
}
function Switch-LiveSortDirection {
    $before=Capture-LiveSortArrow
    $after=$null
    try{
        Check-Stop
        [RelicNative]::ClickVerifiedControl($window,$layout.sortDirection[0],$layout.sortDirection[1])
        Start-Sleep -Milliseconds 300
        if((Read-LiveSortCaption)-ne '等级'){throw '切换方向后未能确认遗器等级排序。'}
        Move-LiveInventoryToStart
        $after=Capture-LiveSortArrow
        if([RelicNative]::Difference($before,$after)-lt 1.5){throw '未能确认遗器排序方向已切换。'}
    }finally{
        if($after){$after.Dispose()}
        $before.Dispose()
    }
}
function Initialize-LiveInventoryPass([switch]$LowestFirst){
    Check-Stop
    $frame=[RelicNative]::Capture($window)
    try{$state.inventoryCount=Get-LiveInventoryCount (Read-Region $frame @{x=1490;y=30;width=360;height=65} 'count')}
    finally{$frame.Dispose()}
    if($state.inventoryCount-eq 0){return}
    if($LowestFirst){Set-LiveLevelSort}
    Move-LiveInventoryToStart
    if(-not$LowestFirst){return}
    $first=Read-LiveStartingLevel
    # +0 is already the minimum. With only one item there is no ordering choice.
    if($first-gt 0-and$state.inventoryCount-gt 1){
        Switch-LiveSortDirection
        $reversed=Read-LiveStartingLevel
        if($reversed-le$first){$first=$reversed}
        else{
            Switch-LiveSortDirection
            if((Read-LiveStartingLevel)-ne$first){throw '切换方向后遗器起点不一致。'}
        }
    }
    return @{first=$first;last=$null}
}
function ConvertTo-OcrDataUrl($Bitmap){
    $stream=New-Object IO.MemoryStream
    try{$Bitmap.Save($stream,[Drawing.Imaging.ImageFormat]::Png);return 'data:image/png;base64,'+[Convert]::ToBase64String($stream.ToArray())}
    finally{$stream.Dispose()}
}
function Read-Selected($Bitmap,[int]$Index,[ValidateRange(0,3)][int]$NumericMode=0){
    $banner=[RelicNative]::Crop($Bitmap,1405,192,440,165);try{if(-not[RelicNative]::FiveStarPanel($banner)){throw '当前遗器未确认为五星。'}}finally{$banner.Dispose()}
    $panel=Read-Region $Bitmap $layout.panel 'panel';$subs=Read-Region $Bitmap $layout.substats 'subs'
    $mainLines=Read-Region $Bitmap @{x=1435;y=373;width=415;height=60} 'main-label'
    if(-not(Get-LiveStatLabel (($mainLines|ForEach-Object{$_.text})-join''))){
      $crop=[RelicNative]::Crop($Bitmap,1435,373,415,60)
      try{$mask=[RelicNative]::NumericOcrImage($crop,140);try{$retry=Join-Path $JobDirectory 'main-label-retry.png';$mask.Save($retry,[Drawing.Imaging.ImageFormat]::Png);$mainLines=Read-MarkerOcr $retry}finally{$mask.Dispose()}}finally{$crop.Dispose()}
    }
    $raw=ConvertFrom-LivePanel $panel $subs $data ($layout.substats.y-$layout.panel.y) -NumbersPending -MainLines $mainLines
    $detail=[RelicNative]::Crop($Bitmap,$layout.panel.x,$layout.panel.y,$layout.panel.width,$layout.panel.height);try{$equipped=[RelicNative]::EquippedFooterState($detail);if($equipped-ne 0){$raw.location=if($equipped-eq 1){'live-equipped'}else{'live-protected-footer'}}}finally{$detail.Dispose()}
    $numericRects=@(@{x=1405;y=310;width=170;height=50;threshold=210},@{x=1765;y=397;width=90;height=45;threshold=140})
    foreach($n in 0..($raw.substats.Count+$raw.preview_substats.Count-1)){$numericRects+=@{x=1735;y=433+$n*38;width=128;height=36;threshold=$(if($n-ge$raw.substats.Count){-1}else{165})}}
    $images=@();$fallbacks=@{level=$null;main=@()}
    for($i=0;$i-lt$numericRects.Count;$i++){
        $r=$numericRects[$i];$crop=[RelicNative]::Crop($Bitmap,$r.x,$r.y,$r.width,$r.height)
        try{
            if($i-ge 2-and$r.threshold-ge 0-and$NumericMode-eq 3){$mask=[RelicNative]::MainStatOcrImage($crop,170,25,$false)}
            else{
                $threshold=$r.threshold
                if($i-ge 2-and$threshold-ge 0){if($NumericMode-eq 1){$threshold=195}elseif($NumericMode-eq 2){$threshold=135}}
                $mask=[RelicNative]::NumericOcrImage($crop,$threshold)
            }
            try{$images+=ConvertTo-OcrDataUrl $mask}finally{$mask.Dispose()}
            if($i-eq 0){
                $alternate=[RelicNative]::NumericOcrImage($crop,180);try{$fallbacks.level=ConvertTo-OcrDataUrl $alternate}finally{$alternate.Dispose()}
            }elseif($i-eq 1){
                foreach($maskRule in @(@(170,25,$true),@(190,35,$true),@(155,25,$false),@(200,20,$false))){
                    $alternate=[RelicNative]::MainStatOcrImage($crop,$maskRule[0],$maskRule[1],$maskRule[2]);try{$fallbacks.main+=ConvertTo-OcrDataUrl $alternate}finally{$alternate.Dispose()}
                }
            }
        }finally{$crop.Dispose()}
    }
    $raw.numericImages=$images
    $raw.numericFallbacks=$fallbacks
    $raw.numericMode=$NumericMode
    $sha=[Security.Cryptography.SHA256]::Create();try{$raw.numericFingerprint=[BitConverter]::ToString($sha.ComputeHash($utf8.GetBytes((($images+@($fallbacks.level)+$fallbacks.main)-join''))))}finally{$sha.Dispose()}
    $lock=[RelicNative]::Crop($Bitmap,$layout.unlockRect.x,$layout.unlockRect.y,$layout.unlockRect.width,$layout.unlockRect.height)
    $trash=[RelicNative]::Crop($Bitmap,$layout.discardRect.x,$layout.discardRect.y,$layout.discardRect.width,$layout.discardRect.height)
    try{$lockState=[RelicNative]::LockState($lock);$raw.lock=if($lockState-eq 0){$false}elseif($lockState-eq 1){$true}else{$null};$raw.discard=([RelicNative]::RedPixels($trash)-ge 7)}finally{$lock.Dispose();$trash.Dispose()}
    $raw._uid='live-'+$Index;return $raw
}
function Save-LiveEvidence($Bitmap,[string]$Stage){
    if($state.attempted-gt 8){return}
    $prefix=('evidence-'+$state.scanned+'-'+$Stage)
    foreach($entry in @(@{name='panel';rect=$layout.panel},@{name='lock';rect=$layout.unlockRect},@{name='discard';rect=$layout.discardRect})){
      $r=$entry.rect;$crop=[RelicNative]::Crop($Bitmap,$r.x,$r.y,$r.width,$r.height)
      try{$crop.Save((Join-Path $JobDirectory ($prefix+'-'+$entry.name+'.png')),[Drawing.Imaging.ImageFormat]::Png)}finally{$crop.Dispose()}
    }
}
function Ask-LiveScore($Observation,[string]$Intent='score'){
    Check-Stop
    $replacement=$plan.replacementMark-eq$true
    $request=@{requestId=[Guid]::NewGuid().ToString('N');relicId=$Observation._uid;observation=$Observation;characters=@($plan.characters);requireOwned=($plan.requireOwned-eq$true);inventoryOnly=($plan.inventoryOnly-eq$true-or$replacement);replacementMark=$replacement;allowLockHighMaxed=($plan.allowLockHighMaxed-eq$true-and-not$PreviewOnly-and-not$replacement);intent=$Intent;pass=$state.passes;upgrade=($plan.upgrade-eq$true-and-not$PreviewOnly)}
    if($plan.optimize-eq$true){$request.optimize=$true}
    if($plan.loadout-eq$true){$request.loadout=$true}
    $request.allowEquippedDiscard=($plan.allowEquippedDiscard-eq$true-and-not$PreviewOnly)
    $script:state.request=$request;[IO.File]::WriteAllText((Join-Path $JobDirectory 'request.json'),(ConvertTo-Json $request -Depth 20 -Compress),$utf8)
    if($plan.inventoryOnly-eq$true){
        Save-State 'awaitingScore' ('正在读取背包 '+$state.scanned+'/'+$state.inventoryCount+'。')
    }else{
        Save-State 'awaitingScore' ('正在评分 '+$state.scanned+'/'+$state.inventoryCount+'，已标记 '+$state.marked+'，已跳过 '+$state.skipped+'。')
    }
    $file=Join-Path $JobDirectory ('decision-'+$request.requestId+'.json');$deadline=(Get-Date).AddSeconds(45)
    while(-not(Test-Path -LiteralPath $file)){Check-Stop;if((Get-Date)-gt$deadline){throw '评分界面未响应，已停止。'};Start-Sleep -Milliseconds 60}
    Check-Stop;$answer=ConvertFrom-Json (Read-LiveFile $file);Assert-LiveDecision $request $answer ($plan.allowUnlockLowPotential-eq$true) ($plan.upgrade-eq$true-and-not$PreviewOnly) $request.allowEquippedDiscard $request.allowLockHighMaxed|Out-Null;$script:state.Remove('request')
    if($plan.loadout-eq$true-or$replacement){try{[IO.File]::Delete($file)}catch [IO.IOException]{}}
    if($answer.action-eq'stop'){throw $answer.reason};return $answer
}
function Unlock-LiveRelic($Expected,$Decision,[string]$Purpose,$Record=$null){
    $replacement=$Purpose-ceq'markReplacement'
    if($replacement){Assert-LiveReplacementTarget $Expected $Record}
    elseif($Expected.level-eq 15){throw '+15 遗器受保护。'}
    $allowEquipped=($Purpose-eq'markDiscard'-and$plan.allowEquippedDiscard-eq$true)
    if($PreviewOnly-or$Expected.lock-ne$true-or(-not$replacement-and$Decision.unlockFirst-ne$true)-or$Decision.verified-ne$true-or$Expected.discard-ne$false-or-not(Test-LiveMarkLocation $Expected.location $allowEquipped)){throw '解锁条件未核实。'}
    if($Purpose-eq'markDiscard'){if($plan.allowUnlockLowPotential-ne$true-or$Decision.action-ne'markDiscard'){throw '未授权低分解锁。'}}
    elseif($Purpose-eq'enhance'){if($plan.upgrade-ne$true-or$PreviewOnly-or$Decision.action-ne'enhance'-or-not(Test-LiveNumber $Decision.averageLower)-or$Decision.averageLower-lt 80){throw '未授权高潜力解锁强化。'}}
    elseif(-not$replacement-or$Decision.action-cne'keep'){throw '未知解锁用途。'}
    if($Purpose-eq'enhance'){$script:state.attempted++}
    Check-Stop;[RelicNative]::ClickVerifiedControl($window,($layout.unlockRect.x+[int]($layout.unlockRect.width/2)),($layout.unlockRect.y+[int]($layout.unlockRect.height/2)));[RelicNative]::HoverControl($window,1330,110)
    Check-Stop;if(-not(Check-Inventory)){throw '解锁后已离开背包。'}
    $frame=[RelicNative]::Capture($window)
    try{Save-LiveEvidence $frame 'unlocked';$same=Read-Selected $frame $state.scanned ([int]$Expected.numericMode)
      if($same.discard-ne$false-or$same.location-cne$Expected.location){throw '解锁后遗器状态改变，已停止。'}
      $verified=Ask-LiveScore $same $(if($Purpose-eq'enhance'){'verify-upgrade-unlocked'}else{'verify-unlocked'})
      if($Purpose-cin @('markDiscard','markReplacement')-and$verified.verified-eq$true-and(Test-LiveIdentity $verified.observation $Expected)-and$same.lock-ne$false){return $null}
      if($same.lock-ne$false){throw '未确认解锁状态，已停止。'}
      $expectedAction=if($replacement){'keep'}else{$Purpose}
      if($verified.action-ne$expectedAction-or$verified.verified-ne$true-or-not(Test-LiveIdentity $verified.observation $Expected)-or($Purpose-eq'enhance'-and$verified.targetLevel-ne$Decision.targetLevel)){throw '解锁后属性或评分核验不通过，已停止。'}
      $script:state.unlocked++;if($Record-and-not$replacement){$Record.lock=$false}
      $logAction=if($Purpose-eq'enhance'){'high-potential-unlock-for-upgrade-confirmed'}elseif($replacement){'replacement-unlock-confirmed'}else{'low-potential-unlock-confirmed'}
      [IO.File]::AppendAllText((Join-Path $JobDirectory 'actions.jsonl'),(ConvertTo-Json @{action=$logAction;index=$state.scanned;piece=$Expected.pieceName;level=$Expected.level} -Compress)+"`n",$utf8)
      return $verified
    }finally{$frame.Dispose()}
}
function Set-LiveMarkReview($Record,[string]$Reason){
    $script:state.pending++
    $script:state.skipped++
    $script:state.lastDecision=$Reason
    if($Record-is[Collections.IDictionary]){$Record['markReview']=$Reason}
    elseif($Record){$Record|Add-Member -NotePropertyName markReview -NotePropertyValue $Reason -Force}
    [IO.File]::AppendAllText((Join-Path $JobDirectory 'actions.jsonl'),(ConvertTo-Json @{action='discard-mark-review';index=$state.scanned;reason=$Reason} -Compress)+"`n",$utf8)
}
function Lock-LiveMaxed($Expected,$Record){
    if($PreviewOnly-or$plan.allowLockHighMaxed-ne$true-or$plan.replacementMark-eq$true-or$Expected.level-ne 15-or
        $Expected.lock-isnot[bool]-or$Expected.lock-or$Expected.discard-isnot[bool]-or$Expected.discard-or
        -not(Test-LiveMarkLocation $Expected.location $true)){throw '未授权给此遗器加锁。'}
    if(-not(Check-Inventory)){throw '加锁前已离开遗器背包。'}
    $frame=[RelicNative]::Capture($window)
    try{$fresh=Read-Selected $frame $state.scanned ([int]$Expected.numericMode)}finally{$frame.Dispose()}
    $verified=Ask-LiveScore $fresh 'verify-lock-before'
    if($verified.action-ne'lockMaxed'-or$verified.verified-ne$true-or-not(Test-LiveIdentity $verified.observation $Expected)-or
        $fresh.lock-ne$false-or$fresh.discard-ne$false-or$fresh.location-cne$Expected.location){throw '加锁前遗器身份、评分或状态改变。'}
    Check-Stop
    [RelicNative]::ClickVerifiedControl($window,($layout.unlockRect.x+[int]($layout.unlockRect.width/2)),($layout.unlockRect.y+[int]($layout.unlockRect.height/2)))
    [RelicNative]::HoverControl($window,1330,110)
    $check=$null
    for($attempt=0;$attempt-lt 3;$attempt++){
        if(-not(Check-Inventory)){throw '加锁后已离开遗器背包。'}
        $frame=[RelicNative]::Capture($window)
        try{$check=Read-Selected $frame $state.scanned ([int]$Expected.numericMode)}finally{$frame.Dispose()}
        if($check.lock-eq$true){break}
        Start-Sleep -Milliseconds 150
    }
    if($check.lock-ne$true){Set-LiveMarkReview $Record '未能确认 +15 已加锁，已保留';return}
    $after=Ask-LiveScore $check 'verify-lock-after'
    if($after.verified-ne$true-or-not(Test-LiveIdentity $after.observation $Expected)-or$check.discard-ne$false-or
        $check.location-cne$Expected.location){throw '加锁后遗器身份或状态无法核实。'}
    $Record.lock=$true
    $script:state.lockedMaxed=[int]$state.lockedMaxed+1
    $script:state.lastDecision='+15 已确认加锁'
    [IO.File]::AppendAllText((Join-Path $JobDirectory 'actions.jsonl'),(ConvertTo-Json @{
        action='high-score-maxed-lock-confirmed';index=$state.scanned;piece=$Expected.pieceName;score=$verified.currentLower
    } -Compress)+"`n",$utf8)
}
function Assert-LiveReplacementTarget($Observed,$Candidate){
    if($PreviewOnly-or$plan.replacementMark-ne$true-or$plan.replacementJobId-notmatch '^live-\d{8}-\d{6}-[a-f0-9]{8}$'-or
        -not$Candidate.oldKey-or$Observed.level-ne 15-or$Observed.location-isnot[string]-or$Observed.location-cne''-or
        $Observed.discard-isnot[bool]-or$Observed.discard-or$Observed.lock-isnot[bool]-or$Observed.lock-ne$Candidate.expectedLock-or
        $Candidate.oldKey-cne(Get-MaxedVisibleRelicKey $Observed)-or(Test-LiveUniversalSpeedProtection $Observed)){
        throw '+15 缺少已核实的换装授权。'
    }
    $allowed=@($plan.replacements | Where-Object {$_.oldId-ceq$Candidate.oldId-and$_.oldKey-ceq$Candidate.oldKey-and$_.newIndex-eq$Candidate.newIndex-and$_.expectedLock-eq$Candidate.expectedLock})
    if($allowed.Count-ne 1){throw '+15 不在已核实的替换清单中。'}
}
function Mark-LiveRelic($Observation,$Expected,$Record=$null,$Candidate=$null){
    if($Candidate){Assert-LiveReplacementTarget $Expected $Candidate}
    elseif($Expected.level-eq 15-or$plan.replacementMark-eq$true){throw '+15 遗器受保护。'}
    if($null-eq$Expected.level-or$Expected.level-lt 0-or$Expected.level-gt 15){throw '遗器等级不明，不参与标记。'}
    if(-not(Test-LiveMarkLocation $Expected.location ($plan.allowEquippedDiscard-eq$true))){throw '未授权标记此装备状态。'}
    $script:state.attempted++;Check-Stop;if(-not(Check-Inventory)){throw '已离开遗器背包。'}
    $before=[RelicNative]::Capture($window)
    try{Save-LiveEvidence $before 'before';$same=Read-Selected $before $state.scanned ([int]$Expected.numericMode)
      if($null-eq$same.lock-or$same.lock-ne$Expected.lock-or$same.discard-ne$false-or$same.location-cne$Expected.location){throw '标记前保护状态改变。'}
      $verified=Ask-LiveScore $same 'verify-before'
      $expectedAction=if($Candidate){'keep'}else{'markDiscard'}
      if($verified.action-ne$expectedAction-or$verified.verified-ne$true-or-not(Test-LiveIdentity $verified.observation $Expected)){throw '标记前遗器身份或属性改变。'}
      if($Candidate){Assert-LiveReplacementTarget $verified.observation $Candidate}
      Check-Stop
      $reference=[RelicNative]::Crop($before,$layout.discardRect.x,$layout.discardRect.y,$layout.discardRect.width,$layout.discardRect.height)
    }finally{$before.Dispose()}
    try{
      if($same.lock-eq$true){
        $verified=if($Candidate){Unlock-LiveRelic $verified.observation $verified 'markReplacement' $Candidate}
                  else{Unlock-LiveRelic $verified.observation $verified 'markDiscard' $Record}
        if(-not$verified){Set-LiveMarkReview $Record '当前遗器未确认解锁，已跳过';return}
      }
      Check-Stop
      [RelicNative]::ClickDiscard($window,$layout.discardPoint[0],$layout.discardPoint[1]);[RelicNative]::HoverControl($window,1330,110)
      $after=$null
      try{
        for($attempt=0;$attempt-lt 4;$attempt++){
          Check-Stop
          if($after){$after.Dispose();$after=$null}
          $after=[RelicNative]::Capture($window)
          $icon=[RelicNative]::Crop($after,$layout.discardRect.x,$layout.discardRect.y,$layout.discardRect.width,$layout.discardRect.height)
          try{$redMark=Test-MarkedVisual $icon $reference}finally{$icon.Dispose()}
          if($redMark){break}
          if($attempt-lt 3){Start-Sleep -Milliseconds 160}
        }
        if(-not$redMark-and-not(Check-Inventory)){throw '标记后已离开遗器背包，已停止。'}
        Save-LiveEvidence $after 'marked'
        $same=Read-Selected $after $state.scanned ([int]$Expected.numericMode)
        # A confirmed discard greys out the lock, so its state can become unreadable.
        if($same.lock-eq$true-or$same.location-cne$Expected.location){throw '弃置后遗器状态改变，已停止。'}
        $verified=Ask-LiveScore $same 'verify-after'
        if($verified.verified-ne$true-or-not(Test-LiveIdentity $verified.observation $Expected)){throw '弃置后属性核验不通过，已停止，不重复点击。'}
        if(-not$redMark-or$same.discard-ne$true){Set-LiveMarkReview $Record '游戏未确认弃置标记，已跳过';return}
      }finally{if($after){$after.Dispose()}}
      if($Record){$Record.discard=$true}
      $script:state.marked++;[IO.File]::AppendAllText((Join-Path $JobDirectory 'actions.jsonl'),(ConvertTo-Json @{action='discard-mark-confirmed';index=$state.scanned;piece=$Observation.pieceName;level=$Expected.level;metric=$(if($Expected.level-eq 15){'current'}else{'average'});score=$(if($Expected.level-eq 15){$verified.currentScore}else{$verified.averagePotential})} -Compress)+"`n",$utf8)
      if($Candidate){
        $source=Join-Path (Join-Path $DataRoot 'marker-runs') $plan.replacementJobId
        [IO.File]::AppendAllText((Join-Path $source 'replacement-actions.jsonl'),(ConvertTo-Json @{
            action='replacement-discard-confirmed';oldId=$Candidate.oldId;oldKey=$Candidate.oldKey;newIndex=$Candidate.newIndex;owner=$Candidate.owner
        } -Compress)+"`n",$utf8)
        $script:state.lastDecision='已核实并标记换下的 +15'
      }
    }finally{$reference.Dispose()}
}
function Save-Snapshot {
    if($plan.replacementMark-eq$true){return}
    if($null-eq$script:records){return};$snapshot=@{source='当前游戏画面';characters=@($plan.characters);relics=$script:records.ToArray();metadata=@{partial=($state.scanned-lt$state.inventoryCount-or$script:records.Count-lt$state.inventoryCount-or$state.unrecognized-gt 0-or$state.pending-gt 0-or$state.scanComplete-eq$false);upgradeRequested=($plan.upgrade-eq$true);pending=[int]$state.pending;screenRead=$true;inventoryCount=$state.inventoryCount;unrecognized=$state.unrecognized}}
    if($plan.accountUid){$snapshot.metadata.uid=$plan.accountUid}
    if($plan.inventoryOnly-eq$true-and-not$plan.accountUid){$snapshot.metadata.unconfirmedAccount=$true}
    Write-LiveFile (Join-Path $JobDirectory 'snapshot.json') (ConvertTo-Json $snapshot -Depth 30 -Compress)
}
function Read-LiveInventoryAccount {
    $previous=$null
    for($i=0;$i-lt 4;$i++){
        Check-Stop;$frame=[RelicNative]::Capture($window)
        try{$current=$null;try{$current=Read-RosterFooterUid $frame}catch{}}finally{$frame.Dispose()}
        if($current-and$current-ceq$previous){return $current}
        $previous=$current
        Start-Sleep -Milliseconds 200
    }
    return $null
}
function Confirm-LiveInventoryAccount([string]$ExpectedUid) {
    if ($ExpectedUid -notmatch '^\d{8,10}$') { throw '背包缺少有效 UID，请先快速读取背包。' }
    $uid = Read-LiveInventoryAccount
    if (-not $uid) { throw '未读清游戏左下角 UID。请打开遗器背包后重试。' }
    if ($uid -cne $ExpectedUid) {
        $script:state.requiresBagRead = $true
        throw '当前游戏账号与保存的背包不同，请快速读取当前账号的背包。'
    }
}
function Read-AfterEnhancement($Expected,[int]$Target){
    $lastError='强化后属性未能确认。'
    foreach($mode in @(0,1,2,3)){
        Check-Stop
        if(-not(Check-Inventory)){throw '强化后未回到背包。'}
        $frame=[RelicNative]::Capture($window)
        try{$fresh=Read-Selected $frame $state.scanned $mode}finally{$frame.Dispose()}
        $answer=Ask-LiveScore $fresh 'upgrade-after'
        if($answer.verified-ne$true){$lastError='强化后识别未通过：'+$answer.reason;continue}
        try{Assert-LiveAdvance $Expected $answer.observation $Target|Out-Null}catch{$lastError=$_.Exception.Message;continue}
        return $answer
    }
    throw $lastError
}
function Upgrade-LiveRelic($Initial,[int]$RecordIndex){
    $answer=$Initial
    for($step=0;$step-lt 6;$step++){
      Check-Stop
      if($answer.action-eq'markDiscard'){$script:state.matched++;$script:state.lastDecision=$answer.reason;Mark-LiveRelic $answer.observation $answer.observation $answer.raw;$script:records[$RecordIndex]=$answer.raw;Save-Snapshot;return}
      if($answer.action-eq'lockMaxed'){
        Lock-LiveMaxed $answer.observation $answer.raw
        $script:state.kept++
        Save-Snapshot
        return
      }
      if($answer.action-eq'keep'-and($answer.observation.level-eq 15-or$plan.loadout-eq$true-or(Test-LiveUniversalSpeedProtection $answer.observation))){$script:state.kept++;return}
      if($answer.action-ne'enhance'-or$answer.verified-ne$true){throw ('强化后未得到可执行评分：'+$answer.reason)}
      $expected=$answer.observation;$target=[int]$answer.targetLevel
      if(-not(Check-Inventory)){throw '强化前已离开背包。'}
      $frame=[RelicNative]::Capture($window)
      try{$fresh=Read-Selected $frame $state.scanned ([int]$expected.numericMode)}finally{$frame.Dispose()}
      $verified=Ask-LiveScore $fresh 'verify-upgrade'
      if($verified.action-ne'enhance'-or$verified.targetLevel-ne$target-or-not(Test-LiveIdentity $verified.observation $expected)){throw '强化前遗器属性或评分改变。'}
      if($verified.observation.lock-eq$true){$verified=Unlock-LiveRelic $verified.observation $verified 'enhance' $script:records[$RecordIndex];$script:records[$RecordIndex]=$verified.raw}
      $expected=$verified.observation
      $active=@($verified.observation.substats|ForEach-Object{@{stat=$_.key;value=$_.value}})
      $level=@{enhance=[int]$expected.level}
      Prepare-Enhancement $null $level $target $active
      Check-Stop;Confirm-Enhancement $level $target
      $answer=Read-AfterEnhancement $expected $target;$script:state.lastDecision=$answer.reason
      $script:state.confirmedSteps++;$script:records[$RecordIndex]=$answer.raw
      [IO.File]::AppendAllText((Join-Path $JobDirectory 'enhancements.jsonl'),(ConvertTo-Json @{index=$state.scanned;from=$expected.level;to=$target;observation=$answer.observation;action=$answer.action} -Depth 15 -Compress)+"`n",$utf8)
      if($plan.optimize-eq$true-and$answer.action-eq'skip'){
        $script:state.skipped++;$script:state.pending++
        Save-Snapshot;Save-State 'running' ('已核实强化至 +'+$target+'，'+$answer.reason+'。')
        return
      }
      Save-Snapshot;Save-State 'running' ('已核实强化至 +'+$target+'，平均潜力 '+[Math]::Round($answer.averagePotential,1)+'，当前分 '+[Math]::Round($answer.currentScore,1)+'。')
    }
    throw '强化步骤超过五次，已停止。'
}
function Process-LiveReplacement($Raw,$LevelOrder){
    if(-not$Raw-or$Raw.location-isnot[string]-or$Raw.location-cne''-or$Raw.discard-ne$false-or$Raw.lock-isnot[bool]){return}
    $candidates=@($plan.replacements | Where-Object {$_.setId-ceq[string]$Raw.set_id-and$_.slot-ceq$Raw.slot-and$_.expectedLock-eq$Raw.lock-and-not$script:replacementHandled[$_.oldId]})
    if(-not$candidates.Count){return}
    $answer=Ask-LiveScore $Raw
    Assert-LiveInventoryLevel $LevelOrder $answer $state.scanned
    if($answer.verified-ne$true-or$answer.observation.level-ne 15){return}
    $key=Get-MaxedVisibleRelicKey $answer.observation
    $matches=@($candidates | Where-Object {$_.oldKey-ceq$key})
    if($matches.Count-ne 1){return}
    $script:replacementHandled[$matches[0].oldId]=$true
    Mark-LiveRelic $Raw $answer.observation $answer.raw $matches[0]
}
function Process-LiveRecord($Raw,$LevelOrder){
    if($plan.replacementMark-eq$true){Process-LiveReplacement $Raw $LevelOrder;return}
    if($Raw){
      $answer=Ask-LiveScore $Raw
      if($plan.loadout-eq$true-and$answer.verified-ne$true){
        foreach($mode in 1..3){
          Check-Stop
          if(-not(Check-Inventory)){throw '重读时已离开遗器背包。'}
          $frame=[RelicNative]::Capture($window)
          $retryRaw=$null
          try{$retryRaw=Read-Selected $frame $state.scanned $mode}catch{}finally{$frame.Dispose()}
          if(-not$retryRaw){continue}
          $answer=Ask-LiveScore $retryRaw
          if($answer.verified-eq$true){$Raw=$retryRaw;break}
        }
      }
      Assert-LiveInventoryLevel $LevelOrder $answer $state.scanned
      $script:records.Add($answer.raw)
      if($answer.verified-ne$true){$script:state.unrecognized++}
      $script:state.lastDecision=$answer.reason
      if($answer.equippedLow-eq$true){$script:state.equippedLow++}
      if($answer.action-eq'markDiscard'){$script:state.matched++;if(-not$PreviewOnly){Mark-LiveRelic $Raw $answer.observation $answer.raw}}
      elseif($answer.action-eq'lockMaxed'){Lock-LiveMaxed $answer.observation $answer.raw}
      elseif($answer.action-eq'enhance'){
        if($PreviewOnly-or$plan.upgrade-ne$true){throw '未授权强化。'}
        if($script:state.noMaterials){
          $script:state.pending++;$script:state.lastDecision='强化材料不足，候选遗器留待强化'
          return
        }
        try{Upgrade-LiveRelic $answer ($script:records.Count-1);$script:restartTraversal=$true}
        catch{
          if($plan.loadout-ne$true-or$_.Exception.GetBaseException().Data['noMaterials']-ne$true){throw}
          Cancel-PreparedEnhancement
          $script:state.noMaterials=$true
          $script:state.pending++
          $script:state.lastDecision='强化材料不足，继续筛选剩余遗器'
          # The current relic may already have passed one or more checkpoints.
          $script:restartTraversal=$true
        }
      }
      elseif($answer.action-eq'skip'){
        $script:state.skipped++
        if($answer.verified-eq$true-and$answer.observation.discard-ne$true-and($answer.observation.location-ceq''-or$answer.observation.location-ceq'live-protected-footer'-or$null-eq$answer.observation.location)){$script:state.pending=[int]$script:state.pending+1}
      }
    }else{$script:records.Add(@{_uid=('live-'+$script:state.scanned);rarity=0});$script:state.skipped++;$script:state.lastDecision='非目标遗器或属性识别不完整，跳过'}
}
function Save-LiveFailure($ErrorRecord,[bool]$WillRetry=$false){
    $script:state.Remove('request');$failure=$ErrorRecord.Exception.GetBaseException();$trace=$ErrorRecord.ToString()+"`n"+$ErrorRecord.ScriptStackTrace
    try{[IO.File]::WriteAllText((Join-Path $JobDirectory 'failure.log'),$trace,$utf8)}catch{}
    try{Save-Snapshot}catch{try{[IO.File]::AppendAllText((Join-Path $JobDirectory 'failure.log'),"`n快照保存失败："+$_.Exception.Message,$utf8)}catch{}}
    if($failure-is[OperationCanceledException]){
      if($plan.loadout-eq$true){Write-LiveFile $stopPath 'stop'}
      Save-State 'stopped' $failure.Message;return 0
    }
    $message=$failure.Message
    if(-not$PreviewOnly){$message+=' 已确认标记 '+$state.marked+' 件，已核实强化 '+[int]$state.confirmedSteps+' 次。'}
    if($WillRetry){Save-State 'recovering' ($message+' 正在准备重试。')}
    else{Save-State 'failed' $message}
    return 1
}

function Invoke-LiveTraversal($LevelOrder){
    try{
    $script:records=New-Object 'Collections.Generic.List[object]';$previousGrid=$null;$previousHash='';$started=Get-Date
    $script:replacementHandled=@{}
    for($i=0;$i-lt$state.inventoryCount;$i++){
      Check-Stop;if($plan.loadout-ne$true-and((Get-Date)-$started).TotalHours-ge 3){throw '已达到本次扫描时限。'}
      if(-not(Check-Inventory)){throw '已离开遗器背包，已停止。'}
      $b=[RelicNative]::Capture($window);$state.scanned++;$state.totalInspected++
      try{
        $grid=[RelicNative]::Crop($b,70,155,1250,755);$hash=[RelicNative]::ImageHash($grid)
        try{if($previousGrid-and$hash-eq$previousHash-and[RelicNative]::Difference($grid,$previousGrid)-lt .005){throw '遗器选择未移动，已停止，请检查筛选或按键。'}}finally{$grid.Dispose()}
        $rarity=[RelicNative]::Crop($b,1405,192,440,165);try{$five=[RelicNative]::FiveStarPanel($rarity)}finally{$rarity.Dispose()}
        $raw=$null
        if($five){try{$raw=Read-Selected $b $state.scanned}catch{$state.unrecognized++;[IO.File]::AppendAllText((Join-Path $JobDirectory 'recognition-errors.jsonl'),(ConvertTo-Json @{index=$state.scanned;message=$_.Exception.GetBaseException().Message} -Compress)+"`n",$utf8);if($state.unrecognized-le 8){foreach($name in @('panel','subs','main-label')){$file=Join-Path $JobDirectory ($name+'.png');if(Test-Path -LiteralPath $file){Copy-Item -LiteralPath $file -Destination (Join-Path $JobDirectory ('unrecognized-'+$state.scanned+'-'+$name+'.png')) -Force}}}}}
      }finally{$b.Dispose()}
      $script:restartTraversal=$false;Process-LiveRecord $raw $LevelOrder
      if($plan.inventoryOnly-eq$true){
        Save-State 'running' ('已读取背包 '+$state.scanned+'/'+$state.inventoryCount+'，已跳过 '+$state.skipped+'。')
      }else{
        Save-State 'running' ('已检查 '+$state.scanned+'/'+$state.inventoryCount+'，已标记 '+$state.marked+'，已跳过 '+$state.skipped+'。'+$state.lastDecision+'。F8 停止。')
      }
      if($plan.replacementMark-eq$true-and$state.marked-ge$state.replacementTargets){break}
      if($plan.maxMarks-gt 0-and$state.marked-ge$plan.maxMarks){Save-Snapshot;Save-State 'complete' ('小批量验证完成，已标记 '+$state.marked+' 件，未分解。');return}
      if($state.scanned%50-eq 0){Save-Snapshot}
      if($script:restartTraversal){
        # Enhancement may reorder the inventory and consuming materials changes its count.
        # Restart the pass: marked items and high +15 items are terminal, so no duplicate spending.
        Save-Snapshot;$state.passes++;if($state.passes-gt 3001){throw '强化遍历次数异常，已停止。'}
        $LevelOrder=Initialize-LiveInventoryPass -LowestFirst:($null-ne$LevelOrder)
        $script:records.Clear();$state.scanned=0;$state.unrecognized=0;$state.equippedLow=0;$state.pending=0;$state.skipped=0
        if($previousGrid){$previousGrid.Dispose();$previousGrid=$null};$previousHash='';$i=-1;continue
      }
      if($state.scanned-lt$state.inventoryCount){
        # Compare against the grid AFTER marking, before sending navigation.
        # A changed discard/lock icon cannot count as movement to another slot.
        Check-Stop;$reference=[RelicNative]::Capture($window)
        try{$grid=[RelicNative]::Crop($reference,70,155,1250,755);try{if($previousGrid){$previousGrid.Dispose()};$previousGrid=[Drawing.Bitmap]$grid.Clone();$previousHash=[RelicNative]::ImageHash($grid)}finally{$grid.Dispose()}}finally{$reference.Dispose()}
        [RelicNative]::TapNavigation($window,(Get-RelicNavigationKey $i));Start-Sleep -Milliseconds 200
      }
    }
    if($plan.replacementMark-eq$true){
      $pending=$state.replacementTargets-$state.marked
      Save-State $(if($pending){'partial'}else{'complete'}) ('换下的 +15 已标记 '+$state.marked+' 件，'+$pending+' 件待复核。请在游戏中确认分解。')
      return
    }
    if($plan.loadout-eq$true){
      $recognized=@($script:records.ToArray() | Where-Object {$_.rarity-eq 5}).Count
      $state.scanComplete=$state.scanned-eq$state.inventoryCount-and$state.unrecognized-eq 0-and$recognized-eq$plan.expectedFive
      if(-not$state.scanComplete){
        Save-Snapshot
        Save-State 'recovering' ('已核对五星遗器 '+$recognized+'/'+$plan.expectedFive+'。仍有识别缺口，准备重新检查。')
        return
      }
    }
    $message=if($PreviewOnly){'读取完成，未修改遗器。'}elseif($state.noMaterials){'已检查全背包。材料不足，待强化的遗器已保留。'}elseif($state.unrecognized-or$state.pending){'仍有未识别或待复核项目，请查看明细。已标记的分解由你确认。'}else{'处理完成，分解由你确认。'}
    if($state.lockedMaxed-gt 0){$message+=' 已加锁 '+$state.lockedMaxed+' 件可用 +15。'}
    Save-Snapshot;Save-State $(if($state.unrecognized-or$state.pending){'partial'}else{'complete'}) $message
    }finally{if($previousGrid){$previousGrid.Dispose()}}
}

function Invoke-LivePass {
    Check-Stop
    Save-State 'starting' '正在连接当前游戏…'
    $window=[RelicNative]::FindGame();$layout=Get-RelicLayout1080 $window.Width $window.Height
    $data=ConvertFrom-Json ([IO.File]::ReadAllText((Join-Path $base 'source/data.json'),$utf8))
    $materialHeader=@{x=1320;y=450;width=575;height=230};$materialSlots=@{x=1330;y=650;width=565;height=295};$rulesRegion=@{x=950;y=180;width=940;height=800};$levelRow=@{x=1350;y=115;width=545;height=80}
    $state.gameSession=Get-LiveGameSession $window
    if($plan.inventoryOnly-eq$true){
        if(-not$PreviewOnly-or$Upgrade-or$plan.requireOwned-eq$true){throw '背包读取模式不允许标记或强化。'}
        $state.inventoryOnly=$true
    }else{
        if($plan.requireOwned-ne$true-or$plan.settings.scope-ne'owned'-or@($plan.characters).Count-lt 1){throw '请先勾选五星角色。'}
        if($plan.rosterDigest-cne(Get-RosterDigest '' $plan.characters)){throw '角色名单校验不通过，请重新保存。'}
        if($state.gameSession-cne$plan.gameSession){$state.requiresNewSession=$true;throw '游戏窗口已变化，重新连接后会核对原账号。'}
    }
    [RelicNative]::Activate($window)
    if($state.passes-gt 1-and-not(Check-Inventory -AnyTab)-and(Read-LiveInventoryAccount)-ceq$plan.accountUid){
        $onEnhancementScreen=$false
        try{Assert-EnhancementScreen;$onEnhancementScreen=$true}catch{}
        if($onEnhancementScreen){Cancel-PreparedEnhancement}
    }
    Open-LiveInventory
    Open-LiveRelicTab
    if($plan.inventoryOnly-eq$true){
        $uid=Read-LiveInventoryAccount
        $plan|Add-Member -NotePropertyName accountUid -NotePropertyValue $uid -Force
    }else{
        Save-State 'starting' '正在核对当前游戏账号…'
        Confirm-LiveInventoryAccount $plan.accountUid
    }
    [RelicNative]::ClickGrid($window,$layout.allTab[0],$layout.allTab[1]);Start-Sleep -Milliseconds 300
    $levelOrder=Initialize-LiveInventoryPass -LowestFirst:($plan.inventoryOnly-ne$true)
    Invoke-LiveTraversal $levelOrder
}
function Invoke-LiveWithRecovery([scriptblock]$RunPass){
    $retry=0
    for(;;){
        try{
            & $RunPass
            if($plan.loadout-ne$true-or$state.scanComplete-ne$false){return 0}
        }catch{
            $again=$plan.loadout-eq$true-and$state.requiresBagRead-ne$true-and$state.requiresNewSession-ne$true-and
                -not[IO.File]::Exists((Join-Path $JobDirectory 'pause'))-and$_.Exception.GetBaseException()-isnot[OperationCanceledException]
            $code=Save-LiveFailure $_ $again
            if(-not$again){return $code}
        }
        $delay=[int][Math]::Min(60,5*[Math]::Pow(2,[Math]::Min($retry,4)))
        $retry++
        Save-State 'recovering' ('已核实的记录已保存，将在 '+$delay+' 秒后重新检查背包。')
        try{
            for($i=0;$i-lt$delay*2;$i++){Check-Stop;Start-Sleep -Milliseconds 500}
            Check-Stop
        }catch{return (Save-LiveFailure $_)}
        foreach($key in @('scanned','inventoryCount','unrecognized','equippedLow','pending','skipped')){$state[$key]=0}
        $state.Remove('scanComplete')
        $script:records=$null
        $state.passes++
    }
}

try{
    . (Join-Path $base 'live-core.ps1')
    [IO.Directory]::CreateDirectory($JobDirectory)|Out-Null
    $state.recoveryAttempt=$RecoveryAttempt
    if($RecoveryAttempt-gt 0-and(Test-Path -LiteralPath $statusPath)){
      try{$previous=ConvertFrom-Json (Read-LiveFile $statusPath)}catch{$previous=$null}
      foreach($key in @('marked','unlocked','attempted','confirmedSteps','submittedSteps','totalInspected','kept','lockedMaxed')){
        $state[$key]=[int]$previous.$key
      }
      $state.passes=[Math]::Max(2,[int]$previous.passes+1)
    }
    if(Test-Path -LiteralPath $stopPath){throw(New-Object OperationCanceledException('已停止现场扫描。'))}
    $plan=ConvertFrom-Json (Read-LiveFile $PlanPath)
    if(($plan.upgrade-eq$true)-ne[bool]$Upgrade){throw '强化任务参数不一致。'}
    if($plan.optimize-eq$true){$state.optimize=$true}
    if($plan.loadout-eq$true){$state.loadout=$true}
    if($plan.replacementMark-eq$true){$state.replacementMark=$true;$state.replacementTargets=@($plan.replacements).Count}
    Add-Type -AssemblyName System.Drawing;Add-Type -AssemblyName System.Windows.Forms
    Add-Type -Path (Join-Path $base 'marker-native.cs') -ReferencedAssemblies System.Drawing,System.Windows.Forms
    . (Join-Path $base 'marker-core.ps1');. (Join-Path $base 'layout-1080.ps1');. (Join-Path $base 'upgrade-core.ps1');. (Join-Path $base 'enhancement-actions.ps1');. (Join-Path $base 'roster-core.ps1');. (Join-Path $base 'roster-menu.ps1');. (Join-Path $base 'roster-navigation.ps1')
    [RelicNative]::SetProcessDPIAware()|Out-Null;Initialize-MarkerOcr
    $code=Invoke-LiveWithRecovery {Invoke-LivePass}
    if($code-ne 0){exit $code}
}catch{
    $code=Save-LiveFailure $_;if($code-ne 0){exit $code}
}
