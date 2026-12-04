$ErrorActionPreference='Stop';$root=Split-Path $PSScriptRoot -Parent;. (Join-Path $root 'marker-core.ps1');. (Join-Path $root 'live-core.ps1');$checks=0
function Clone($v){ConvertFrom-Json (ConvertTo-Json -InputObject $v -Depth 20)}
function Assert($v,$label){if(-not$v){throw $label};$script:checks++}
$raw=@{_uid='synthetic';rarity=5;pieceName='synthetic';set_id='117';slot='Head';mainstat='HP';level=12;mainstat_value=587;substats=@(@{key='ATK';value=55},@{key='SPD';value=6},@{key='CRIT DMG';value=5.1},@{key='DEF';value=16});preview_substats=@();lock=$false;discard=$false;location=''}
foreach($value in @([double]::NaN,[double]::PositiveInfinity,[double]::NegativeInfinity,$null,0,-1,'55',$true)){
 $r=Clone $raw;$r.substats[0].value=$value;Assert (-not(Test-LiveIdentity $raw $r)) 'Identity rejects malformed substat'
 $r=Clone $raw;$r.mainstat_value=$value;Assert (-not(Test-LiveIdentity $raw $r)) 'Identity rejects malformed main'
}
foreach($key in @('set_id','pieceName','slot','mainstat','_uid','lock','discard','location')){
 $r=Clone $raw;switch($key){'lock'{$r.lock=$true};'discard'{$r.discard=$true};default{$r.$key='other'}}
 $bad=$false;try{Assert-LiveDecision @{requestId='a';observation=$raw} @{requestId='a';action='markDiscard';verified=$true;observation=$r;averagePotential=1}|Out-Null}catch{$bad=$true};Assert $bad ('Decision binding: '+$key)
}
$pixels=Clone $raw;$pixels|Add-Member -NotePropertyName numericImages -NotePropertyValue @('synthetic-only');$pixels|Add-Member -NotePropertyName numericFingerprint -NotePropertyValue 'current-pixels';$pixels.level=-1;$pixels.mainstat_value=0
$resolved=Clone $raw;$resolved|Add-Member -NotePropertyName numericFingerprint -NotePropertyValue 'current-pixels'
Assert (Assert-LiveObservation $pixels $resolved) 'Numeric handoff accepts matching frame and labels'
$resolved.numericFingerprint='old-pixels';$bad=$false;try{Assert-LiveObservation $pixels $resolved}catch{$bad=$true};Assert $bad 'Numeric handoff rejects another frame'
$resolved.numericFingerprint='current-pixels';$resolved.substats[0].key='DEF';$bad=$false;try{Assert-LiveObservation $pixels $resolved}catch{$bad=$true};Assert $bad 'Numeric handoff rejects changed stat labels'
$req=@{requestId='a';upgrade=$true;observation=$raw}
foreach($lower in @($null,79.99,[double]::NaN,[double]::PositiveInfinity,91)){$bad=$false;try{Assert-LiveDecision $req @{requestId='a';action='enhance';verified=$true;observation=(Clone $raw);targetLevel=15;averagePotential=90;averageLower=$lower} $true $true|Out-Null}catch{$bad=$true};Assert $bad 'Enhancement requires a valid lower bound of at least 80'}
Assert (Assert-LiveDecision $req @{requestId='a';action='enhance';verified=$true;observation=(Clone $raw);targetLevel=15;averagePotential=90;averageLower=80} $true $true) 'Exact lower boundary 80 permits the next stage'
$selectedRequest=@{requestId='a';optimize=$true;requireOwned=$true;upgrade=$true;characters=@(@{id='1217b1'});observation=$raw}
$selectedDecision=@{requestId='a';action='enhance';verified=$true;observation=(Clone $raw);targetLevel=15;averagePotential=90;averageLower=80;targetCharacterId='1217b1'}
Assert (Assert-LiveDecision $selectedRequest $selectedDecision $true $true) 'The exact selected enhanced form is permitted'
$selectedDecision.targetCharacterId='1217'
$bad=$false;try{Assert-LiveDecision $selectedRequest $selectedDecision $true $true|Out-Null}catch{$bad=$true}
Assert $bad 'The original form cannot substitute for the selected enhanced form'
$selectedRequest.observation=Clone $raw;$selectedRequest.observation.location='live-equipped'
$equippedDecision=@{requestId='a';action='markDiscard';verified=$true;observation=(Clone $selectedRequest.observation);averagePotential=10;targetCharacterId='1217b1'}
$bad=$false;try{Assert-LiveDecision $selectedRequest $equippedDecision $true $true $true|Out-Null}catch{$bad=$true}
Assert $bad 'Optimization rejects marking equipped relics even if legacy equipped permission is supplied'
$lockedHigh=Clone $raw;$lockedHigh.lock=$true
$enhance=@{requestId='a';action='enhance';verified=$true;observation=(Clone $lockedHigh);targetLevel=15;averagePotential=90;averageLower=80;unlockFirst=$true}
Assert (Assert-LiveDecision @{requestId='a';upgrade=$true;observation=$lockedHigh} $enhance $true $true) 'Locked high-potential relic can unlock only under the explicit enhancement job policy'
$bad=$false;try{Assert-LiveDecision @{requestId='a';upgrade=$false;observation=$lockedHigh} $enhance $true $false|Out-Null}catch{$bad=$true};Assert $bad 'Cleanup mode cannot unlock high-potential relics for enhancement'
$enhance.unlockFirst=$false;$bad=$false;try{Assert-LiveDecision @{requestId='a';upgrade=$true;observation=$lockedHigh} $enhance $true $true|Out-Null}catch{$bad=$true};Assert $bad 'Locked enhancement needs an explicit unlock decision'
foreach($n in @(0,3000)){Assert ((Get-LiveInventoryCount @(@{text=('遗器数量 '+$n+'/3000')}))-eq$n) 'Valid inventory capacity boundary'}
$bad=$false;try{Get-LiveInventoryCount @(@{text='遗器数量 9999/3000'})}catch{$bad=$true};Assert $bad 'OCR count beyond inventory capacity is rejected'
foreach($value in @('1',$true)){$bad=$false;try{Assert-LiveDecision @{requestId='a';observation=$raw} @{requestId='a';action='markDiscard';verified=$true;observation=(Clone $raw);averagePotential=$value}|Out-Null}catch{$bad=$true};Assert $bad 'Score must be a numeric value'}
$tokens=$null;$errors=$null;$ast=[Management.Automation.Language.Parser]::ParseFile((Join-Path $root 'server.ps1'),[ref]$tokens,[ref]$errors)
foreach($f in $ast.FindAll({param($n)$n-is[Management.Automation.Language.FunctionDefinitionAst]},$true)|Where-Object{$_.Name-eq'Get-MarkerStatus'}){Invoke-Expression $f.Extent.Text}
$job=Join-Path $root ('work/dead-worker-'+[Guid]::NewGuid().ToString('N'));[IO.Directory]::CreateDirectory($job)|Out-Null;$utf8=New-Object Text.UTF8Encoding($false)
$script:markerJob=@{kind='live';directory=$job;process=[pscustomobject]@{HasExited=$true};started=Get-Date}
[IO.File]::WriteAllText((Join-Path $job 'status.json'),(ConvertTo-Json @{state='awaitingScore';marked=2;request=@{requestId='stale'}} -Compress),$utf8)
[IO.File]::WriteAllText((Join-Path $job 'failure.log'),"Original worker error`nstack trace",$utf8)
$dead=Get-MarkerStatus;Assert ($dead.state-eq'failed'-and$dead.message-match'Original worker error'-and-not$dead.request) 'An exited worker reports its real error and removes the obsolete request'
[IO.File]::Delete((Join-Path $job 'status.json'))
$dead=Get-MarkerStatus;Assert ($dead.state-eq'failed'-and$dead.message-match'Original worker error') 'A cold-start failure reports the failure log before status exists'

# Execute the actual script in clean Windows PowerShell processes. Only copy the
# entry point and status module so native input cannot load even on regression.
$isolated=Join-Path $job 'isolated'
[IO.Directory]::CreateDirectory($isolated)|Out-Null
foreach($name in @('live.ps1','live-core.ps1')){Copy-Item -LiteralPath (Join-Path $root $name) -Destination $isolated}
$entry=Join-Path $isolated 'live.ps1'
foreach($upgrade in @($false,$true)){
    $cold=Join-Path $isolated ('startup-'+$upgrade)
    [IO.Directory]::CreateDirectory($cold)|Out-Null
    $planFile=Join-Path $cold 'plan.json'
    # An incompatible plan must stop before trying to open a game window.
    [IO.File]::WriteAllText($planFile,(ConvertTo-Json @{upgrade=(-not $upgrade)}),$utf8)
    $cmd=@('-NoProfile','-ExecutionPolicy','Bypass','-File',$entry,'-JobDirectory',$cold,'-PlanPath',$planFile)
    if($upgrade){$cmd+='-Upgrade'}
    & powershell.exe @cmd
    Assert ($LASTEXITCODE-eq 1) 'Cold-start invalid plan exits with failure'
    $status=ConvertFrom-Json (Read-LiveFile (Join-Path $cold 'status.json'))
    Assert ($status.state-eq'failed'-and$status.message-match'强化任务参数不一致') 'First status write works in the actual worker entry point'
    [IO.File]::WriteAllText((Join-Path $cold 'stop'),'stop',$utf8)
    & powershell.exe @cmd
    $status=ConvertFrom-Json (Read-LiveFile (Join-Path $cold 'status.json'))
    Assert ($LASTEXITCODE-eq 0-and$status.state-eq'stopped') 'Pre-start cancellation performs a clean status transition'
}
Write-Output ('Adversarial identity/decision checks passed: '+$checks+'; no native input or window access.')
