$ErrorActionPreference='Stop';$root=Split-Path $PSScriptRoot -Parent;$base=$root;$utf8=New-Object Text.UTF8Encoding($false);$checks=0;$starts=0
. (Join-Path $root 'roster-core.ps1');. (Join-Path $root 'roster-server.ps1');. (Join-Path $root 'live-core.ps1');. (Join-Path $root 'live-server.ps1')
$dataBase=Join-Path $root ('work/roster-bridge-'+[Guid]::NewGuid().ToString('N'));[IO.Directory]::CreateDirectory($dataBase)|Out-Null;$ValidationMarks=0
function Json($v){ConvertTo-Json $v -Depth 30 -Compress}
function Assert($v,$m){if(-not$v){throw $m};$script:checks++}
function Bad($fn,$m){$bad=$false;try{& $fn|Out-Null}catch{$bad=$true};Assert $bad $m}
function Assert-MarkerIdle {if($script:busy){throw 'Busy mock'}}
function Start-GameWorker($Arguments){$script:starts++;$script:workerArguments=$Arguments;return [pscustomobject]@{HasExited=$false}}
function Get-MarkerStatus {return $script:mockStatus}
function Get-OpenLiveGameSession {return $script:mockSession}
$script:mockSession='123:456:789'
$ast=[Management.Automation.Language.Parser]::ParseFile((Join-Path $root 'server.ps1'),[ref]$null,[ref]$null)
$fn=$ast.Find({param($node)$node-is[Management.Automation.Language.FunctionDefinitionAst]-and$node.Name-eq'Get-SavedCapture'},$false)
. ([scriptblock]::Create($fn.Extent.Text))
Assert ((Get-AccountRoster).state-eq'empty') 'Fresh install shows no selected characters'
$chars=@(@{id='1003';name='姬子';rarity=5})
$legacy=@{state='complete';complete=$true;source='game-character-ocr';accountUid='900000001';characters=$chars;visitedCount=1;digest=(Get-RosterDigest '900000001' $chars)}
$rosterFile=Join-Path $dataBase 'account-roster.json'
[IO.File]::WriteAllText($rosterFile,(Json $legacy),$utf8)
Assert ((Get-AccountRoster).state-eq'draft') 'A previous game roster is shown only as a draft'
$record=Save-ManualRoster @{ids=@('1003','1303')}
$read=Get-AccountRoster
Assert ($record.source-eq'manual'-and$read.complete-and$read.characters.Count-eq 2-and$read.characters[0].name-eq'姬子') 'Save and reload canonical five-star choices'
Assert ($starts-eq 0) 'Selecting and saving characters never starts a game worker'
Bad {Save-ManualRoster @{ids=@('1001')}} 'Four-star entries are rejected'
Bad {Save-ManualRoster @{ids=@('1003','1003')}} 'Duplicate entries are rejected'
Bad {Save-ManualRoster @{ids=@('9999')}} 'Unknown entries are rejected'
Bad {Save-ManualRoster @{ids=@('1514')}} 'An entry without scoring weights cannot be used for cleanup'
$script:busy=$true;Bad {Save-ManualRoster @{ids=@('1003')}} 'Selection stays fixed while a game task is active';$script:busy=$false
Assert ((Get-AccountRoster).digest-ceq$record.digest) 'A rejected change leaves the saved selection usable'
$start=@{settings=@{current=80;average=80;best=0;scope='all'};upgrade=$true;previewOnly=$false}
Bad {Start-LiveWorker $start} 'Manual selection alone cannot begin before the inventory read'
$preview=@{settings=@{current=80;average=80;best=0;scope='all'};previewOnly=$true}
Start-LiveWorker $preview|Out-Null
$snapshot=@{relics=@(@{rarity=5});metadata=@{uid='900000001';partial=$true;unrecognized=1}}
[IO.File]::WriteAllText((Join-Path $markerJob.directory 'snapshot.json'),(Json $snapshot),$utf8)
$script:mockStatus=@{state='stopped';inventoryCount=2;scanned=1;gameSession='123:456:789'}
Assert (-not(ConvertFrom-Json (Get-LiveSnapshot)).ready) 'Stopping a read does not authorize cleanup'
$script:mockStatus=@{state='partial';inventoryCount=2;scanned=2;gameSession='123:456:789'}
Assert ((ConvertFrom-Json (Get-LiveSnapshot)).ready) 'A completed traversal with individual missed items does not block scanning the bag again'
$job=Start-LiveWorker $start
$plan=ConvertFrom-Json ([IO.File]::ReadAllText((Join-Path $markerJob.directory 'plan.json'),$utf8))
Assert ($plan.rosterDigest-ceq$record.digest-and$plan.settings.scope-eq'owned'-and$plan.characters.Count-eq 2-and$plan.upgrade) 'Scoring and enhancement use the saved choices'
Assert ($plan.gameSession-ceq'123:456:789'-and$plan.accountUid-ceq'900000001') 'Execution stays bound to the game window and optional UID read from the bag'
$focused=Save-DiscardRoster @{ids=@('1003')}
Assert ($focused.characters.Count-eq 2-and(Get-AccountRoster).discardIds[0]-ceq'1003') 'Discard selection persists separately from the account'
Bad {Save-DiscardRoster @{ids=@('1506')}} 'A character outside the account cannot be selected for discard'
Bad {Save-DiscardRoster @{ids=@()}} 'An empty explicit selection cannot broaden cleanup'
Bad {Save-DiscardRoster @{ids=@('1003','1003')}} 'The discard selection rejects duplicates'
$start.upgrade=$false
Start-LiveWorker $start | Out-Null
$plan=ConvertFrom-Json (Read-LiveFile (Join-Path $markerJob.directory 'plan.json'))
Assert ($plan.characters.Count-eq 1-and$plan.characters[0].id-ceq'1003'-and$plan.rosterDigest-ceq(Get-RosterDigest '' $plan.characters)) 'The worker is bound to the selected discard characters'
Assert ($plan.allowEquippedDiscard-eq$false-and$markerJob.allowEquippedDiscard-eq$false) 'Scoped discard protects all equipped relics in the worker and decision API'
$start.upgrade=$true
Start-LiveWorker $start | Out-Null
$plan=ConvertFrom-Json (Read-LiveFile (Join-Path $markerJob.directory 'plan.json'))
Assert ($plan.characters.Count-eq 2-and$plan.rosterDigest-ceq$record.digest) 'Enhancement uses the account roster independently'
Save-ManualRoster @{ids=@('1303')} | Out-Null
$start.upgrade=$false
Bad {Start-LiveWorker $start} 'Removing all chosen discard roles blocks the next discard run'
Save-ManualRoster @{ids=@('1003','1303')} | Out-Null
Save-DiscardRoster @{ids=@('1003')} | Out-Null
$script:mockStatus=@{state='failed';requiresBagRead=$true}
Assert (-not(ConvertFrom-Json (Get-LiveSnapshot)).ready) 'Different game sessions invalidate the preview'
$dir=Join-Path $dataBase 'captures'
[IO.Directory]::CreateDirectory($dir)|Out-Null
$archive=Join-Path $dir 'saved.json'
Write-LiveFile $archive '{"source":"reliquary_archiver","metadata":{"uid":"900000001","partial":true},"relics":[{"rarity":5}]}'
Bad {Start-LiveWorker $start} 'A partial saved export cannot authorize a restart'
Write-LiveFile $archive '{"source":"reliquary_archiver","metadata":{"uid":"900000001"},"relics":[{"rarity":5}]}'
$script:mockSession=$null
Bad {Start-LiveWorker $start} 'A valid saved export still requires a current window'
$script:mockSession='123:457:790'
foreach($upgrade in @($false,$true)){
    $script:liveBag=$null
    $start.upgrade=$upgrade
    Start-LiveWorker $start | Out-Null
    $plan=ConvertFrom-Json (Read-LiveFile (Join-Path $markerJob.directory 'plan.json'))
    Assert ($plan.gameSession-ceq$mockSession-and$plan.accountUid-ceq'900000001'-and$plan.upgrade-eq$upgrade) 'A saved export supplies the UID and binds to the new current window after restart'
}
$result=Save-ManualRoster @{ids=@()}
Assert ($result.state-eq'empty'-and(Get-AccountRoster).characters.Count-eq 0) 'Clearing checkboxes removes saved characters'
$start.optimize=$true;$start.upgrade=$false
Bad {Start-LiveWorker $start} 'An empty optimization selection cannot launch a worker'
Bad {Save-OptimizationRoster @{ids=@('1514')}} 'A profile without supported weights is rejected'
Bad {Save-OptimizationRoster @{ids=@('1511','1511')}} 'Duplicate optimization choices are rejected'
Save-OptimizationRoster @{ids=@('1511','1217b1','1301')} | Out-Null
Assert (((Get-OptimizationRoster).ids-join',')-ceq'1511,1217b1,1301'-and(Get-AccountRoster).characters.Count-eq 0) 'Saved choices include exact profiles and do not require account roster membership'
Start-LiveWorker $start | Out-Null
$plan=ConvertFrom-Json (Read-LiveFile (Join-Path $markerJob.directory 'plan.json'))
Assert ($plan.optimize-and$plan.upgrade-and-not$plan.allowEquippedDiscard-and($plan.characters.id-join',')-ceq'1511,1217b1,1301') 'The actual worker uses only saved profiles and applies equipped protection'
$start.loadout=$true
Bad {Start-LiveWorker $start} 'A missing loadout roster cannot start a worker'
Bad {Save-LoadoutRoster @{ids=@('1217','1217b1')}} 'The same wearer cannot be listed twice'
Save-LoadoutRoster @{ids=@('1511','1217')} | Out-Null
$bag=@{source='reliquary_archiver';metadata=@{uid='900000001'};characters=@(@{id='1511';ability_version=0},@{id='1217';ability_version=1});relics=@(@{rarity=5;location='1511'},@{rarity=5;location='1217'},@{rarity=5;location='1301'})}
Write-LiveFile $archive (Json $bag)
$reference=Get-LoadoutBaseline
Assert ($reference.baseline.relics.Count-eq 2-and($reference.baseline.characters.id-join',')-eq'1511,1217b1') 'Reliable owned items and actual character forms are recorded'
Start-LiveWorker $start | Out-Null
$plan=ConvertFrom-Json (Read-LiveFile (Join-Path $markerJob.directory 'plan.json'))
Assert ($plan.loadout-and$plan.upgrade-and$plan.optimize-and-not$plan.allowEquippedDiscard) 'Loadout jobs freeze the baseline and protect equipped gear'
$log=Join-Path $markerJob.directory 'enhancements.jsonl'
$lines=@((Json @{to=12;action='enhance';observation=@{level=12}}),(Json @{to=15;action='markDiscard';observation=@{level=15}}),(Json @{to=15;action='keep';observation=@{level=15;test='new'}}))
Write-LiveFile $log ($lines-join"`n")
$report=Get-LoadoutRun
Assert ($report.baseline.relics.Count-eq 2-and$report.enhanced.Count-eq 1-and$report.enhanced[0].test-eq'new') 'Only a confirmed keep after a new +15 appears in the report'
$jobId=$markerJob.id;$jobDir=$markerJob.directory;$priorStarts=$starts
$failed=@{state='failed';marked=8;confirmedSteps=4}
$markerJob.process=[pscustomobject]@{HasExited=$true}
$script:mockSession=$null
$recovering=Repair-LoadoutJob $failed $true (Get-Date)
Assert ($recovering.state-eq'recovering'-and$recovering.confirmedSteps-eq 4-and$starts-eq$priorStarts) 'An unavailable game keeps the original job without launching input'
$script:mockSession='200:201:202'
$markerJob.recoveryDue=(Get-Date).AddSeconds(-1)
$recovering=Repair-LoadoutJob $failed $true (Get-Date)
$resumedPlan=ConvertFrom-Json (Read-LiveFile (Join-Path $jobDir 'plan.json'))
Assert ($starts-eq$priorStarts+1-and$workerArguments.EndsWith('-RecoveryAttempt 1')-and$markerJob.id-eq$jobId) 'A crashed worker restarts once in the same job directory'
Assert ($resumedPlan.gameSession-eq$mockSession-and$resumedPlan.accountUid-eq'900000001'-and$resumedPlan.expectedFive-eq 3) 'Recovery rebinds the window while keeping the original account and expected five-star count'
Assert ((Get-LoadoutRun).enhanced[0].test-eq'new') 'Confirmed replacement candidates survive worker restart'
Assert ($null-eq(Repair-LoadoutJob @{state='partial';scanComplete=$true} $true (Get-Date))-and$starts-eq$priorStarts+1) 'A finished full scan with review items is not restarted'
$active=Join-Path $dataBase 'active-loadout.json'
Write-LiveFile $active (Json @{id=$jobId;pid=-1;startTicks='';recoveryAttempt=1})
$script:markerJob=$null
Restore-ActiveLoadoutJob
Assert ($markerJob.id-eq$jobId-and$markerJob.process.HasExited-and$markerJob.recoveryAttempt-eq 1) 'A new service reattaches to a failed worker by its persisted job record'
Write-LiveFile (Join-Path $jobDir 'stop') 'stop'
Assert ((Repair-LoadoutJob $failed $true (Get-Date)).state-eq'stopped'-and$starts-eq$priorStarts+1) 'An explicit stop cancels automatic recovery'
$script:markerJob=$null
Restore-ActiveLoadoutJob
Assert ($null-eq$markerJob) 'A service restart respects a persisted stop'
$wearing=Save-March7Wearing (ConvertFrom-Json '{"schema_version":1,"exported_at":"2026-12-04T23:57:37+08:00","characters":[{"name":"测试昵称","is_trailblazer":true,"path":"欢愉","light_cone":{"id":"discard-and-do-not-save"},"relics":{"pieces":[]}}]}')
Assert ($wearing.schema_version-eq 1-and(Get-March7Wearing).characters[0].is_trailblazer-and-not(Get-March7Wearing).characters[0].light_cone) 'March 7 wearing persistence retains ownership labels and excludes unrelated character details'
Bad {Save-March7Wearing @{schema_version=1;characters=@()}} 'An empty March 7 export cannot replace stored gear'
Write-Output ('Manual roster persistence and game preview gate passed: '+$checks+' checks; no native game input.')
