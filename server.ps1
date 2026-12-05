param([switch]$NoBrowser, [int]$Port = 0, [string]$DataRoot = '',[ValidateRange(0,5)][int]$ValidationMarks=0,[int]$ParentProcessId=0,[long]$ParentStartTicks=0)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Web
$base = $PSScriptRoot
$dataBase = if ($DataRoot) { [IO.Path]::GetFullPath($DataRoot) } else { $base }
$owner=$null
if($ParentProcessId){
    $owner=[Diagnostics.Process]::GetProcessById($ParentProcessId)
    if($owner.StartTime.ToUniversalTime().Ticks-ne$ParentStartTicks){throw '桌面进程已退出。'}
}
$sha=[Security.Cryptography.SHA256]::Create()
try{$key=[BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($dataBase.TrimEnd('\','/').ToUpperInvariant()))).Replace('-','')}
finally{$sha.Dispose()}
$serviceLock=New-Object Threading.Mutex($false,('Local\HSRRelicService-'+$key))
try{$acquired=$serviceLock.WaitOne(8000)}catch [Threading.AbandonedMutexException]{$acquired=$true}
if(-not$acquired){$serviceLock.Dispose();throw '同一数据目录仍有本机服务在运行。'}
$pagePath = Join-Path $base '星铁遗器整理助手.html'
$utf8 = New-Object System.Text.UTF8Encoding($false)
$token = [Guid]::NewGuid().ToString('N')
for($attempt=0;$attempt-lt 16;$attempt++){
    $bindPort=if($Port){$Port}else{Get-Random -Minimum 49152 -Maximum 65535}
    $listener=New-Object System.Net.Sockets.TcpListener([System.Net.IPAddress]::Loopback,$bindPort)
    try{$listener.Start();break}catch{
        $listener.Stop()
        if($Port-or$attempt-eq 15){throw}
    }
}
$listenPort = ([System.Net.IPEndPoint]$listener.LocalEndpoint).Port
$origin = 'http://127.0.0.1:' + $listenPort
$capture = $null
$markerJob = $null
$stopRequested = $false
$lastRequest = Get-Date
. (Join-Path $base 'upgrade-core.ps1')
. (Join-Path $base 'marker-core.ps1')
. (Join-Path $base 'live-core.ps1')
. (Join-Path $base 'live-server.ps1')
. (Join-Path $base 'roster-core.ps1')
. (Join-Path $base 'roster-server.ps1')
$releaseUrl = 'https://github.com/IceDynamix/reliquary-archiver/releases/download/v0.20.0/reliquary-archiver-pktmon-x64.exe'
$expectedHash = 'ce4a5bb00ba0c3d681772d9151ac2332934dd1b497926c3d7994f40c2a94cd9d'

function Send-Response($stream, [int]$status, [string]$content, [string]$contentType = 'application/json; charset=utf-8') {
    $bytes = $utf8.GetBytes($content)
    $reason = switch ($status) {200 {'OK'} 204 {'No Content'} 400 {'Bad Request'} 403 {'Forbidden'} 404 {'Not Found'} 405 {'Method Not Allowed'} 409 {'Conflict'} default {'Internal Server Error'}}
    $headers = "HTTP/1.1 $status $reason`r`nContent-Type: $contentType`r`nContent-Length: $($bytes.Length)`r`nConnection: close`r`nCache-Control: no-store`r`nX-Content-Type-Options: nosniff`r`nReferrer-Policy: no-referrer`r`n`r`n"
    $head = [System.Text.Encoding]::ASCII.GetBytes($headers)
    $stream.Write($head, 0, $head.Length)
    if ($bytes.Length -gt 0) { $stream.Write($bytes, 0, $bytes.Length) }
    $stream.Flush()
}

function Json($obj) { return ConvertTo-Json -InputObject $obj -Depth 40 -Compress }
function ConvertTo-Appearance($Body){
    if($null-eq$Body.opacity){throw '清晰度无效。'};$opacity=[double]$Body.opacity
    if([double]::IsNaN($opacity)-or[double]::IsInfinity($opacity)-or$opacity-lt .25-or$opacity-gt 1){throw '清晰度应在 25% 到 100% 之间。'}
    $id=[string]$Body.lastBackground;$credits=ConvertFrom-Json ([IO.File]::ReadAllText((Join-Path $base 'source/backgrounds/credits.json'),$utf8))
    if($id-and$id-notin @($credits.images|ForEach-Object{$_.id})){throw '角色图片不存在。'}
    return @{opacity=$opacity;lastBackground=$id}
}
function Get-Appearance {
    $file=Join-Path $dataBase 'appearance.json'
    if(Test-Path -LiteralPath $file){try{return ConvertTo-Appearance (ConvertFrom-Json ([IO.File]::ReadAllText($file,$utf8)))}catch{}}
    return @{opacity=.82;lastBackground=''}
}
function Save-Appearance($Body){
    $value=ConvertTo-Appearance $Body;[IO.Directory]::CreateDirectory($dataBase)|Out-Null
    $file=Join-Path $dataBase 'appearance.json';$temporary=$file+'.'+[Guid]::NewGuid().ToString('N')+'.tmp'
    [IO.File]::WriteAllText($temporary,(Json $value),$utf8);Move-Item -LiteralPath $temporary -Destination $file -Force
    return $value
}
function Send-OcrAsset($stream,[string]$Route){
    $name=$Route.Substring(5)
    if($name-notin @('tesseract.min.js','worker.min.js','tesseract-core-lstm.js','tesseract-core-lstm.wasm','eng.traineddata')){Send-Response $stream 404 (Json @{error='资源不存在'});return}
    $bytes=[IO.File]::ReadAllBytes((Join-Path $base ('source/ocr/'+$name)));$mime=if($name.EndsWith('.js')){'application/javascript'}elseif($name.EndsWith('.wasm')){'application/wasm'}else{'application/octet-stream'}
    $header=[Text.Encoding]::ASCII.GetBytes("HTTP/1.1 200 OK`r`nContent-Type: $mime`r`nContent-Length: $($bytes.Length)`r`nConnection: close`r`nCache-Control: private, max-age=86400`r`nX-Content-Type-Options: nosniff`r`n`r`n");$stream.Write($header,0,$header.Length);$stream.Write($bytes,0,$bytes.Length);$stream.Flush()
}

function Send-BackgroundAsset($stream,[string]$Route){
    $name=$Route.Substring('/source/backgrounds/'.Length)
    if($name-notmatch'^[a-z0-9-]+\.webp$'){Send-Response $stream 404 (Json @{error='资源不存在'});return}
    $credits=ConvertFrom-Json ([IO.File]::ReadAllText((Join-Path $base 'source/backgrounds/credits.json'),$utf8))
    if($name-notin @($credits.images|ForEach-Object{$_.id+'.webp'})){Send-Response $stream 404 (Json @{error='资源不存在'});return}
    Send-WebpAsset $stream ('source/backgrounds/'+$name)
}
function Send-WebpAsset($stream,[string]$RelativePath){
    $bytes=[IO.File]::ReadAllBytes((Join-Path $base $RelativePath))
    $header=[Text.Encoding]::ASCII.GetBytes("HTTP/1.1 200 OK`r`nContent-Type: image/webp`r`nContent-Length: $($bytes.Length)`r`nConnection: close`r`nCache-Control: private, max-age=86400`r`nX-Content-Type-Options: nosniff`r`n`r`n");$stream.Write($header,0,$header.Length);$stream.Write($bytes,0,$bytes.Length);$stream.Flush()
}
function Read-LocalRequest($stream) {
    $headerBytes=New-Object IO.MemoryStream
    $tail=0
    try{
        while($true){$b=$stream.ReadByte();if($b -lt 0){throw '请求提前结束'};$headerBytes.WriteByte([byte]$b);$tail=(($tail -shl 8) -bor $b) -band 0xffffffffL;if($tail -eq 0x0d0a0d0a){break};if($headerBytes.Length -gt 16384){throw '请求头过大'}}
        $lines=[Text.Encoding]::ASCII.GetString($headerBytes.ToArray()).Split(@("`r`n"),[StringSplitOptions]::None)
    }finally{$headerBytes.Dispose()}
    $pieces=$lines[0].Split(' ');if($pieces.Count -lt 2){throw '请求格式无效'}
    $headers=@{};foreach($line in $lines[1..($lines.Length-1)]){$colon=$line.IndexOf(':');if($colon -gt 0){$headers[$line.Substring(0,$colon).ToLowerInvariant()]=$line.Substring($colon+1).Trim()}}
    $length=0;if($headers['content-length']){if(-not [int]::TryParse($headers['content-length'],[ref]$length) -or $length -lt 0 -or $length -gt 6291456){throw '请求体过大或长度无效'}}
    $bytes=New-Object byte[] $length;$offset=0;while($offset -lt $length){$n=$stream.Read($bytes,$offset,$length-$offset);if($n -le 0){throw '请求体不完整'};$offset+=$n}
    return @{method=$pieces[0];route=$pieces[1].Split('?')[0];headers=$headers;body=$utf8.GetString($bytes)}
}
function Receive-LocalClient($Waiting){
    $now=[DateTime]::UtcNow
    while($Waiting.Count-lt 64-and$listener.Pending()){
        $Waiting.Add(@{client=$listener.AcceptTcpClient();until=$now.AddSeconds(8)})
    }
    for($index=0;$index-lt$Waiting.Count;){
        $entry=$Waiting[$index]
        $ready=$entry.client.Client.Poll(0,[Net.Sockets.SelectMode]::SelectRead)
        if($ready-and$entry.client.Available-gt 0){
            $Waiting.RemoveAt($index)
            return $entry.client
        }
        if($now-ge$entry.until-or$ready){
            $entry.client.Close()
            $Waiting.RemoveAt($index)
        }else{$index++}
    }
}

function Get-MarkerStatus {
    $ready=$true
    if(-not$script:markerJob){return @{state='idle';calibrated=$ready;message='尚未启动游戏内标记。'}}
    $file=Join-Path $script:markerJob.directory 'status.json';$state=$null;$exited=$false
    try{$exited=$script:markerJob.process.HasExited}catch{}
    if(Test-Path -LiteralPath $file){try{$state=ConvertFrom-Json (Read-LiveFile $file)}catch{}}
    if($script:markerJob.loadout){
      $item=Get-Item -LiteralPath $file -ErrorAction SilentlyContinue
      $lastUpdate=if($item-and$item.LastWriteTime-gt$script:markerJob.started){$item.LastWriteTime}else{$script:markerJob.started}
      $recovery=Repair-LoadoutJob $state $exited $lastUpdate
      if($recovery){return $recovery}
    }
    $detail=''
    if($exited-and(-not$state-or$state.state-in @('starting','calibrating','running','awaitingScore'))){
      $log=Join-Path $script:markerJob.directory 'failure.log'
      try{if(Test-Path -LiteralPath $log){$detail=((Read-LiveFile $log)-split '\r?\n')[0]}}catch{}
    }
    if($state){
      if($state.state-in @('starting','calibrating','running','awaitingScore')-and$exited){
        $state|Add-Member -NotePropertyName state -NotePropertyValue 'failed' -Force
        $state.PSObject.Properties.Remove('request')
        $message=if($detail){'执行中断：'+$detail}else{'执行进程已退出，已确认标记 '+[int]$state.marked+' 件。请查看本次记录。'}
        $state|Add-Member -NotePropertyName message -NotePropertyValue $message -Force
      }
      if($script:markerJob.kind-eq'upgrade'-and([int]$state.confirmedSteps-gt 0-or[int]$state.marked-gt 0)-and$script:capture){$script:capture.invalidated=$true}
      $state|Add-Member -NotePropertyName calibrated -NotePropertyValue $ready -Force
      $state|Add-Member -NotePropertyName kind -NotePropertyValue $script:markerJob.kind -Force
      return $state
    }
    if($exited){
      $message=if($detail){'启动失败：'+$detail}else{'执行进程已退出，尚未生成有效状态记录。请查看本次任务记录。'}
      return @{state='failed';kind=$script:markerJob.kind;replacementMark=$script:markerJob.replacementMark;calibrated=$ready;message=$message}
    }
    return @{state='starting';kind=$script:markerJob.kind;loadout=$script:markerJob.loadout;replacementMark=$script:markerJob.replacementMark;upgrade=$script:markerJob.upgrade;calibrated=$ready;message='正在等待管理员授权并准备本机识别…'}
}

function Assert-MarkerIdle {
    $state=Get-MarkerStatus
    if($state.state -in @('running','starting','calibrating','awaitingScore','recovering')){throw '正在处理遗器，请先停止当前任务。'}
}
function Suspend-MarkerForExit {
    if($script:markerJob){
        $signal=if($script:markerJob.loadout){'pause'}else{'stop'}
        Write-LiveFile (Join-Path $script:markerJob.directory $signal) 'desktop closed'
    }
}
function Start-GameWorker([string]$Arguments){
    $identity=[Security.Principal.WindowsIdentity]::GetCurrent();$principal=New-Object Security.Principal.WindowsPrincipal($identity)
    if($principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)){return Start-Process -FilePath 'powershell.exe' -ArgumentList $Arguments -WindowStyle Hidden -PassThru}
    return Start-Process -FilePath 'powershell.exe' -ArgumentList $Arguments -Verb RunAs -WindowStyle Hidden -PassThru
}

function Start-MarkerWorker([string]$Mode,$Plan,[bool]$Preview) {
    if($Mode -notin @('Run','Upgrade')){throw '本版本自动定位，不再需要手动校准。'}
    Assert-MarkerIdle
    $jobId=(Get-Date -Format 'yyyyMMdd-HHmmss')+'-'+[Guid]::NewGuid().ToString('N').Substring(0,8)
    $dir=Join-Path (Join-Path $dataBase 'marker-runs') $jobId
    [IO.Directory]::CreateDirectory($dir)|Out-Null
    $worker=if($Mode -eq 'Upgrade'){'upgrade.ps1'}else{'marker.ps1'}
    $args='-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "'+(Join-Path $base $worker)+'" -Mode '+$Mode+' -JobDirectory "'+$dir+'" -DataRoot "'+$dataBase+'"'
    if($Mode -in @('Run','Upgrade')){
        $planFile=Join-Path $dir 'plan.json'
        [IO.File]::WriteAllText($planFile,(ConvertTo-Json $Plan -Depth 40 -Compress),$utf8)
        $args+=' -PlanPath "'+$planFile+'"';if($Preview){$args+=' -PreviewOnly'}
    }
    $process=Start-GameWorker $args
    $script:markerJob=@{id=$jobId;directory=$dir;process=$process;started=Get-Date;kind=$(if($Mode -eq 'Upgrade'){'upgrade'}else{'marker'})}
    return @{state='starting';jobId=$jobId;message='已启动，请按游戏内提示操作。'}
}

function Get-CanonicalMarkerStat([string]$Stat){
    if($Stat -in @('HP_','ATK_','DEF_')){return $Stat.TrimEnd('_')+'%'}
    return $Stat.TrimEnd('_')
}

function Get-CanonicalMarkerMainStat([string]$Stat,[string]$Slot){
    $key=Get-CanonicalMarkerStat $Stat
    if(($Slot -replace '\s','') -in @('Body','Feet','PlanarSphere','LinkRope') -and $key -in @('HP','ATK','DEF')){$key+='%'}
    return $key
}

function Get-MarkerVisibleValue([string]$Stat,[double]$Value){
    if($Stat -in @('HP','ATK','DEF','SPD')){return [Math]::Floor($Value+0.00001)}
    return [Math]::Floor($Value*10+0.00001)/10
}

function Validate-MarkerPlan($Plan) {
    if($script:capture -and $script:capture.invalidated){throw '遗器已变化，请重新读取背包。'}
    if(-not $script:capture -or $script:capture.state -ne 'complete' -or $Plan.captureId -ne $script:capture.id){throw '请先用“一键读取背包”重新读取本次账号，再开始自动标记。'}
    if(((Get-Date)-$script:capture.started).TotalMinutes -gt 30){throw '背包快照已超过 30 分钟，请重新读取后标记。'}
    if($Plan.schema -ne 'hsr-marker-plan-v1' -or $Plan.allowSalvage -ne $false -or @($Plan.candidates).Count -lt 1 -or @($Plan.candidates).Count -gt 3000){throw '标记清单无效。'}
    $snapshot=ConvertFrom-Json $script:capture.json
    if($Plan.inventoryCount -ne @($snapshot.relics).Count -or $Plan.inventoryCount -gt 3000){throw '背包总数与本次快照不一致，请重新读取。'}
    $inventory=@{};foreach($r in $snapshot.relics){$id=[string]$r._uid;if($inventory.ContainsKey($id)){throw '原始背包含重复 ID，请重新读取。'};$inventory[$id]=$r}
    $data=ConvertFrom-Json ([IO.File]::ReadAllText((Join-Path $base 'source\data.json'),$utf8))
    $seen=@{};$seenIds=@{};$total=0
    foreach($c in $Plan.candidates){
        if($c.enhance-eq 15){throw '+15 遗器受保护。'}
        if(-not $c.key -or $seen.ContainsKey([string]$c.key)){throw '标记指纹不完整或重复。'};$seen[[string]$c.key]=$true
        if($c.count -ne @($c.ids).Count -or $c.count -lt 1){throw '标记数量不一致。'}
        $piece=$data.pieceNames.([string]$c.setId).([string]$c.part)
        if(-not $piece -or $piece -ne $c.pieceName -or $data.sets.([string]$c.setId).name -ne $c.setName){throw '遗器名称与内置资料不匹配。'}
        foreach($id in $c.ids){
            if($seenIds.ContainsKey([string]$id)){throw '候选 ID 重复，请重新筛选。'};$seenIds[[string]$id]=$true
            $r=$inventory[[string]$id]
            if(-not $r -or $r.rarity -ne 5 -or $r.lock -ne $false -or $r.discard -ne $false -or $r.location -cne '' -or $r.level -ne $c.enhance -or [string]$r.set_id -ne [string]$c.setId -or ($r.slot -replace '\s','') -ne $c.part){throw '候选与新背包不一致，或已锁定、装备、弃置，请重新读取。'}
            if((Get-CanonicalMarkerMainStat $r.mainstat $r.slot) -ne $c.main.stat){throw '主属性与新背包不一致。'}
            # A visual group can contain 3 active + 1 preview or 4 active stats.
            # The frontend only groups items when every member has the same low-score decision.
            # Validate the complete visible fingerprint, including preview values.
            $allVisual=@($r.substats)+@($r.preview_substats|Where-Object{$null -ne $_})
            if(@($c.visualSubstats).Count -ne $allVisual.Count){throw '预览词条数量与背包不一致。'}
            foreach($sub in $c.visualSubstats){$raw=@($allVisual|Where-Object{(Get-CanonicalMarkerStat $_.key) -eq $sub.stat});if($raw.Count -ne 1 -or [Math]::Abs((Get-MarkerVisibleValue $sub.stat $raw[0].value)-(Get-MarkerVisibleValue $sub.stat $sub.value)) -gt 0.0001){throw '预览词条与背包不一致。'}}
            $total++
        }
    }
    if($total -ne $Plan.total -or $total -gt 3000){throw '候选总数无效。'}
    return $true
}

function Validate-UpgradePlan($Plan){
    if($Plan.operation -ne 'upgrade' -or $Plan.policy.step -ne 3 -or $Plan.policy.threshold -ne 80 -or $Plan.policy.maxLevel -ne 15 -or $Plan.policy.maxRelicMaterialRarity -ne 4 -or $Plan.policy.allowLockedMaterials -ne $false -or $Plan.policy.allowEquippedMaterials -ne $false -or $Plan.allowSalvage -ne $false){throw '强化规则不符合已设定的 +3 / 80 分 / 四星材料规则。'}
    Validate-MarkerPlan $Plan|Out-Null
    $data=ConvertFrom-Json ([IO.File]::ReadAllText((Join-Path $base 'source\data.json'),$utf8))
    if(@($Plan.targetIds).Count -lt 1 -or @($Plan.targetIds).Count -gt 120){throw '强化评分角色列表无效。'}
    foreach($id in $Plan.targetIds){if(-not $data.profiles.([string]$id)){throw '强化评分角色未收录。'}}
    foreach($c in $Plan.candidates){if($c.enhance -ge 15 -or $c.enhance%3 -ne 0 -or @($c.initialScores).Count -ne $c.count){throw '强化候选等级或初始评分不完整。'}}
    return $true
}
function Accept-UpgradeDecision($Decision){
    if(-not $script:markerJob -or $script:markerJob.kind -ne 'upgrade'){throw '没有运行中的强化任务。'}
    $requestFile=Join-Path $script:markerJob.directory 'request.json'
    if(-not(Test-Path -LiteralPath $requestFile)){throw '当前没有待回应的强化评分。'}
    $request=ConvertFrom-Json ([IO.File]::ReadAllText($requestFile,$utf8))
    if($request.requestId -notmatch '^[a-f0-9]{32}$' -or $Decision.requestId -ne $request.requestId){throw '强化评分回应已过期。'}
    Assert-UpgradeDecision $request $Decision|Out-Null
    $file=Join-Path $script:markerJob.directory ('decision-'+$request.requestId+'.json')
    if(-not(Test-Path -LiteralPath $file)){[IO.File]::WriteAllText($file+'.tmp',(Json $Decision),$utf8);Move-Item -LiteralPath ($file+'.tmp') -Destination $file -Force}
    return @{state='accepted';requestId=$request.requestId}
}

function Get-OpenLiveGameSession {
    $windows = @([Diagnostics.Process]::GetProcessesByName('StarRail'))
    try {
        $visible = @($windows | Where-Object { $_.MainWindowHandle -ne [IntPtr]::Zero })
        if ($visible.Count -eq 1) {
            Get-LiveGameSession ([pscustomobject]@{ProcessId=$visible[0].Id;Handle=$visible[0].MainWindowHandle})
        }
    } catch { } finally {
        foreach ($window in $windows) { $window.Dispose() }
    }
}

function Test-CaptureRunning($Capture) {
    if (-not $Capture -or -not $Capture.process) { return $false }
    try { return -not $Capture.process.HasExited } catch { return $false }
}

function Start-Capture {
    Assert-MarkerIdle
    if (Test-CaptureRunning $script:capture) {
        throw 'Reliquary 仍在等待上一次导出，最多等待两分钟。'
    }
    $gameSession = Get-OpenLiveGameSession
    if (-not $gameSession) { throw '请打开一个星铁客户端，停在列车登录页。' }
    $toolsDir = Join-Path $dataBase 'tools'
    $captureDir = Join-Path $dataBase 'captures'
    $pendingDir = Join-Path $captureDir 'pending'
    [IO.Directory]::CreateDirectory($toolsDir) | Out-Null
    [IO.Directory]::CreateDirectory($pendingDir) | Out-Null
    $exe = Join-Path $toolsDir 'reliquary-archiver-pktmon-x64.exe'
    $bundled = Join-Path $base 'tools\reliquary-archiver-pktmon-x64.exe'
    if (Test-Path -LiteralPath $bundled) { $exe = $bundled }
    if (-not (Test-Path -LiteralPath $exe)) {
        [System.Net.ServicePointManager]::SecurityProtocol = [System.Net.SecurityProtocolType]::Tls12
        $partial = $exe + '.part'
        try {
            Invoke-WebRequest -Uri $releaseUrl -OutFile $partial -UseBasicParsing -TimeoutSec 100
            $hash = (Get-FileHash -LiteralPath $partial -Algorithm SHA256).Hash.ToLowerInvariant()
            if ($hash -ne $expectedHash) { throw 'Reliquary 下载校验失败，请从官方发布页重新下载指定版本。' }
            Move-Item -LiteralPath $partial -Destination $exe -Force
        } catch {
            if (Test-Path -LiteralPath $partial) { Remove-Item -LiteralPath $partial -Force }
            throw ('无法准备 Reliquary：' + $_.Exception.Message + '。可以手动下载 v0.20.0 的 pktmon-x64 版本放入 tools 文件夹，或直接导入 JSON。')
        }
    }
    if ((Get-FileHash -LiteralPath $exe -Algorithm SHA256).Hash.ToLowerInvariant() -ne $expectedHash) {
        throw 'tools 文件夹中的 Reliquary 不是已校验的 v0.20.0 PktMon 版本。请使用官方对应版本，或手动导出 JSON 后导入。'
    }
    $name = '背包-' + (Get-Date -Format 'yyyyMMdd-HHmmss') + '-' + [Guid]::NewGuid().ToString('N').Substring(0,6)
    $output = Join-Path $pendingDir ($name + '.json')
    $arguments = '--headless --exit-after-capture --timeout 120 --no-update "' + $output + '"'
    try {
        $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
        $principal = New-Object Security.Principal.WindowsPrincipal($identity)
        $elevation = @{}
        if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) { $elevation.Verb = 'RunAs' }
        $process = Start-Process -FilePath $exe -ArgumentList $arguments -WindowStyle Hidden -PassThru @elevation
    } catch {
        throw ('读取未启动：' + $_.Exception.Message + '。读取登录流量需要管理员授权。')
    }
    $script:liveBag = $null
    $script:capture = @{
        id=$name; state='running'; process=$process; output=$output; started=Get-Date; session=$gameSession
        message='请在星铁列车登录页点击「开始游戏」。已在游戏内时，先返回列车登录页。'
    }
    return @{state='running'; message=$script:capture.message}
}

function Stop-Capture {
    $c = $script:capture
    if ($c -and $c.state -eq 'running' -and [IO.File]::Exists($c.output) -and -not (Test-CaptureRunning $c)) {
        Capture-Status | Out-Null
    }
    if ($c -and $c.state -eq 'complete') {
        return @{state='complete';message='背包已导出，正在载入。'}
    }
    if ($c -and $c.state -eq 'failed') {
        return @{state='failed';message=$c.message}
    }
    if ($c -and $c.state -eq 'running') {
        $c.state = 'stopped'
        $c.message = '已停止等待。这次结果不会载入，Reliquary 会自行退出。'
    }
    return @{state='stopped';message='已停止等待。'}
}

function Capture-Status {
    if (-not $script:capture) { return Json @{state='idle'; message='尚未启动读取。'} }
    $c = $script:capture
    if ($c.state -eq 'complete') {
        $ready = [bool]$c.ready
        return '{"state":"complete","ready":'+(Json $ready)+',"captureId":'+(Json $c.id)+',"data":'+$c.json+'}'
    }
    if ($c.state -in @('failed','stopped')) { return Json @{state=$c.state; message=$c.message} }
    $exited = -not (Test-CaptureRunning $c)
    if ($exited -and [IO.File]::Exists($c.output)) {
        try {
            $raw = Read-LiveFile $c.output
            $parsed = ConvertFrom-Json -InputObject $raw
            if ($parsed.relics -is [array]) {
                $archive = Join-Path (Join-Path $dataBase 'captures') ($c.id + '.json')
                [IO.File]::Move($c.output,$archive)
                $uid = if ([string]$parsed.metadata.uid -match '^\d{8,10}$') { [string]$parsed.metadata.uid }
                if ($uid -and $c.session -and $c.session -ceq (Get-OpenLiveGameSession)) {
                    $script:liveBag = @{session=$c.session;uid=$uid}
                }
                $c.state = 'complete'; $c.json = $raw; $c.ready = [bool]$uid
                return '{"state":"complete","ready":'+(Json $c.ready)+',"captureId":'+(Json $c.id)+',"data":'+$raw+'}'
            }
        } catch {
            $c.state = 'failed'
            $c.message = 'Reliquary 已结束，无法载入导出文件。'+$_.Exception.Message
            return Json @{state=$c.state;message=$c.message}
        }
    }
    if ($exited -or ((Get-Date) - $c.started).TotalSeconds -gt 130) {
        $c.state = 'failed'
        $c.message = 'Reliquary 未取得背包。请先返回列车登录页，点击「快速读取背包」，再点游戏内的「开始游戏」。'
        if ($exited -and $c.process.ExitCode) { $c.message = 'Reliquary 退出码 '+$c.process.ExitCode+'。'+$c.message }
        return Json @{state='failed';message=$c.message}
    }
    return Json @{state='running';message=$c.message}
}

function Get-SavedCapture([switch]$ReliquaryOnly) {
    $dir = Join-Path $dataBase 'captures'
    $files = @(Get-ChildItem -LiteralPath $dir -Filter '*.json' -File -ErrorAction SilentlyContinue |
        Sort-Object LastWriteTimeUtc -Descending)
    foreach ($file in $files) {
        if ($file.Length -gt 47185920) { continue }
        try {
            $raw = Read-LiveFile $file.FullName
            $data = ConvertFrom-Json $raw
            if ($data.relics -is [array]) {
                $uid = [string]$data.metadata.uid
                $complete = -not ($data.metadata.partial -or $data.metadata.unrecognized -or $data.metadata.pending -or $data.metadata.unconfirmedAccount)
                $trusted = $data.source -cin @('reliquary_archiver','当前游戏画面')
                $verifiedUid=if($complete -and $trusted -and $uid -match '^\d{8,10}$'){$uid}
                if($ReliquaryOnly -and ($data.source -cne 'reliquary_archiver' -or -not $verifiedUid)){continue}
                return @{raw=$raw; uid=$verifiedUid; capturedAt=$file.LastWriteTimeUtc.ToString('o')}
            }
        } catch { }
    }
}

function Get-LatestCapture {
    $saved = Get-SavedCapture
    if ($saved) { return '{"state":"saved","ready":'+(Json ([bool]$saved.uid))+',"data":'+$saved.raw+'}' }
    return Json @{state='empty';ready=$false}
}

Restore-ActiveLoadoutJob
Write-Output ('RELIC_URL=' + $origin + '/')
if (-not $NoBrowser) { Start-Process ($origin + '/') }
$nextLoadoutHealthCheck=Get-Date
$waitingClients=New-Object 'Collections.Generic.List[hashtable]'
try {
    while (-not $stopRequested) {
        if($owner-and$owner.HasExited){Suspend-MarkerForExit;break}
        if($script:markerJob.loadout-and(Get-Date)-ge$nextLoadoutHealthCheck){
            $nextLoadoutHealthCheck=(Get-Date).AddSeconds(2)
            try{Get-MarkerStatus|Out-Null}catch{}
        }
        $client=Receive-LocalClient $waitingClients
        if (-not $client) {
            if (-not$script:markerJob.loadout-and((Get-Date)-$lastRequest).TotalHours-gt 4) { break }
            Start-Sleep -Milliseconds 70
            continue
        }
        $client.ReceiveTimeout = 4000
        $client.SendTimeout = 10000
        $stream = $client.GetStream()
        try {
            $request=Read-LocalRequest $stream
            $method=$request.method;$route=$request.route;$headers=$request.headers
            $lastRequest = Get-Date
            if ($headers['host'] -ne ('127.0.0.1:' + $listenPort)) {
                Send-Response $stream 403 (Json @{error='无效主机'})
            } elseif ($route -eq '/' -and $method -eq 'GET') {
                $html = [System.IO.File]::ReadAllText($pagePath, $utf8)
                $config = '<script>globalThis.LOCAL_CONFIG={token:"' + $token + '",appearance:'+(Json (Get-Appearance))+',roster:'+(Json (Get-AccountRoster))+',optimizationRoster:'+(Json (Get-OptimizationRoster))+',loadoutRoster:'+(Json (Get-LoadoutRoster))+',hasMarch7Wearing:'+(Json (Test-Path -LiteralPath (Join-Path $dataBase 'march7-wearing.json')))+',bagReady:'+(Json ([bool]$script:liveBag))+'};</script>'
                $html = $html.Replace('<script>', $config + '<script>')
                Send-Response $stream 200 $html 'text/html; charset=utf-8'
            } elseif ($route -eq '/favicon.ico') {
                Send-Response $stream 204 ''
            } elseif ($route.StartsWith('/ocr/') -and $method -eq 'GET') {
                Send-OcrAsset $stream $route
            } elseif ($route.StartsWith('/source/backgrounds/') -and $method -eq 'GET') {
                Send-BackgroundAsset $stream $route
            } elseif ($route -ceq '/source/avatars/five-stars.webp' -and $method -eq 'GET') {
                Send-WebpAsset $stream 'source/avatars/five-stars.webp'
            } elseif ($route.StartsWith('/api/')) {
                if ($headers['x-relic-token'] -ne $token -or ($headers['origin'] -and $headers['origin'] -ne $origin)) {
                    Send-Response $stream 403 (Json @{error='请求校验失败，请从本机工具页面重试。'})
                } elseif ($route -eq '/api/roster' -and $method -eq 'GET') {
                    Send-Response $stream 200 (Json (Get-AccountRoster))
                } elseif ($route -eq '/api/roster' -and $method -eq 'POST') {
                    try{Send-Response $stream 200 (Json (Save-ManualRoster (ConvertFrom-Json $request.body)))}catch{Send-Response $stream 400 (Json @{error=$_.Exception.Message})}
                } elseif ($route -eq '/api/roster/discard' -and $method -eq 'POST') {
                    try{Send-Response $stream 200 (Json (Save-DiscardRoster (ConvertFrom-Json $request.body)))}catch{Send-Response $stream 400 (Json @{error=$_.Exception.Message})}
                } elseif ($route -eq '/api/roster/optimization' -and $method -eq 'POST') {
                    try{Send-Response $stream 200 (Json (Save-OptimizationRoster (ConvertFrom-Json $request.body)))}catch{Send-Response $stream 400 (Json @{error=$_.Exception.Message})}
                } elseif ($route -eq '/api/loadout/roster' -and $method -eq 'POST') {
                    try{Send-Response $stream 200 (Json (Save-LoadoutRoster (ConvertFrom-Json $request.body)))}catch{Send-Response $stream 400 (Json @{error=$_.Exception.Message})}
                } elseif ($route -eq '/api/loadout/baseline' -and $method -eq 'GET') {
                    try{Send-Response $stream 200 (Json (Get-LoadoutBaseline).baseline)}catch{Send-Response $stream 400 (Json @{error=$_.Exception.Message})}
                } elseif ($route -eq '/api/loadout/wearing' -and $method -eq 'GET') {
                    Send-Response $stream 200 (Json (Get-March7Wearing))
                } elseif ($route -eq '/api/loadout/wearing' -and $method -eq 'POST') {
                    try{Send-Response $stream 200 (Json (Save-March7Wearing (ConvertFrom-Json $request.body)))}catch{Send-Response $stream 400 (Json @{error=$_.Exception.Message})}
                } elseif ($route -eq '/api/loadout/inventory' -and $method -eq 'GET') {
                    $saved=Get-SavedCapture -ReliquaryOnly
                    if($saved.uid){Send-Response $stream 200 $saved.raw}else{Send-Response $stream 400 (Json @{error='请先快速读取背包。'})}
                } elseif ($route -eq '/api/loadout/run' -and $method -eq 'GET') {
                    try{Send-Response $stream 200 (Json (Get-LoadoutRun))}catch{Send-Response $stream 400 (Json @{error=$_.Exception.Message})}
                } elseif ($route -eq '/api/loadout/mark-replaced' -and $method -eq 'POST') {
                    try{Send-Response $stream 200 (Json (Start-LoadoutReplacementMark (ConvertFrom-Json $request.body)))}catch{Send-Response $stream 400 (Json @{error=$_.Exception.GetBaseException().Message})}
                } elseif ($route -eq '/api/appearance' -and $method -eq 'GET') {
                    Send-Response $stream 200 (Json (Get-Appearance))
                } elseif ($route -eq '/api/appearance' -and $method -eq 'POST') {
                    try{Send-Response $stream 200 (Json (Save-Appearance (ConvertFrom-Json $request.body)))}catch{Send-Response $stream 400 (Json @{error=$_.Exception.Message})}
                } elseif ($route -eq '/api/capture/start' -and $method -eq 'POST') {
                    try { Send-Response $stream 200 (Json (Start-Capture)) } catch { Send-Response $stream 400 (Json @{error=$_.Exception.Message}) }
                } elseif ($route -eq '/api/capture/status' -and $method -eq 'GET') {
                    Send-Response $stream 200 (Capture-Status)
                } elseif ($route -eq '/api/capture/stop' -and $method -eq 'POST') {
                    Send-Response $stream 200 (Json (Stop-Capture))
                } elseif ($route -eq '/api/capture/latest' -and $method -eq 'GET') {
                    Send-Response $stream 200 (Get-LatestCapture)
                } elseif ($route -eq '/api/marker/status' -and $method -eq 'GET') {
                    Send-Response $stream 200 (Json (Get-MarkerStatus))
                } elseif ($route -eq '/api/live/start' -and $method -eq 'POST') {
                    try{Send-Response $stream 200 (Json (Start-LiveWorker (ConvertFrom-Json $request.body)))}catch{Send-Response $stream 400 (Json @{error=$_.Exception.GetBaseException().Message})}
                } elseif ($route -eq '/api/live/decision' -and $method -eq 'POST') {
                    try{Send-Response $stream 200 (Json (Accept-LiveDecision (ConvertFrom-Json $request.body)))}catch{Send-Response $stream 400 (Json @{error=$_.Exception.Message})}
                } elseif ($route -eq '/api/live/snapshot' -and $method -eq 'GET') {
                    try{Send-Response $stream 200 (Get-LiveSnapshot)}catch{Send-Response $stream 400 (Json @{error=$_.Exception.Message})}
                } elseif ($route -eq '/api/marker/calibrate' -and $method -eq 'POST') {
                    try{Send-Response $stream 200 (Json (Start-MarkerWorker 'Calibrate' $null $false))}catch{Send-Response $stream 400 (Json @{error=$_.Exception.Message})}
                } elseif ($route -eq '/api/marker/start' -and $method -eq 'POST') {
                    try{throw '请使用当前账号的“开始筛选并标记”，旧快照执行入口已停用。'}catch{Send-Response $stream 400 (Json @{error=$_.Exception.Message})}
                } elseif ($route -eq '/api/upgrade/start' -and $method -eq 'POST') {
                    try{throw '请使用当前账号的“开始强化并弃置”，旧快照执行入口已停用。'}catch{Send-Response $stream 400 (Json @{error=$_.Exception.Message})}
                } elseif ($route -eq '/api/upgrade/plan' -and $method -eq 'GET') {
                    if($script:markerJob -and $script:markerJob.kind -eq 'upgrade'){Send-Response $stream 200 ([IO.File]::ReadAllText((Join-Path $script:markerJob.directory 'plan.json'),$utf8))}else{Send-Response $stream 404 (Json @{error='没有运行中的强化任务。'})}
                } elseif ($route -eq '/api/upgrade/decision' -and $method -eq 'POST') {
                    try{Send-Response $stream 200 (Json (Accept-UpgradeDecision (ConvertFrom-Json $request.body)))}catch{Send-Response $stream 400 (Json @{error=$_.Exception.Message})}
                } elseif ($route -eq '/api/marker/stop' -and $method -eq 'POST') {
                    if($script:markerJob){[IO.File]::WriteAllText((Join-Path $script:markerJob.directory 'stop'),'stop',$utf8)}
                    Send-Response $stream 200 (Json @{state='stopping';message='已请求停止，脚本会在下一次输入前停下。'})
                } elseif ($route -eq '/api/health' -and $method -eq 'GET') {
                    Send-Response $stream 200 (Json @{state='ok';version='1.7.6';capture='Reliquary v0.20.0';scoring='Fribbels';marker='Chinese Windows OCR'})
                } elseif ($route -eq '/api/exit' -and $method -eq 'POST') {
                    Suspend-MarkerForExit
                    Send-Response $stream 200 (Json @{state='closing'})
                    $stopRequested = $true
                } else { Send-Response $stream 404 (Json @{error='接口不存在'}) }
            } else { Send-Response $stream 404 (Json @{error='页面不存在'}) }
        } catch {
            try { Send-Response $stream 500 (Json @{error='本机服务处理失败：' + $_.Exception.Message}) } catch { }
        } finally {
            $stream.Dispose()
            $client.Close()
        }
    }
} finally {
    foreach($entry in $waitingClients){$entry.client.Close()}
    $listener.Stop()
    if($owner){$owner.Dispose()}
    $serviceLock.ReleaseMutex()
    $serviceLock.Dispose()
}
