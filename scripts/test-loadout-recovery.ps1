$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot -Parent
$tokens=$null;$parseErrors=$null
$ast=[Management.Automation.Language.Parser]::ParseFile((Join-Path $root 'live.ps1'),[ref]$tokens,[ref]$parseErrors)
if($parseErrors){throw $parseErrors[0].Message}
$fn=$ast.Find({param($node)$node-is[Management.Automation.Language.FunctionDefinitionAst]-and$node.Name-eq'Invoke-LiveWithRecovery'},$true)
. ([scriptblock]::Create($fn.Extent.Text))
$JobDirectory=Join-Path $root ('work/recovery-'+[Guid]::NewGuid().ToString('N'))
[IO.Directory]::CreateDirectory($JobDirectory)|Out-Null
function Assert($condition,$message){if(-not$condition){throw $message}}
function Save-State($name,$message){$script:state.state=$name}
function Save-LiveFailure($errorRecord,[bool]$retry=$false){
    if($errorRecord.Exception.GetBaseException()-is[OperationCanceledException]){$script:state.state='stopped';return 0}
    $script:state.state=if($retry){'recovering'}else{'failed'}
    return 1
}
function Start-Sleep([int]$Milliseconds){$script:virtualMs+=$Milliseconds}
function Reset-Model {
    $script:state=@{confirmedSteps=3;marked=7;passes=1;scanned=1500}
    $script:plan=@{loadout=$true}
    $script:virtualMs=0;$script:cancelAfterMs=0;$script:attempts=0
}
function Check-Stop {
    if($script:cancelAfterMs-and$script:virtualMs-ge$script:cancelAfterMs){throw(New-Object OperationCanceledException('Cancelled in test'))}
}

Reset-Model
$result=Invoke-LiveWithRecovery {
    $script:attempts++
    if($script:virtualMs-lt 86400000){throw 'Simulated OCR or browser failure'}
    $script:state.scanComplete=$true
    Save-State 'complete' ''
}
Assert ($result-eq 0-and$virtualMs-ge 86400000-and$state.state-eq'complete') 'Retry continues after a virtual full day of recoverable failures'
Assert ($state.passes-eq$attempts-and$state.confirmedSteps-eq 3-and$state.marked-eq 7-and$state.scanned-eq 0) 'Recovery restarts the complete scan and preserves confirmed changes'
$dayAttempts=$attempts

Reset-Model
$result=Invoke-LiveWithRecovery {
    $script:attempts++
    $script:state.scanComplete=$attempts-ge 2
}
Assert ($result-eq 0-and$attempts-eq 2-and$virtualMs-eq 5000) 'An incomplete inventory is checked again'

Reset-Model
$cancelAfterMs=1000
$result=Invoke-LiveWithRecovery {$script:attempts++;throw 'Simulated OCR error'}
Assert ($result-eq 0-and$state.state-eq'stopped'-and$attempts-eq 1) 'Manual stop interrupts the recovery delay without another pass'

Reset-Model
$result=Invoke-LiveWithRecovery {$script:attempts++;$script:state.requiresBagRead=$true;throw 'Wrong account'}
Assert ($result-eq 1-and$attempts-eq 1-and$virtualMs-eq 0) 'Wrong account exits without another pass'

Reset-Model
$result=Invoke-LiveWithRecovery {
    $script:attempts++
    [IO.File]::WriteAllText((Join-Path $JobDirectory 'pause'),'desktop closed')
    throw 'Paused'
}
Assert ($result-eq 1-and$attempts-eq 1-and$virtualMs-eq 0) 'Desktop pause exits so the next service can reopen the same task'
Write-Output ('Loadout recovery passed: 24 hours of virtual time, '+$dayAttempts+' attempts, incomplete scan, stop, account mismatch and pause. Game input: 0.')

. (Join-Path $root 'live-core.ps1')
. (Join-Path $root 'live-server.ps1')
$old=@{_uid='old';rarity=5;level=15;set_id='319';slot='Link Rope';mainstat='ATK';location='1501';lock=$true;discard=$false;
    substats=@(@{key='CRIT Rate_';value=5.184},@{key='CRIT DMG_';value=11.664},@{key='SPD';value=2.3},@{key='DEF_';value=5.3})}
$new=@{rarity=5;level=15;set_id='319';slot='LinkRope';mainstat='ATK%';location='';lock=$false;discard=$false;
    substats=@(@{key='CRIT Rate';value=11.6},@{key='CRIT DMG';value=17.4},@{key='SPD';value=4},@{key='DEF%';value=5.3})}
$off=$old.Clone();$off.location=''
$on=$new.Clone();$on.location='1501';$on.lock=$true
$on.substats=@(@{key='DEF_';value=5.31},@{key='SPD';value=4.6},@{key='CRIT DMG_';value=17.496},@{key='CRIT Rate_';value=11.664})
$run=@{reportCompletedAt='2026-12-05T00:00:00.0000000Z';baseline=@{characters=@(@{id='1501b1'});relics=@($old)};
    verifiedStages=@(@{from=12;to=15;observation=$new});confirmed=@()}
$profile=@{accountUid='900000001'}
$body=@{pairs=@(@{oldId='old';newIndex=0;oldScore=79.5;newScore=88.5})}
function Set-Bag($Relics){$saved.raw=ConvertTo-Json @{relics=@($Relics)} -Depth 15 -Compress}
$saved=@{uid=$profile.accountUid;capturedAt='2026-12-05T01:00:00.0000000Z'}
Set-Bag @($on,$off)
$actual=@(Resolve-LoadoutReplacements $run $profile $saved $body)
Assert ($actual.Count-eq 1-and$actual[0].oldId-ceq'old'-and$actual[0].expectedLock) 'A fresh archive proves the intended swap, including Aliased stats and hidden decimals'
Set-Bag @($off,$off,$on)
Assert (@(Resolve-LoadoutReplacements $run $profile $saved $body).Count-eq 0) 'Duplicate old piece cannot be located safely'
Set-Bag @($off,$on,$on)
Assert (@(Resolve-LoadoutReplacements $run $profile $saved $body).Count-eq 0) 'Duplicate new piece cannot prove the upgrade'
Set-Bag @($old,$on)
Assert (@(Resolve-LoadoutReplacements $run $profile $saved $body).Count-eq 0) 'The old piece is still equipped'
$differentOwner=$on.Clone();$differentOwner.location='2001'
Set-Bag @($off,$differentOwner)
Assert (@(Resolve-LoadoutReplacements $run $profile $saved $body).Count-eq 0) 'The replacement is on the wrong character'
Set-Bag @($off,$on)
$run.verifiedStages[0].from=$null
Assert (@(Resolve-LoadoutReplacements $run $profile $saved $body).Count-eq 0) 'A report without the verified final step cannot authorize discard'
$run.verifiedStages[0].from=12
$body.pairs[0].newScore=79.8
Assert (@(Resolve-LoadoutReplacements $run $profile $saved $body).Count-eq 0) 'A below-80 replacement cannot authorize discard'
$body.pairs[0].newScore=88.5;$body.pairs[0].oldScore=88.5
Assert (@(Resolve-LoadoutReplacements $run $profile $saved $body).Count-eq 0) 'A score tie cannot authorize discard'
$body.pairs[0].oldScore=79.5;$run.confirmed=@(@{oldId='old'})
Assert (@(Resolve-LoadoutReplacements $run $profile $saved $body).Count-eq 0) 'An already logged old piece is never submitted again'
$saved.capturedAt=$run.reportCompletedAt;$rejected=$false
try{Resolve-LoadoutReplacements $run $profile $saved $body}catch{$rejected=$true}
Assert $rejected 'An export taken before the report cannot prove the replacement'
$saved.capturedAt='2026-12-05T01:00:00.0000000Z';$saved.uid='900000002';$rejected=$false
try{Resolve-LoadoutReplacements $run $profile $saved $body}catch{$rejected=$true}
Assert $rejected 'Another account cannot authorize changes'
Write-Output 'Replacement approval passed: fresh account export, exact visible identity, wearer, first-time confirmation and improved score. Game input: 0.'
