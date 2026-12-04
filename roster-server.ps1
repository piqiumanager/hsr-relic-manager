function Get-AccountRoster {
    $file=Join-Path $dataBase 'account-roster.json'
    if(-not(Test-Path -LiteralPath $file)){return @{state='empty';complete=$false;characters=@()}}
    try{
        $value=ConvertFrom-Json ([IO.File]::ReadAllText($file,$utf8))
        if($value.state-eq'complete'){
            $data=ConvertFrom-Json ([IO.File]::ReadAllText((Join-Path $base 'source/data.json'),$utf8))
            Assert-AccountRoster $value $data|Out-Null
            if($value.source-ne'manual'){return @{state='draft';complete=$false;characters=@($value.characters)}}
        }
        return $value
    }
    catch{return @{state='invalid';complete=$false;characters=@();message=$_.Exception.Message}}
}
function Get-SavedRoleIds([string]$Name) {
    $file=Join-Path $dataBase $Name
    if(Test-Path -LiteralPath $file){
        try{
            $saved=ConvertFrom-Json ([IO.File]::ReadAllText($file,$utf8))
            if($saved.ids-is[Array]){return @{ids=@($saved.ids)}}
        }catch{}
    }
    return @{ids=@()}
}
function Get-OptimizationRoster {Get-SavedRoleIds 'optimization-roster.json'}
function Get-LoadoutRoster {Get-SavedRoleIds 'loadout-roster.json'}
function Get-OptimizationCharacters($Ids,$Data){
    if($Ids-isnot[Array]-or$Ids.Count-lt 1-or$Ids.Count-gt 200){throw '请先勾选并保存至少一位评分角色。'}
    $seen=[System.Collections.Generic.HashSet[string]]::new()
    foreach($id in $Ids){
        if($id-isnot[string]-or$id-notmatch'^\d+(?:b1)?$'-or-not$seen.Add($id)){throw '评分角色名单无效。'}
        $profile=$Data.profiles.PSObject.Properties[$id]
        if(-not$profile-and$Data.optimizationProfiles){$profile=$Data.optimizationProfiles.PSObject.Properties[$id]}
        if(-not$profile){throw '所选角色缺少评分资料。请重新勾选。'}
        @{id=$id;name=$profile.Value.name}
    }
}
function Save-ScoringRoster($Ids,[string]$Name){
    Assert-MarkerIdle
    $data=ConvertFrom-Json ([IO.File]::ReadAllText((Join-Path $base 'source/data.json'),$utf8))
    $characters=@(Get-OptimizationCharacters $Ids $data)
    $selected=@{ids=@($characters | ForEach-Object {$_.id})}
    $path=Join-Path $dataBase $Name
    [IO.File]::WriteAllText($path+'.tmp',(Json $selected),$utf8)
    Move-Item -LiteralPath ($path+'.tmp') -Destination $path -Force
    return $selected
}
function Save-OptimizationRoster($Body){Save-ScoringRoster $Body.ids 'optimization-roster.json'}
function Save-LoadoutRoster($Body){
    $seen=[System.Collections.Generic.HashSet[string]]::new()
    if($Body.ids-isnot[Array]-or$Body.ids.Count-lt 1-or$Body.ids.Count-gt 12){throw '请选择 1 至 12 位配队角色。'}
    foreach($id in $Body.ids){
        if($id-isnot[string]-or-not$seen.Add(($id-replace 'b1$',''))){throw '同一角色只能选择一个形态。'}
    }
    Save-ScoringRoster $Body.ids 'loadout-roster.json'
}
function Write-AccountRoster($Record){
    $path=Join-Path $dataBase 'account-roster.json'
    [IO.File]::WriteAllText($path+'.tmp',(Json $Record),$utf8)
    Move-Item -LiteralPath ($path+'.tmp') -Destination $path -Force
    return $Record
}
function Get-DiscardCharacters($Ids,$Roster){
    if($Ids-isnot[Array]-or$Ids.Count-lt 1-or$Ids.Count-gt @($Roster.characters).Count){throw '请至少勾选一位弃置角色。'}
    $seen=[System.Collections.Generic.HashSet[string]]::new()
    foreach($id in $Ids){
        if($id-isnot[string]-or$id-notmatch'^\d+$'-or-not$seen.Add($id)){throw '弃置角色名单无效。'}
        $character=$Roster.characters | Where-Object {$_.id-ceq$id}
        if(-not$character){throw '只能从账号已勾选的五星角色中选择弃置角色。'}
        $character
    }
}
function Save-DiscardRoster($Body){
    Assert-MarkerIdle
    $record=Get-AccountRoster
    if($record.state-ne'complete'){throw '请先保存账号角色。'}
    $characters=@(Get-DiscardCharacters $Body.ids $record)
    $record | Add-Member -NotePropertyName discardIds -NotePropertyValue @($characters | ForEach-Object {[string]$_.id}) -Force
    return Write-AccountRoster $record
}
function Save-ManualRoster($Body){
    Assert-MarkerIdle
    if($Body.ids-isnot[Array]-or$Body.ids.Count-gt 200){throw '角色勾选数据无效。'}
    $data=ConvertFrom-Json ([IO.File]::ReadAllText((Join-Path $base 'source/data.json'),$utf8))
    $characters=@(foreach($id in $Body.ids){
        if($id-isnot[string]-or$id-notmatch'^[0-9]+$'){throw '角色编号无效。'}
        $meta=$data.charNames.PSObject.Properties[$id]
        if(-not$meta-or$meta.Value.rarity-ne 5){throw '只能勾选五星角色。'}
        @{id=$id;name=$meta.Value.name;rarity=5}
    })
    $saved=@{source='manual';state='empty';complete=$false;characters=$characters}
    if($characters.Count){
        $saved.state='complete'
        $saved.complete=$true
        $saved.digest=Get-RosterDigest '' $characters
        Assert-AccountRoster $saved $data|Out-Null
    }
    $old=Get-AccountRoster
    if($old.PSObject.Properties['discardIds']){
        $available=@($characters | ForEach-Object {[string]$_.id})
        $saved.discardIds=@($old.discardIds | Where-Object {$_ -cin $available})
    }
    return Write-AccountRoster $saved
}
