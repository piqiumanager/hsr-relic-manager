# Pure roster parsing and validation. No window or native input access.
function Normalize-RosterText([string]$Text){return ($Text.Normalize([Text.NormalizationForm]::FormKC)-replace '[\s·•・‧∙.．?？☆★*:：]','').Trim().ToUpperInvariant()}
function Get-RosterMenuEntries($Lines){
    $result=@();foreach($line in $Lines){
        if(-not$line.words){$result+=,$line;continue}
        $group=$null;foreach($word in @($line.words|Sort-Object @{Expression={[double]$_.x}})){
            if(-not$group-or$word.x-($group.x+$group.width)-gt 36){if($group){$result+=,$group};$group=@{text=[string]$word.text;x=$word.x;y=$word.y;width=$word.width;height=$word.height}}
            else{$right=[Math]::Max($group.x+$group.width,$word.x+$word.width);$group.text+=[string]$word.text;$group.width=$right-$group.x;$group.height=[Math]::Max($group.height,$word.height)}
        };if($group){$result+=,$group}
    };return ,$result
}
function Get-RosterAccountUid($Lines,[switch]$Footer){
    $text=($Lines|ForEach-Object{([string]$_.text)-replace '\s',''})-join "`n"
    $label=if($Footer){'(?:U[1IL丨]D|U旧|U《D|出D)'}else{'U[1I]D'}
    $separator=if($Footer){'[:：二=]?'}else{'[:：]?'}
    $labelPattern='(?i)(?='+$label+$separator+'[0-9])';$labelCount=[regex]::Matches($text,$labelPattern).Count
    $text=[regex]::Replace($text,$labelPattern,"`n")
    $uidMatches=[regex]::Matches($text,('(?i)'+$label+$separator+'([0-9]{9,10})(?![0-9A-Za-z])'))
    $found=@($uidMatches|ForEach-Object{$_.Groups[1].Value}|Select-Object -Unique)
    if($found.Count-ne 1-or$uidMatches.Count-ne$labelCount){throw '未能唯一识别游戏左下角 UID，账号名单尚未应用。'};return $found[0]
}
function Get-RosterMenuState($Lines){
    $entries=@(Get-RosterMenuEntries $Lines|ForEach-Object{$_}|Where-Object{$_.x-ge 1230-and$_.x-lt 1885-and$_.y-ge 280-and$_.y-lt 1040})
    $anchors=@('商店','好友','委托','合成','成就','短信','无名勋礼','跃迁','指南','联机玩法','导航','教学目录','编队','背包','任务','游戏工具','旅情事记')
    $labels=@($entries|ForEach-Object{Normalize-RosterText $_.text});$seen=@($labels|Where-Object{$_-in$anchors}|Select-Object -Unique)
    $roles=@($entries|Where-Object{(Normalize-RosterText $_.text)-ceq'角色'})
    if($seen.Count-lt 2-and$labels-contains'登出'-and$labels-contains'退出'){return @{kind='login';anchorCount=$seen.Count;roleCount=$roles.Count}}
    $kind=if($seen.Count-ge 2-or$roles.Count-ge 1){'menu'}else{'unknown'}
    $point=if($seen.Count-ge 2-and$roles.Count-eq 1){@([int]($roles[0].x+$roles[0].width/2),[int]($roles[0].y+$roles[0].height/2))}else{$null}
    return @{kind=$kind;anchorCount=$seen.Count;roleCount=$roles.Count;rolePoint=$point}
}
function ConvertFrom-RosterScaledOcr($Lines,$Rect,[double]$Scale,[double]$Padding){
    $mapped=@();foreach($line in $Lines){
        $words=@($line.words|Where-Object{$null-ne$_}|ForEach-Object{@{text=$_.text;x=$Rect.x+($_.x-$Padding)/$Scale;y=$Rect.y+($_.y-$Padding)/$Scale;width=$_.width/$Scale;height=$_.height/$Scale}})
        $mapped+=,@{text=$line.text;x=$Rect.x+($line.x-$Padding)/$Scale;y=$Rect.y+($line.y-$Padding)/$Scale;width=$line.width/$Scale;height=$line.height/$Scale;words=$words}
    };return ,$mapped
}
function Get-RosterDetailState($Lines){
    $expected=@{ '详情'=155; '光锥'=250; '行迹'=345; '遗器'=440; '星魂'=535 };$found=@{};$detailPoint=$null
    foreach($line in $Lines){
        $valid=$true;foreach($key in @('x','y','width','height')){try{if($null-eq$line.$key-or[double]::IsNaN([double]$line.$key)-or[double]::IsInfinity([double]$line.$key)){$valid=$false}}catch{$valid=$false}}
        if(-not$valid-or$line.x-lt 195-or$line.x-gt 345-or$line.width-lt 8-or$line.width-gt 150-or$line.height-lt 7-or$line.height-gt 55){continue}
        $text=Normalize-RosterText $line.text;$cy=$line.y+$line.height/2
        foreach($label in $expected.Keys){if($text.Contains($label)-and[Math]::Abs($cy-$expected[$label])-le 34){
            $found[$label]=$true;if($label-ceq'详情'){$detailPoint=@([int]($line.x+$line.width/2),[int]$cy)}
        }}
    }
    return @{valid=($found.Count-ge 3-and$found.ContainsKey('详情'));anchors=@($found.Keys|Sort-Object);anchorCount=$found.Count;detailPoint=$detailPoint}
}
function Get-RosterPath($Lines){
    $paths=@('毁灭','巡猎','智识','同谐','虚无','存护','丰饶','记忆','欢愉')
    $text=Normalize-RosterText (($Lines|ForEach-Object{$_.text})-join'');$found=@($paths|Where-Object{$text-match$_})
    if($found.Count-ne 1){throw '角色命途未能唯一识别。'};return $found[0]
}
function Get-RosterFooterUidValue($Lines){
    $values=@();foreach($line in $Lines){
        # Only mapped text from the fixed in-game footer is eligible; never parse arbitrary screen numbers.
        $validPosition=$true;foreach($key in @('x','y','width','height')){try{if($null-eq$line.$key-or[double]::IsNaN([double]$line.$key)-or[double]::IsInfinity([double]$line.$key)){$validPosition=$false}}catch{$validPosition=$false}};if(-not$validPosition){continue}
        if($null-eq$line.x-or$null-eq$line.y-or$null-eq$line.width-or$null-eq$line.height-or$line.x-lt 20-or$line.x-gt 300-or$line.y-lt 1028-or$line.y-gt 1071-or$line.width-lt 55-or$line.width-gt 365-or$line.height-lt 7-or$line.height-gt 40){continue}
        $text=([string]$line.text).Normalize([Text.NormalizationForm]::FormKC)-replace'\s','';$numeric=[regex]::Matches($text,'(?<![0-9])([0-9]{9,10})[^\p{L}\p{N}]*$')
        foreach($match in $numeric){$values+=,$match.Groups[1].Value}
    }
    $unique=@($values|Select-Object -Unique);if($unique.Count-ne 1){throw '左下角 UID 数字未完整识别，账号名单尚未应用。'};return $unique[0]
}
function Get-RosterLevel($Lines){
    $values=@()
    foreach($line in (Get-RosterMenuEntries $Lines)){
        $text=Normalize-RosterText $line.text
        # The bright current level is sufficient. The dim cap and slash can be unreadable; never repair digits.
        if($text-notmatch'^等级([0-9]{1,2})(?![0-9A-Za-z])'){continue}
        $level=[int]$Matches[1];$tail=$text.Substring($Matches[0].Length)
        if($level-lt 1-or$level-gt 80){throw '角色等级不合法。'}
        if($tail-match'^[/／]([0-9]+)(?![0-9A-Za-z])'){$cap=[int]$Matches[1];if($cap-lt$level-or$cap-gt 80){throw '角色等级不合法。'}}
        $values+=,$level
    }
    $unique=@($values|Select-Object -Unique)
    if($unique.Count-ne 1){throw '角色当前等级未能完整识别，读取未完成。'}
    return [int]$unique[0]
}
function Get-RosterSummaryIdentity($Lines){
    $entries=Get-RosterMenuEntries $Lines
    $nameLines=@($entries|Where-Object{$_.y-lt 55-and($null-eq$_.x-or$_.x-lt 340)});$name=Normalize-RosterText (($nameLines|ForEach-Object{$_.text})-join'')
    $path=Get-RosterPath @($entries|Where-Object{$_.y-ge 55-and$_.y-lt 105})
    if(-not$name){throw '角色名称未识别，读取未完成。'}
    return @{name=$name;path=$path}
}
function Get-RosterSummaryObservation($Lines){
    $identity=Get-RosterSummaryIdentity $Lines;$level=Get-RosterLevel @($Lines|Where-Object{$_.y-ge 105-and$_.y-lt 180})
    return @{name=$identity.name;path=$identity.path;level=$level}
}
function Get-RosterGridIdentity($Lines){
    $entries=Get-RosterMenuEntries $Lines
    $name=Normalize-RosterText (($entries|Where-Object{$_.y-lt 55-and$_.x-lt 340}|ForEach-Object{$_.text})-join'')
    if(-not$name){throw '五星角色名称未识别。'}
    $path=$null
    try{$path=Get-RosterPath @($entries|Where-Object{$_.y-ge 55-and$_.y-lt 105})}catch{}
    return @{name=$name;path=$path}
}
function Resolve-RosterGridIdentity($Identity,$Data,[switch]$Trailblazer){
    $paths=@{Destruction='毁灭';Hunt='巡猎';Erudition='智识';Harmony='同谐';Nihility='虚无';Preservation='存护';Abundance='丰饶';Remembrance='记忆';Elation='欢愉'}
    if($Trailblazer-and-not$Identity.path){return $null}
    $observedName=(Normalize-RosterText $Identity.name)-replace'[,，]',''
    # Saved client frames showed the first glyph lost or read as 艮. Keep the full distinctive LV999 suffix.
    if($observedName-match'^[银艮]?狼LV999$'){$observedName='银狼LV999'}
    $matches=@(foreach($entry in $Data.charNames.PSObject.Properties){
        if($entry.Name-notmatch '^[0-9]+$'-or$entry.Value.rarity-ne 5){continue}
        $label=[string]$entry.Value.name
        $labelName=$label -replace '\s*[(（][^()（）]+[)）]$',''
        if($Trailblazer){if($entry.Name-notmatch '^80[0-9]{2}$'){continue}}
        elseif((Normalize-RosterText $labelName)-cne$observedName){continue}
        $profile=$Data.profiles.PSObject.Properties[$entry.Name]
        $path=if($profile){$paths[[string]$profile.Value.path]}
        if($Identity.path-and$path-and$Identity.path-cne$path){continue}
        @{id=$entry.Name;name=$label;rarity=5;path=$path}
    })
    if($Trailblazer){$matches=@($matches|Where-Object{$_.path-ceq$Identity.path}|Sort-Object {[int]$_.id}|Select-Object -First 1)}
    if($matches.Count-ne 1){return $null}
    if($Trailblazer){$matches[0].name='开拓者 · '+$Identity.path}
    return $matches[0]
}
function ConvertFrom-RosterSummary($Lines,$Data,[bool]$TrailblazerConfirmed=$false){
    $observed=Get-RosterSummaryObservation $Lines;$name=$observed.name;$path=$observed.path;$level=$observed.level
    $candidates=@();foreach($entry in $Data.charNames.PSObject.Properties){
        if($entry.Name-notmatch '^[0-9]+$'){continue};$label=[string]$entry.Value.name
        if($label-match '^(.+)\s*[(（]([^()（）]+)[)）]$'){$baseName=$Matches[1].Trim();$form=$Matches[2];if($form-ne$path){continue}}else{$baseName=$label}
        $rosterProfileEntry=$Data.profiles.PSObject.Properties[$entry.Name]
        if($rosterProfileEntry){$expectedPath=@{Destruction='毁灭';Hunt='巡猎';Erudition='智识';Harmony='同谐';Nihility='虚无';Preservation='存护';Abundance='丰饶';Remembrance='记忆';Elation='欢愉'}[[string]$rosterProfileEntry.Value.path];if($expectedPath-and$expectedPath-cne$path){continue}}
        if((Normalize-RosterText $baseName)-ceq$name){$candidates+=@{id=$entry.Name;name=$label;rarity=[int]$entry.Value.rarity}}
    }
    if($TrailblazerConfirmed){
        # Gender variants have identical scoring weights. Store one canonical ID for this observed path only.
        $candidates=@($Data.charNames.PSObject.Properties|Where-Object{$_.Name-match '^80[0-9]{2}$'-and$_.Value.name-match ('\('+[regex]::Escape($path)+'\)')}|Sort-Object Name|Select-Object -First 1|ForEach-Object{@{id=$_.Name;name=('开拓者 · '+$path);rarity=5}})
    }
    if($candidates.Count-ne 1){throw ('角色名未能唯一识别：'+$name+'，请重新读取。')}
    return @{id=$candidates[0].id;name=$candidates[0].name;rarity=$candidates[0].rarity;path=$path;level=$level}
}
function Test-RosterTrailblazerIntro($Lines,[string]$Path=''){
    $text=(Normalize-RosterText (($Lines|ForEach-Object{$_.text})-join''))-replace'[\p{P}\p{S}]',''
    if($text-notmatch'角色简介'){return $false}
    return ($text-match'登上星穹列车'-and$text-match'星核带来的危机')
}
function Get-RosterDigest([string]$Uid,$Characters){
    $ids=@($Characters|ForEach-Object{[string]$_.id}|Sort-Object -Unique);$bytes=[Text.Encoding]::UTF8.GetBytes($Uid+':'+($ids-join','));$sha=[Security.Cryptography.SHA256]::Create()
    try{return [BitConverter]::ToString($sha.ComputeHash($bytes)).Replace('-','').ToLowerInvariant()}finally{$sha.Dispose()}
}
function Assert-AccountRoster($Roster,$Data){
    $manual=$Roster.source-eq'manual'
    if($Roster.state-ne'complete'-or$Roster.complete-ne$true){throw '请先在“账号角色”勾选并保存至少一位五星角色。'}
    if(-not$manual-and($Roster.source-ne'game-character-ocr'-or[string]$Roster.accountUid-notmatch'^[0-9]{8,10}$')){throw '角色名单无效。'}
    $characters=@($Roster.characters)
    if($characters.Count-lt 1-or$characters.Count-gt 200-or(-not$manual-and$Roster.visitedCount-lt$characters.Count)){throw '账号五星名单为空或不完整。'}
    $seen=@{};foreach($c in $characters){$id=[string]$c.id;$meta=$Data.charNames.PSObject.Properties[$id];if(-not$meta-or$meta.Value.rarity-ne 5-or$seen.ContainsKey($id)){throw '账号名单存在未知角色、四星或重复角色。'};$seen[$id]=$true
      if(-not$Data.profiles.PSObject.Properties[$id]){throw ('已有五星缺少评分权重：'+$meta.Value.name+'。请更新数据后再筛选。')}
    }
    if($Roster.digest-cne(Get-RosterDigest $(if($manual){''}else{$Roster.accountUid}) $characters)){throw '账号名单校验不通过，请重新保存。'};return $true
}
