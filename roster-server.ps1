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
    $path=Join-Path $dataBase 'account-roster.json'
    [IO.File]::WriteAllText($path+'.tmp',(Json $saved),$utf8)
    Move-Item -LiteralPath ($path+'.tmp') -Destination $path -Force
    return $saved
}
