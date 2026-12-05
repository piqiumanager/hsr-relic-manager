function Start-LiveWorker($Body){
    Assert-MarkerIdle
    if($script:capture.state-eq'running'-and(Test-CaptureRunning $script:capture)){throw 'Reliquary 正在读取背包，请等待读取完成。'}
    foreach($key in @('current','average','best')){if($null-eq$Body.settings.$key-or[double]$Body.settings.$key-lt 0-or[double]$Body.settings.$key-gt 100){throw '评分门槛无效。'}}
    $Body.settings.current=80;$Body.settings.average=80;$Body.settings.best=0
    $inventoryOnly=$Body.previewOnly-eq$true
    $loadout=$Body.loadout-eq$true-and-not$inventoryOnly
    $optimize=($Body.optimize-eq$true-or$loadout)-and-not$inventoryOnly
    $upgrading=($Body.upgrade-eq$true-or$optimize)-and-not$inventoryOnly
    $characters=@()
    $scopedDiscard=$false
    if(-not$inventoryOnly){
        $data=ConvertFrom-Json ([IO.File]::ReadAllText((Join-Path $base 'source/data.json'),$utf8))
        if($loadout){
            $reference=Get-LoadoutBaseline
            $characters=$reference.baseline.characters
        }elseif($optimize){
            $characters=@(Get-OptimizationCharacters (Get-OptimizationRoster).ids $data)
        }else{
            $roster=Get-AccountRoster
            Assert-AccountRoster $roster $data|Out-Null
            $characters=@($roster.characters)
            if(-not$upgrading-and$roster.PSObject.Properties['discardIds']){
                $characters=@(Get-DiscardCharacters $roster.discardIds $roster)
                $scopedDiscard=$true
            }
        }
        $uid = if($loadout){$reference.uid}else{[string]$script:liveBag.uid}
        if ($uid -notmatch '^\d{8,10}$') { $uid = (Get-SavedCapture).uid }
        if (-not $uid) { throw '请先点击「快速读取背包」，保存当前账号的背包。' }
        $session = Get-OpenLiveGameSession
        if (-not $session) { throw '请打开一个星铁客户端并进入游戏后再开始。' }
    }
    $Body.settings.scope='owned'
    $profile=@{settings=$Body.settings;characters=$characters;requireOwned=(-not$inventoryOnly);inventoryOnly=$inventoryOnly;maxMarks=$ValidationMarks;unfinishedOnly=$false;averageThreshold=80;currentThreshold=80;allowUnlockLowPotential=(-not$inventoryOnly);allowLockHighMaxed=(-not$inventoryOnly);upgrade=$upgrading}
    if(-not$inventoryOnly){
        $profile.allowEquippedDiscard=-not($scopedDiscard-or$optimize)
        $profile.optimize=$optimize
        $profile.loadout=$loadout
        if($loadout){$profile.expectedFive=$reference.fiveCount}
        $profile.accountUid=$uid
        $profile.gameSession=$session
        $profile.rosterDigest=Get-RosterDigest '' $characters
    }
    $id='live-'+(Get-Date -Format 'yyyyMMdd-HHmmss')+'-'+[Guid]::NewGuid().ToString('N').Substring(0,8)
    $dir=Join-Path (Join-Path $dataBase 'marker-runs') $id;[IO.Directory]::CreateDirectory($dir)|Out-Null
    $file=Join-Path $dir 'plan.json'
    [IO.File]::WriteAllText($file,(Json $profile),$utf8)
    if($loadout){[IO.File]::WriteAllText((Join-Path $dir 'loadout.json'),(Json $reference.baseline),$utf8)}
    $p=Start-LiveProcess $dir $profile
    if($inventoryOnly){$script:liveBag=$null}
    else{$script:liveBag=@{session=$session;uid=$uid}}
    $script:markerJob=@{id=$id;directory=$dir;process=$p;started=Get-Date;kind='live';inventoryOnly=$inventoryOnly;allowUnlockLowPotential=$profile.allowUnlockLowPotential;allowEquippedDiscard=$profile.allowEquippedDiscard;allowLockHighMaxed=$profile.allowLockHighMaxed;upgrade=$profile.upgrade;loadout=$loadout;recoveryAttempt=0}
    if($loadout){Save-ActiveLoadoutJob $script:markerJob}
    return @{kind='live';state='starting';jobId=$id;inventoryOnly=$inventoryOnly}
}
function Start-LiveProcess([string]$Directory,$Plan,[int]$RecoveryAttempt=0){
    $file=Join-Path $Directory 'plan.json'
    $args='-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "'+(Join-Path $base 'live.ps1')+'" -JobDirectory "'+$Directory+'" -PlanPath "'+$file+'" -DataRoot "'+$dataBase+'"'
    if($Plan.inventoryOnly){$args+=' -PreviewOnly'}
    if($Plan.upgrade){$args+=' -Upgrade'}
    if($RecoveryAttempt){$args+=' -RecoveryAttempt '+$RecoveryAttempt}
    Start-GameWorker $args
}
function Save-ActiveLoadoutJob($Job){
    if(-not$Job.process.Id){return}
    $file=Join-Path $dataBase 'active-loadout.json'
    $startTicks=try{[string]$Job.process.StartTime.ToUniversalTime().Ticks}catch{''}
    Write-LiveFile $file (Json @{id=$Job.id;pid=$Job.process.Id;startTicks=$startTicks;recoveryAttempt=$Job.recoveryAttempt})
}
function Restore-ActiveLoadoutJob {
    $file=Join-Path $dataBase 'active-loadout.json'
    if(-not(Test-Path -LiteralPath $file)){return}
    try{
        $active=ConvertFrom-Json (Read-LiveFile $file)
        if($active.id-notmatch'^live-\d{8}-\d{6}-[a-f0-9]{8}$'){return}
        $dir=Join-Path (Join-Path $dataBase 'marker-runs') $active.id
        if(Test-Path -LiteralPath (Join-Path $dir 'stop')){return}
        $plan=ConvertFrom-Json (Read-LiveFile (Join-Path $dir 'plan.json'))
        if($plan.loadout-ne$true-or$plan.upgrade-ne$true){return}
        $process=$null;$unverifiedProcess=$false
        try{
            $candidate=[Diagnostics.Process]::GetProcessById([int]$active.pid)
            $process=$candidate
            try{
                if($candidate.ProcessName-cne'powershell'-or($active.startTicks-and$active.startTicks-cne([string]$candidate.StartTime.ToUniversalTime().Ticks))){
                    $candidate.Dispose();$process=$null
                }else{$unverifiedProcess=-not$active.startTicks}
            }catch{$unverifiedProcess=$true}
        }catch{}
        if(-not$process){$process=[pscustomobject]@{HasExited=$true}}
        $script:markerJob=@{id=$active.id;directory=$dir;process=$process;started=Get-Date;kind='live';inventoryOnly=$false;allowUnlockLowPotential=$true;allowEquippedDiscard=$false;allowLockHighMaxed=($plan.allowLockHighMaxed-eq$true);upgrade=$true;loadout=$true;recoveryAttempt=[int]$active.recoveryAttempt;unverifiedProcess=$unverifiedProcess}
        $script:liveBag=@{session=$plan.gameSession;uid=$plan.accountUid}
    }catch{}
}
function Repair-LoadoutJob($Status,[bool]$Exited,[datetime]$LastUpdate){
    $job=$script:markerJob
    if(-not$job.loadout-or$Status.state-in @('stopped','complete')-or$Status.scanComplete-eq$true){return}
    if(Test-Path -LiteralPath (Join-Path $job.directory 'stop')){
        if($Exited){return @{kind='live';loadout=$true;upgrade=$true;state='stopped';message='已停止，已核实的强化记录已保存。'}}
        return
    }
    $recovering=@{kind='live';loadout=$true;upgrade=$true;state='recovering';message='正在恢复配队任务。已核实的强化记录已保存。';marked=[int]$Status.marked;confirmedSteps=[int]$Status.confirmedSteps}
    $now=Get-Date
    if(-not$Exited){
        if(($now-$LastUpdate).TotalMinutes-lt 3){
            if($job.recoveryAttempt-gt [int]$Status.recoveryAttempt){return $recovering}
            return
        }
        if(-not$job.unverifiedProcess){try{$job.process.Kill()}catch{}}
        return $recovering
    }
    if($Status.requiresBagRead-eq$true){
        $recovering.message='请恢复原账号和背包，或点击停止后重新读取背包。已核实的强化记录已保存。'
        return $recovering
    }
    $session=Get-OpenLiveGameSession
    if(-not$session){
        $recovering.message='等待星铁客户端恢复，任务会保留已核实的强化记录。'
        return $recovering
    }
    if(-not$job.recoveryDue){
        $delay=[Math]::Min(60,5*[Math]::Pow(2,[Math]::Min([int]$job.recoveryAttempt,4)))
        $job.recoveryDue=$now.AddSeconds($delay)
        $recovering.message='将在 '+$delay+' 秒内重新检查背包。'+$Status.message
        return $recovering
    }
    if($now-lt$job.recoveryDue){return $recovering}
    try{
        $file=Join-Path $job.directory 'plan.json'
        $plan=ConvertFrom-Json (Read-LiveFile $file)
        $plan.gameSession=$session
        Write-LiveFile $file (Json $plan)
        $pause=Join-Path $job.directory 'pause'
        if([IO.File]::Exists($pause)){[IO.File]::Delete($pause)}
        $next=[int]$job.recoveryAttempt+1
        $job.process=Start-LiveProcess $job.directory $plan $next
        $job.unverifiedProcess=$false
        $job.recoveryAttempt=$next
        $job.started=$now
        $job.Remove('recoveryDue')
        Save-ActiveLoadoutJob $job
    }catch{
        $job.recoveryDue=$now.AddSeconds(60)
        $recovering.message='本机执行进程尚未恢复，将在 60 秒后重试。'
    }
    return $recovering
}
function Accept-LiveDecision($Decision){
    if(-not$script:markerJob-or$script:markerJob.kind-ne'live'){throw '没有进行中的现场扫描。'}
    $file=Join-Path $script:markerJob.directory 'request.json';$request=ConvertFrom-Json ([IO.File]::ReadAllText($file,$utf8));Assert-LiveDecision $request $Decision ($script:markerJob.allowUnlockLowPotential-eq$true) ($script:markerJob.upgrade-eq$true) ($script:markerJob.allowEquippedDiscard-eq$true) ($script:markerJob.allowLockHighMaxed-eq$true)|Out-Null
    if($request.requestId-notmatch'^[a-f0-9]{32}$'){throw '评分请求无效。'}
    $answer=Join-Path $script:markerJob.directory ('decision-'+$request.requestId+'.json')
    if(-not(Test-Path -LiteralPath $answer)){Write-LiveFile $answer (Json $Decision)}
    return @{state='accepted'}
}
function Get-LoadoutBaseline {
    $catalog=ConvertFrom-Json ([IO.File]::ReadAllText((Join-Path $base 'source/data.json'),$utf8))
    $selected=@(Get-OptimizationCharacters (Get-LoadoutRoster).ids $catalog)
    $saved=Get-SavedCapture -ReliquaryOnly
    if(-not$saved.uid){throw '请先用「快速读取背包」记录角色的穿戴。'}
    $archive=ConvertFrom-Json $saved.raw
    $owners=@($selected | ForEach-Object {$_.id-replace 'b1$',''})
    $characters=@(foreach($id in $owners){
        $character=$archive.characters | Where-Object {[string]$_.id-ceq$id} | Select-Object -First 1
        if(-not$character){throw ('背包未收录所选角色 '+$catalog.charNames.PSObject.Properties[$id].Value.name+'，请读取当前账号。')}
        $profileId=if($character.ability_version-gt 0-and$catalog.profiles.PSObject.Properties[$id+'b1']){$id+'b1'}else{$id}
        Get-OptimizationCharacters @($profileId) $catalog
    })
    $relics=@($archive.relics | Where-Object {[string]$_.location -cin $owners})
    if(-not$relics.Count){throw '背包中没有所选角色的穿戴记录。'}
    $spares=@($archive.relics | Where-Object {$_.rarity-eq 5-and$_.level-eq 15-and$_.location-ceq''-and$_.discard-eq$false})
    return @{uid=$saved.uid;fiveCount=@($archive.relics | Where-Object {$_.rarity-eq 5}).Count;baseline=@{capturedAt=$saved.capturedAt;characters=$characters;relics=$relics;spares=$spares}}
}
function Get-March7Wearing {
    $file=Join-Path $dataBase 'march7-wearing.json'
    if(Test-Path -LiteralPath $file){return (ConvertFrom-Json (Read-LiveFile $file))}
    return @{}
}
function Save-March7Wearing($Body){
    Assert-MarkerIdle
    if($Body.schema_version-ne 1-or$Body.characters-isnot[Array]-or$Body.characters.Count-lt 1-or$Body.characters.Count-gt 300){throw '请选择三月七导出的 characters.json。'}
    $clean=@{schema_version=1;exported_at=$Body.exported_at;characters=@(
        foreach($character in $Body.characters){
            @{name=$character.name;path=$character.path;is_trailblazer=$character.is_trailblazer;relics=@{pieces=@($character.relics.pieces)}}
        }
    )}
    $raw=Json $clean
    if($utf8.GetByteCount($raw)-gt 2097152){throw '穿戴记录文件过大。'}
    Write-LiveFile (Join-Path $dataBase 'march7-wearing.json') $raw
    return $clean
}
function Get-LoadoutRun {
    $dir=if($script:markerJob.loadout-eq$true){$script:markerJob.directory}else{
        Get-ChildItem -LiteralPath (Join-Path $dataBase 'marker-runs') -Directory -Filter 'live-*' -ErrorAction SilentlyContinue |
            Sort-Object Name -Descending |
            Where-Object {Test-Path -LiteralPath (Join-Path $_.FullName 'loadout.json')} |
            Select-Object -First 1 -ExpandProperty FullName
    }
    if(-not$dir){return @{state='empty';enhanced=@()}}
    $baseline=ConvertFrom-Json (Read-LiveFile (Join-Path $dir 'loadout.json'))
    $statusPath=Join-Path $dir 'status.json'
    $status=if(Test-Path -LiteralPath $statusPath){ConvertFrom-Json (Read-LiveFile $statusPath)}
    $log=Join-Path $dir 'enhancements.jsonl'
    $stages=@(if(Test-Path -LiteralPath $log){
        foreach($line in (Read-LiveFile $log)-split '\r?\n'){
            if(-not$line.Trim()){continue}
            try{$entry=ConvertFrom-Json $line}catch{continue}
            if($entry.to-eq 15-and$entry.action-cin @('keep','lockMaxed')-and$entry.observation){$entry}
        }
    })
    $confirmed=@(Read-ReplacementConfirmations $dir)
    $snapshotPath=Join-Path $dir 'snapshot.json'
    $maxed=@{locked=0;waiting=0;legacy=0;unknown=0;replaced=@($confirmed.oldId | Sort-Object -Unique).Count}
    if(Test-Path -LiteralPath $snapshotPath){
        $snapshot=ConvertFrom-Json (Read-LiveFile $snapshotPath)
        foreach($relic in @($snapshot.relics | Where-Object {$_.rarity-eq 5-and$_.level-eq 15})){
            if($relic.discard-eq$true -or $confirmed.Count){
                $key=Get-MaxedVisibleRelicKey $relic
                if($key-and$key-cin $confirmed.oldKey){continue}
            }
            if($relic.discard-eq$true){$maxed.legacy++}
            elseif($relic.discard-isnot[bool]-or$relic.lock-isnot[bool]){$maxed.unknown++}
            elseif($relic.lock){$maxed.locked++}
            else{$maxed.waiting++}
        }
    }
    $completedAt=if($status.state-in @('complete','partial','stopped')){(Get-Item -LiteralPath $statusPath).LastWriteTimeUtc.ToString('o')}
    return @{jobId=(Split-Path -Leaf $dir);baseline=$baseline;state=[string]$status.state;scanComplete=($status.scanComplete-eq$true);
        reportCompletedAt=$completedAt;enhanced=@($stages | ForEach-Object {$_.observation});verifiedStages=@($stages);
        maxed=$maxed;confirmed=$confirmed;lockedMaxed=[int]$status.lockedMaxed}
}
function Read-ReplacementConfirmations([string]$Directory){
    $path=Join-Path $Directory 'replacement-actions.jsonl'
    if(-not(Test-Path -LiteralPath $path)){return}
    foreach($line in (Read-LiveFile $path)-split '\r?\n'){
        if(-not$line.Trim()){continue}
        try{$entry=ConvertFrom-Json $line}catch{continue}
        if($entry.action-ceq'replacement-discard-confirmed'-and$entry.oldId-and$entry.oldKey){$entry}
    }
}
function Resolve-LoadoutReplacements($Run,$SourcePlan,$Saved,$Body){
    if(-not$Run.reportCompletedAt){throw '配队任务结束后才能复核换装。'}
    if(-not$SourcePlan.accountUid-or$Saved.uid-cne$SourcePlan.accountUid){throw '请用同一个账号快速读取当前背包。'}
    if(-not$Saved.capturedAt-or([datetime]$Saved.capturedAt)-le([datetime]$Run.reportCompletedAt)){
        throw '按报告换装后，请先点击「快速读取背包」获取新穿戴。'
    }
    if($Body.pairs-isnot[Array]-or$Body.pairs.Count-lt 1-or$Body.pairs.Count-gt 72){throw '替换清单无效。'}
    $byKey=@{}
    $data=ConvertFrom-Json $Saved.raw
    foreach($relic in $data.relics){
        $key=Get-MaxedVisibleRelicKey $relic
        if(-not$key){continue}
        if(-not$byKey.ContainsKey($key)){$byKey[$key]=New-Object 'Collections.Generic.List[object]'}
        $byKey[$key].Add($relic)
    }
    $roles=@($Run.baseline.characters | ForEach-Object {$_.id-replace 'b1$',''})
    $usedKeys=@{}
    $done=@($Run.confirmed | ForEach-Object {$_.oldId})
    foreach($pair in $Body.pairs){
        if([string]$pair.oldId-cin $done-or-not(Test-LiveNumber $pair.newIndex)-or$pair.newIndex-lt 0-or
            $pair.newIndex-ne[Math]::Floor([double]$pair.newIndex)-or$pair.newIndex-ge$Run.verifiedStages.Count-or
            -not(Test-LiveNumber $pair.oldScore)-or-not(Test-LiveNumber $pair.newScore)-or
            $pair.oldScore-lt 0-or$pair.newScore-lt 80-or$pair.newScore-$pair.oldScore-le .05){continue}
        $old=@($Run.baseline.relics | Where-Object {[string]$_._uid-ceq[string]$pair.oldId})
        if($old.Count-ne 1-or$old[0].location-cnotin $roles-or$old[0].discard-ne$false-or(Test-LiveUniversalSpeedProtection $old[0])){continue}
        $stage=$Run.verifiedStages[[int]$pair.newIndex]
        if($stage.from-notin @(12,13,14)-or$stage.to-ne 15-or$stage.observation.location-cne''-or$stage.observation.discard-ne$false){continue}
        $oldKey=Get-MaxedVisibleRelicKey $old[0]
        $newKey=Get-MaxedVisibleRelicKey $stage.observation
        if(-not$oldKey-or-not$newKey-or$oldKey-ceq$newKey-or$usedKeys[$oldKey]-or$usedKeys[$newKey]-or
            (@($oldKey-split '\|')[0..1]-join'|')-cne(@($newKey-split '\|')[0..1]-join'|')){continue}
        $off=$byKey[$oldKey];$on=$byKey[$newKey]
        if($null-eq$off-or$null-eq$on-or$off.Count-ne 1-or$on.Count-ne 1-or$off[0].location-isnot[string]-or$off[0].location-cne''-or
            $off[0].lock-isnot[bool]-or$off[0].discard-isnot[bool]-or$off[0].discard-or
            $on[0].location-cne$old[0].location-or$on[0].discard-isnot[bool]-or$on[0].discard){continue}
        $usedKeys[$oldKey]=$true;$usedKeys[$newKey]=$true
        @{oldId=[string]$pair.oldId;oldKey=$oldKey;newIndex=[int]$pair.newIndex;owner=[string]$old[0].location;
            setId=[string]$old[0].set_id;slot=([string]$old[0].slot-replace '\s','');expectedLock=$off[0].lock}
    }
}
function Start-LoadoutReplacementMark($Body){
    Assert-MarkerIdle
    if($script:capture.state-eq'running'-and(Test-CaptureRunning $script:capture)){throw 'Reliquary 正在读取背包，请等待读取完成。'}
    $run=Get-LoadoutRun
    if($Body.jobId-cne$run.jobId-or$run.jobId-notmatch '^live-\d{8}-\d{6}-[a-f0-9]{8}$'){throw '请重新打开最近一次替换报告。'}
    $runs=Join-Path $dataBase 'marker-runs'
    $sourcePlan=ConvertFrom-Json (Read-LiveFile (Join-Path (Join-Path $runs $run.jobId) 'plan.json'))
    $saved=Get-SavedCapture -ReliquaryOnly
    $targets=@(Resolve-LoadoutReplacements $run $sourcePlan $saved $Body)
    if(-not$targets.Count){throw '没有核实可弃置的旧件。请确认新件已装备、旧件已卸下，并重新读取背包。属性完全相同的重复件留待手动确认。'}
    $session=Get-OpenLiveGameSession
    if(-not$session){throw '请打开星铁客户端并进入游戏。'}
    $profile=@{characters=@($run.baseline.characters);settings=@{scope='owned'};requireOwned=$true;replacementMark=$true;
        replacementJobId=$run.jobId;replacements=$targets;accountUid=$saved.uid;gameSession=$session;
        rosterDigest=(Get-RosterDigest '' $run.baseline.characters);upgrade=$false}
    $id='live-'+(Get-Date -Format 'yyyyMMdd-HHmmss')+'-'+[Guid]::NewGuid().ToString('N').Substring(0,8)
    $dir=Join-Path $runs $id
    [IO.Directory]::CreateDirectory($dir)|Out-Null
    Write-LiveFile (Join-Path $dir 'plan.json') (Json $profile)
    $p=Start-LiveProcess $dir $profile
    $script:markerJob=@{id=$id;directory=$dir;process=$p;started=Get-Date;kind='live';replacementMark=$true}
    return @{kind='live';state='starting';jobId=$id;replacementMark=$true;targets=$targets.Count;waiting=($Body.pairs.Count-$targets.Count)}
}
function Get-LiveSnapshot {
    if(-not$script:markerJob-or$script:markerJob.kind-ne'live'){throw '没有现场读取记录。'}
    $status=Get-MarkerStatus
    if($status.requiresBagRead){$script:liveBag=$null}
    $file=Join-Path $script:markerJob.directory 'snapshot.json'
    if(-not(Test-Path -LiteralPath $file)){return Json @{state='empty';ready=[bool]$script:liveBag}}
    $raw=Read-LiveFile $file;$parsed=ConvertFrom-Json $raw;$id=$script:markerJob.id
    if($script:markerJob.inventoryOnly-and$status.state-in @('complete','partial')-and$status.gameSession-match'^\d+:\d+:-?\d+$'-and$null-ne$status.inventoryCount-and$status.scanned-ge$status.inventoryCount){
        if($status.inventoryCount-eq 0-or@($parsed.relics|Where-Object{$_.rarity-eq 5}).Count){
            $uid=if([string]$parsed.metadata.uid-match'^\d{8,10}$'){[string]$parsed.metadata.uid}
            if($uid){$script:liveBag=@{session=$status.gameSession;uid=$uid}}
        }
    }
    $ready=Json ([bool]$script:liveBag)
    if(-not$parsed.metadata.partial-and-not$parsed.metadata.unrecognized-and-not$parsed.metadata.pending-and$status.state-eq'complete'){
      $script:capture=@{id=$id;state='complete';json=$raw;started=Get-Date};$dir=Join-Path $dataBase 'captures';[IO.Directory]::CreateDirectory($dir)|Out-Null;[IO.File]::WriteAllText((Join-Path $dir ($id+'.json')),$raw,$utf8)
      return '{"state":"complete","ready":'+$ready+',"captureId":'+(Json $id)+',"data":'+$raw+'}'
    }
    return '{"state":"partial","ready":'+$ready+',"data":'+$raw+'}'
}
