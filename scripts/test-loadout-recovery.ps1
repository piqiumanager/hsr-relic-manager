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
