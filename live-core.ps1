# Live screen parsing. Unknown identity, rarity or state never authorizes a mark.
function Get-LiveStatLabel([string]$Text){
    $text=Normalize-MarkerText $Text
    foreach($key in @($script:MarkerStatNames.Keys|Sort-Object {$script:MarkerStatNames[$_].Length} -Descending)){$label=$script:MarkerStatNames[$key];if($text.Contains($label)){if($key-in @('HP%','ATK%','DEF%')){$key=$key.TrimEnd('%')};return $key}}
    foreach($entry in @(@('物理','Physical'),@('火','Fire'),@('冰','Ice'),@('雷','Lightning'),@('风','Wind'),@('量子','Quantum'),@('虚数','Imaginary'))){if($text.Contains($entry[0]+'属性伤害')){return $entry[1]+' DMG Boost'}}
    return $null
}
function ConvertFrom-LivePanel($Panel,$Subs,$Data,[double]$SubstatsTop,[switch]$NumbersPending,$MainLines=$null){
    $full=Normalize-MarkerText (($Panel|ForEach-Object{$_.text})-join'')
    $matches=@()
    foreach($set in $Data.pieceNames.PSObject.Properties){foreach($part in $set.Value.PSObject.Properties){if($full.Contains((Normalize-MarkerText ([string]$part.Value)))){$matches+=,@{setId=$set.Name;part=$part.Name;piece=[string]$part.Value}}}}
    if($matches.Count-ne 1){throw '未能唯一识别遗器单件名称。'}
    $piece=$matches[0];$setName=[string]$Data.sets.($piece.setId).name
    if(-not$full.Contains((Normalize-MarkerText $setName))){throw '未识别到对应套装名称。'}
    $head=@($Panel|Where-Object{$_.y-lt$SubstatsTop});$text=Normalize-MarkerText (($head|ForEach-Object{$_.text})-join'')
    $levels=@([regex]::Matches($text,'(?<![0-9])\+([0-9]{1,2})(?![0-9.])')|ForEach-Object{[int]$_.Groups[1].Value}|Select-Object -Unique)
    if($levels.Count-ne 1-or$levels[0]-gt 15){if($NumbersPending){$levels=@(-1)}else{throw '未能唯一识别强化等级。'}}
    $mains=@($head|ForEach-Object{Get-StatObservation $_.text}|Where-Object{$null-ne$_})
    if($NumbersPending){$mains=@($head|Where-Object{$_.y-ge($SubstatsTop-55)}|ForEach-Object{$label=Get-LiveStatLabel $_.text;if($label){@{stat=$label;value=0}}})}
    if($NumbersPending-and$null-ne$MainLines){$label=Get-LiveStatLabel (($MainLines|ForEach-Object{$_.text})-join'');$mains=@();if($label){$mains=@(@{stat=$label;value=0})}}
    if($NumbersPending-and$mains.Count-eq 0-and$piece.part-in @('Head','Hands')){$mains=@(@{stat=$(if($piece.part-eq'Head'){'HP'}else{'ATK'});value=0})}
    if($mains.Count-ne 1){throw '未能唯一识别主属性。'}
    $active=@();$preview=@()
    foreach($line in $Subs){$s=Get-StatObservation $line.text;if($NumbersPending){$label=Get-LiveStatLabel $line.text;if($label){$s=@{stat=$label;value=0}}};if(-not$s){continue};$sub=@{key=$s.stat;value=$s.value};if((Normalize-MarkerText $line.text)-match'激活|解锁|生效'){$preview+=,$sub}else{$active+=,$sub}}
    if($active.Count-lt 3-or$active.Count-gt 4-or($active.Count+$preview.Count)-gt 4-or($levels[0]-ge 3-and($active.Count-ne 4-or$preview.Count-ne 0))){throw '副属性未完整识别。'}
    return @{set_id=$piece.setId;slot=$piece.part;rarity=5;level=$levels[0];mainstat=$mains[0].stat;mainstat_value=$mains[0].value;substats=$active;preview_substats=$preview;location=$(if($full-match'已装备|装备中'){'live-equipped'}else{''});pieceName=$piece.piece}
}
function Get-LiveInventoryHeader($Lines){
    $tabs=@('遗器','光锥','养成材料','合成材料','消耗品','任务道具','贵重物')
    $labels=@($Lines|ForEach-Object{Normalize-MarkerText $_.text})
    if($labels-match'强化|详情|重掷'){return 'blocked'}
    if($labels-contains'背包'){
        $sections=@($labels|Where-Object{$_-in$tabs}|Select-Object -Unique)
    }else{
        # A single OCR line can contain both labels during the tab transition.
        $sections=@($tabs|Where-Object{($labels-contains('背包'+$_))})
    }
    if($sections.Count-ne 1){return 'unknown'}
    if($sections[0]-ceq'遗器'){return 'relics'}
    return 'other'
}
function Get-LiveInventoryCount($Lines){
    $text=Normalize-MarkerText (($Lines|ForEach-Object{$_.text})-join'')
    if($text-match'遗器数量([0-9]{1,4})/3000'){$count=[int]$Matches[1];if($count-gt 3000){throw '遗器数量超过容量，识别无效。'};return $count}
    throw '未识别到遗器总数，请打开遗器背包。'
}
function Get-LiveDisplayedLevel($Lines){
    $text=Normalize-MarkerText (($Lines|ForEach-Object{$_.text})-join'')
    if($text-match'^等级\+?([0-9]|1[0-5])$'){return [int]$Matches[1]}
}
function Assert-LiveInventoryLevel($Order,$Answer,[int]$Index){
    if($null-eq$Order-or$Answer.verified-ne$true){return}
    $level=$Answer.observation.level
    if(-not(Test-LiveNumber $level)){return}
    if(($Index-eq 1-and$level-ne$Order.first)-or($null-ne$Order.last-and$level-lt$Order.last)){
        throw '遗器等级顺序发生变化，准备重新从低等级开始核对。'
    }
    $Order.last=$level
}
function Test-LiveUniversalSpeedProtection($O){
    if([string]$O.set_id-cne'110'-or-not(Test-LiveNumber $O.level)-or$O.level-lt 0-or$O.level-gt 15){return $false}
    if($O.slot-ceq'Feet'-and$O.mainstat-ceq'SPD'){return $true}
    $spd=@($O.substats|Where-Object{$_.key-ceq'SPD'});if($spd.Count-ne 1-or-not(Test-LiveNumber $spd[0].value)-or$spd[0].value-le 0){return $false}
    $visible=[Math]::Floor($spd[0].value+.00001);if($visible-ge 10){return $true}
    $rolls=5-[Math]::Floor($O.level/3)-$(if(@($O.substats).Count-eq 3){1}else{0})
    return ($O.level-lt 15-and$visible+.999+[Math]::Max(0,$rolls)*2.6-ge 10)
}
function Test-LiveMarkLocation($Location,[bool]$AllowEquipped=$false){
    return ($Location-is[string]-and($Location-ceq''-or($AllowEquipped-and$Location-ceq'live-equipped')))
}
function Assert-LiveDecision($Request,$Decision,[bool]$AllowUnlockLowPotential=$false,[bool]$AllowEnhance=$false,[bool]$AllowEquippedDiscard=$false,[bool]$AllowLockHighMaxed=$false){
    if($Request.requestId-ne$Decision.requestId){throw '当前遗器的评分回应已过期。'}
    if($Decision.action-notin @('keep','skip','markDiscard','stop','enhance','lockMaxed')){throw '未知现场评分决策。'}
    if($Request.inventoryOnly-eq$true-and$Decision.action-in @('markDiscard','enhance','lockMaxed')){throw '只读背包任务不接受标记、强化或加锁。'}
    if($Request.requireOwned-eq$true-and$Decision.action-in @('markDiscard','enhance','lockMaxed')){
        $allowed=@($Request.characters|ForEach-Object{[string]$_.id})
        $target=[string]$Decision.targetCharacterId
        if($Request.optimize-ne$true){$target=$target-replace 'b1$',''}
        if(-not$target-or$target-cnotin$allowed){
            if($Request.optimize-eq$true){throw '执行评分使用了名单之外的角色，已拒绝。'}
            throw '执行评分使用了账号未拥有的角色，已拒绝。'
        }
    }
    if($Decision.action-in @('markDiscard','enhance','lockMaxed')-or($Request.replacementMark-eq$true-and$Decision.verified-eq$true)){Assert-LiveObservation $Request.observation $Decision.observation|Out-Null}
    if($Decision.action-eq'lockMaxed'){
        $observed=$Decision.observation
        if(-not$AllowLockHighMaxed-or$Request.allowLockHighMaxed-ne$true-or$Decision.verified-ne$true-or$Decision.unlockFirst-eq$true-or
            $observed.level-ne 15-or$observed.lock-isnot[bool]-or$observed.lock-or$observed.discard-isnot[bool]-or$observed.discard-or
            -not(Test-LiveMarkLocation $observed.location $true)-or-not(Test-LiveNumber $Decision.currentLower)-or
            -not(Test-LiveNumber $Decision.currentScore)-or$Decision.currentLower-le 80-or$Decision.currentScore-lt$Decision.currentLower){
            throw '只允许给核实可用且超过 80 分的未锁定 +15 加锁。'
        }
    }
    if($Decision.action-eq'markDiscard'){
        if($Decision.observation.level-eq 15){throw '+15 遗器受保护。'}
        if(Test-LiveUniversalSpeedProtection $Decision.observation){throw '风套高速保护：禁止解锁并标记弃置。'}
        $r=$Request.observation
        $lockAllowed=$r.lock-eq$false-or($r.lock-eq$true-and$Decision.unlockFirst-eq$true-and$AllowUnlockLowPotential)
        if($r.rarity-ne 5-or-not$lockAllowed-or$r.discard-ne$false-or-not(Test-LiveMarkLocation $r.location ($AllowEquippedDiscard-and$Request.optimize-ne$true))-or$Decision.verified-ne$true){throw '当前遗器受保护或评分未核实。'}
        $o=$Decision.observation;$potential=if($o.level-eq 15){$Decision.currentScore}else{$Decision.averagePotential}
        if($null-eq$o.level-or$o.level-lt 0-or$o.level-gt 15-or$o.level-ne[Math]::Floor([double]$o.level)-or-not(Test-LiveNumber $potential)-or[double]::IsNaN([double]$potential)-or[double]::IsInfinity([double]$potential)-or[double]$potential-lt 0-or[double]$potential-ge 80){throw '仅允许标记未满级平均潜力或满级当前分低于 80 的遗器。'}
    }
    if($Decision.action-eq'enhance'){
        $r=$Request.observation;$o=$Decision.observation;$score=$Decision.averagePotential;$lower=$Decision.averageLower
        $lockAllowed=$r.lock-eq$false-or($r.lock-eq$true-and$Decision.unlockFirst-eq$true)
        if(-not$AllowEnhance-or$Request.upgrade-ne$true-or$r.rarity-ne 5-or-not$lockAllowed-or$r.discard-ne$false-or$r.location-cne''-or$Decision.verified-ne$true){throw '未授权强化或遗器受保护。'}
        if($null-eq$o.level-or$o.level-lt 0-or$o.level-ge 15-or$o.level-ne[Math]::Floor([double]$o.level)-or$Decision.targetLevel-ne[Math]::Min(15,([Math]::Floor($o.level/3)+1)*3)-or-not(Test-LiveNumber $score)-or[double]::IsNaN([double]$score)-or[double]::IsInfinity([double]$score)-or[double]$score-lt 80-or-not(Test-LiveNumber $lower)-or$lower-lt 80-or$lower-gt$score){throw '强化目标或评分不满足 +3 / 80 分规则。'}
    }
    return $true
}
function Test-LiveNumber($Value){
    if($null-eq$Value-or$Value.GetType().Name-notin @('Byte','SByte','Int16','UInt16','Int32','UInt32','Int64','UInt64','Single','Double','Decimal')){return $false}
    return -not([double]::IsNaN([double]$Value)-or[double]::IsInfinity([double]$Value))
}
function Get-MaxedVisibleRelicKey($Relic){
    $slot=[string]$Relic.slot-replace '\s',''
    $set=[string]$Relic.set_id
    if($Relic.rarity-ne 5-or$Relic.level-ne 15-or$slot-cnotin @('Head','Hands','Body','Feet','PlanarSphere','LinkRope')-or
        $set-notmatch '^\d+$'-or@($Relic.substats).Count-ne 4){return}
    $main=[string]$Relic.mainstat
    if($main-match '^(HP|ATK|DEF)_$'){$main=$main.TrimEnd('_')+'%'}else{$main=$main.TrimEnd('_')}
    if($slot-cnotin @('Head','Hands')-and$main-cin @('HP','ATK','DEF')){$main+='%' }
    if($main-notmatch '^[A-Za-z% ]+$'){return}
    $stats=@{}
    foreach($stat in $Relic.substats){
        $key=[string]$stat.key
        if($key-match '^(HP|ATK|DEF)_$'){$key=$key.TrimEnd('_')+'%'}else{$key=$key.TrimEnd('_')}
        if($key-cnotin @('HP','HP%','ATK','ATK%','DEF','DEF%','SPD','CRIT Rate','CRIT DMG','Effect Hit Rate','Effect RES','Break Effect')-or
            $stats.ContainsKey($key)-or-not(Test-LiveNumber $stat.value)-or$stat.value-le 0){return}
        $scale=if($key-cin @('HP','ATK','DEF','SPD')){1}else{10}
        $stats[$key]=[Math]::Floor([double]$stat.value*$scale+.00001)
    }
    $parts=@($stats.Keys | Sort-Object | ForEach-Object {$_+'='+$stats[$_]})
    return ($set+'|'+$slot+'|'+$main+'|'+($parts-join'|'))
}
function Test-LiveIdentity($A,$B){
    if(-not$A-or-not$B-or-not(Test-LiveNumber $A.level)-or-not(Test-LiveNumber $B.level)-or$A.level-lt 0-or$A.level-gt 15-or$A.level-ne[Math]::Floor([double]$A.level)-or$A.level-ne$B.level){return $false}
    foreach($key in @('set_id','slot','mainstat','pieceName')){if([string]::IsNullOrWhiteSpace([string]$A.$key)-or$A.$key-cne$B.$key){return $false}}
    if(-not(Test-LiveNumber $A.mainstat_value)-or-not(Test-LiveNumber $B.mainstat_value)-or$A.mainstat_value-le 0-or$B.mainstat_value-le 0-or[Math]::Abs($A.mainstat_value-$B.mainstat_value)-gt .011){return $false}
    foreach($key in @('substats','preview_substats')){
      $left=@($A.$key|Where-Object{$null-ne$_});$right=@($B.$key|Where-Object{$null-ne$_});if($left.Count-ne$right.Count){return $false}
      foreach($stat in $left){$match=@($right|Where-Object{$_.key-ceq$stat.key});if([string]::IsNullOrWhiteSpace([string]$stat.key)-or$match.Count-ne 1-or-not(Test-LiveNumber $stat.value)-or-not(Test-LiveNumber $match[0].value)-or$stat.value-le 0-or$match[0].value-le 0-or[Math]::Abs($stat.value-$match[0].value)-gt .011){return $false}}
    }
    $active=@($A.substats).Count;$preview=@($A.preview_substats|Where-Object{$null-ne$_}).Count
    return ($active-ge 3-and$active-le 4-and($active+$preview)-le 4-and($A.level-lt 3-or($active-eq 4-and$preview-eq 0)))
}
function Assert-LiveObservation($Original,$Resolved){
    if(-not(Test-LiveIdentity $Resolved $Resolved)-or$Resolved.rarity-ne 5){throw '评分回包中的遗器属性不完整。'}
    foreach($key in @('set_id','slot','pieceName')){if([string]::IsNullOrWhiteSpace([string]$Original.$key)-or$Original.$key-cne$Resolved.$key){throw '评分回包不是当前选中的遗器。'}}
    foreach($key in @('lock','discard','location','_uid','numericMode')){if($Original.$key-cne$Resolved.$key){throw '评分回包的保护状态、遗器编号或识别方式改变。'}}
    if($Original.numericImages){
      if(-not$Original.numericFingerprint-or$Original.numericFingerprint-cne$Resolved.numericFingerprint){throw '评分回包的画面指纹不一致。'}
      if($Original.mainstat-cne$Resolved.mainstat-and-not($Original.mainstat-in @('HP','ATK','DEF')-and$Resolved.mainstat-ceq($Original.mainstat+'%')-and$Original.slot-notin @('Head','Hands'))){throw '评分回包的主属性类别改变。'}
      foreach($key in @('substats','preview_substats')){
        $a=@($Original.$key|Where-Object{$null-ne$_});$b=@($Resolved.$key|Where-Object{$null-ne$_});if($a.Count-ne$b.Count){throw '评分回包的词条数量改变。'}
        for($i=0;$i-lt$a.Count;$i++){if($a[$i].key-cne$b[$i].key-and-not($a[$i].key-in @('HP','ATK','DEF')-and$b[$i].key-ceq($a[$i].key+'%'))){throw '评分回包的词条类别改变。'}}
      }
    }elseif(-not(Test-LiveIdentity $Original $Resolved)){throw '评分回包与当前属性不一致。'}
    return $true
}
function Assert-LiveAdvance($Before,$After,[int]$Target){
    if(-not(Test-LiveIdentity $Before $Before)-or-not(Test-LiveIdentity $After $After)){throw '强化前后属性无效。'}
    if($Target-ne[Math]::Min(15,([Math]::Floor($Before.level/3)+1)*3)-or$After.level-ne$Target-or$Before.set_id-cne$After.set_id-or$Before.slot-cne$After.slot-or$Before.pieceName-cne$After.pieceName-or$Before.mainstat-cne$After.mainstat-or$After.lock-ne$false-or$After.discard-ne$false-or$After.location-cne''){throw '强化后的遗器身份、等级或保护状态不一致。'}
    if(@($After.substats).Count-ne 4-or@($After.preview_substats).Count-ne 0){throw '强化后四个副属性未完整识别。'}
    foreach($stat in $Before.substats){$next=@($After.substats|Where-Object{$_.key-ceq$stat.key});if($next.Count-ne 1-or$next[0].value+0.011-lt$stat.value){throw '强化后副属性减少或缺失。'}}
    if($After.mainstat_value-le$Before.mainstat_value){throw '强化后主属性未提升。'}
    return $true
}
function Write-LiveFile([string]$Path,[string]$Content){
    $temporary=$Path+'.'+[Guid]::NewGuid().ToString('N')+'.tmp'
    [IO.File]::WriteAllText($temporary,$Content,(New-Object Text.UTF8Encoding($false)))
    try{
        for($attempt=0;$attempt-lt 8;$attempt++){
            try{
                if([IO.File]::Exists($Path)){[IO.File]::Replace($temporary,$Path,[NullString]::Value)}
                else{[IO.File]::Move($temporary,$Path)}
                return
            }catch{
                if($_.Exception.GetBaseException()-isnot[IO.IOException]-or$attempt-eq 7){throw}
                Start-Sleep -Milliseconds (20*($attempt+1))
            }
        }
    }finally{if([IO.File]::Exists($temporary)){[IO.File]::Delete($temporary)}}
}
function Read-LiveFile([string]$Path){
    $share=[IO.FileShare]::ReadWrite-bor[IO.FileShare]::Delete
    $file=[IO.File]::Open($Path,[IO.FileMode]::Open,[IO.FileAccess]::Read,$share)
    try{
        $reader=New-Object IO.StreamReader($file)
        try{return $reader.ReadToEnd()}finally{$reader.Dispose()}
    }finally{$file.Dispose()}
}
function Get-LiveGameSession($GameWindow){
    $process=[Diagnostics.Process]::GetProcessById($GameWindow.ProcessId)
    try{return ('{0}:{1}:{2}' -f $GameWindow.ProcessId,$process.StartTime.ToUniversalTime().Ticks,$GameWindow.Handle.ToInt64())}
    finally{$process.Dispose()}
}
