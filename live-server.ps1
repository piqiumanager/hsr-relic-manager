function Start-LiveWorker($Body){
    Assert-MarkerIdle
    if($script:capture.state-eq'running'-and(Test-CaptureRunning $script:capture)){throw 'Reliquary 正在读取背包，请等待读取完成。'}
    foreach($key in @('current','average','best')){if($null-eq$Body.settings.$key-or[double]$Body.settings.$key-lt 0-or[double]$Body.settings.$key-gt 100){throw '评分门槛无效。'}}
    $Body.settings.current=80;$Body.settings.average=80;$Body.settings.best=0
    $inventoryOnly=$Body.previewOnly-eq$true
    $optimize=$Body.optimize-eq$true-and-not$inventoryOnly
    $upgrading=($Body.upgrade-eq$true-or$optimize)-and-not$inventoryOnly
    $characters=@()
    $scopedDiscard=$false
    if(-not$inventoryOnly){
        $data=ConvertFrom-Json ([IO.File]::ReadAllText((Join-Path $base 'source/data.json'),$utf8))
        if($optimize){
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
        $uid = [string]$script:liveBag.uid
        if ($uid -notmatch '^\d{8,10}$') { $uid = (Get-SavedCapture).uid }
        if (-not $uid) { throw '请先点击「快速读取背包」，保存当前账号的背包。' }
        $session = Get-OpenLiveGameSession
        if (-not $session) { throw '请打开一个星铁客户端并进入游戏后再开始。' }
    }
    $Body.settings.scope='owned'
    $profile=@{settings=$Body.settings;characters=$characters;requireOwned=(-not$inventoryOnly);inventoryOnly=$inventoryOnly;maxMarks=$ValidationMarks;unfinishedOnly=$false;averageThreshold=80;currentThreshold=80;allowUnlockLowPotential=(-not$inventoryOnly);upgrade=$upgrading}
    if(-not$inventoryOnly){
        $profile.allowEquippedDiscard=-not($scopedDiscard-or$optimize)
        $profile.optimize=$optimize
        $profile.accountUid=$uid
        $profile.gameSession=$session
        $profile.rosterDigest=Get-RosterDigest '' $characters
    }
    $id='live-'+(Get-Date -Format 'yyyyMMdd-HHmmss')+'-'+[Guid]::NewGuid().ToString('N').Substring(0,8)
    $dir=Join-Path (Join-Path $dataBase 'marker-runs') $id;[IO.Directory]::CreateDirectory($dir)|Out-Null
    $file=Join-Path $dir 'plan.json'
    [IO.File]::WriteAllText($file,(Json $profile),$utf8)
    $args='-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "'+(Join-Path $base 'live.ps1')+'" -JobDirectory "'+$dir+'" -PlanPath "'+$file+'" -DataRoot "'+$dataBase+'"'
    if($inventoryOnly){$args+=' -PreviewOnly'};if($upgrading){$args+=' -Upgrade'}
    $p=Start-GameWorker $args
    if($inventoryOnly){$script:liveBag=$null}
    else{$script:liveBag=@{session=$session;uid=$uid}}
    $script:markerJob=@{id=$id;directory=$dir;process=$p;started=Get-Date;kind='live';inventoryOnly=$inventoryOnly;allowUnlockLowPotential=$profile.allowUnlockLowPotential;allowEquippedDiscard=$profile.allowEquippedDiscard;upgrade=$profile.upgrade}
    return @{kind='live';state='starting';jobId=$id;inventoryOnly=$inventoryOnly}
}
function Accept-LiveDecision($Decision){
    if(-not$script:markerJob-or$script:markerJob.kind-ne'live'){throw '没有进行中的现场扫描。'}
    $file=Join-Path $script:markerJob.directory 'request.json';$request=ConvertFrom-Json ([IO.File]::ReadAllText($file,$utf8));Assert-LiveDecision $request $Decision ($script:markerJob.allowUnlockLowPotential-eq$true) ($script:markerJob.upgrade-eq$true) ($script:markerJob.allowEquippedDiscard-eq$true)|Out-Null
    if($request.requestId-notmatch'^[a-f0-9]{32}$'){throw '评分请求无效。'}
    $answer=Join-Path $script:markerJob.directory ('decision-'+$request.requestId+'.json')
    if(-not(Test-Path -LiteralPath $answer)){[IO.File]::WriteAllText($answer+'.tmp',(Json $Decision),$utf8);Move-Item -LiteralPath ($answer+'.tmp') -Destination $answer -Force}
    return @{state='accepted'}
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
