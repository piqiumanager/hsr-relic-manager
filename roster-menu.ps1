# Local image OCR only. These helpers never capture a desktop or send input.
function Read-RosterMappedRegion($Bitmap,$Rect,[string]$Name,[int]$Mode=0,$Engine=$null){
    $crop=[RelicNative]::Crop($Bitmap,$Rect.x,$Rect.y,$Rect.width,$Rect.height);$prepared=$null
    try{
        if($Mode-eq 0){$scale=2;$padding=0;$prepared=New-Object Drawing.Bitmap(($crop.Width*2),($crop.Height*2));$g=[Drawing.Graphics]::FromImage($prepared);try{$g.InterpolationMode=[Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic;$g.DrawImage($crop,0,0,$prepared.Width,$prepared.Height)}finally{$g.Dispose()}}
        else{$scale=3;$padding=30;$prepared=[RelicNative]::NumericOcrImage($crop,$(if($Mode-eq 1){-1}else{110}))}
        $file=Join-Path $JobDirectory ('roster-'+$Name+'.png');$prepared.Save($file,[Drawing.Imaging.ImageFormat]::Png)
        $lines=Read-MarkerOcr $file $Engine
        return ,(ConvertFrom-RosterScaledOcr $lines $Rect $scale $padding)
    }finally{if($prepared){$prepared.Dispose()};$crop.Dispose()}
}
function Read-RosterMenuFrame($Frame){
    $rect=@{x=1260;y=280;width=615;height=740};$best=@{kind='unknown';anchorCount=0;roleCount=0;rolePoint=$null};$diagnostics=@()
    foreach($mode in @(0,1,2)){
        $lines=Read-RosterMappedRegion $Frame $rect ('menu-'+$mode) $mode;$current=Get-RosterMenuState $lines
        $diagnostics+=,@{mode=$mode;kind=$current.kind;anchors=$current.anchorCount;roles=$current.roleCount}
        if($current.kind-eq'login'-or$current.rolePoint){$best=$current;break}
        if($current.kind-eq'menu'-or$current.anchorCount-gt$best.anchorCount){$best=$current}
    }
    $best.diagnostics=$diagnostics;return $best
}
function Read-RosterFooterUid($Frame){
    $rect=@{x=20;y=1028;width=365;height=48}
    $votes=@{};$engines=@($script:MarkerOcr);if($script:MarkerEnglishOcr){$engines=@($script:MarkerEnglishOcr,$script:MarkerOcr)}
    for($e=0;$e-lt$engines.Count;$e++){foreach($mode in @(0,1,2)){
        $lines=Read-RosterMappedRegion $Frame $rect ('uid-'+$e+'-'+$mode) $mode $engines[$e]
        try{$uid=Get-RosterAccountUid $lines -Footer;if(-not$votes.ContainsKey($uid)){$votes[$uid]=0};$votes[$uid]++}catch{}
    }}
    $ranked=@($votes.Keys|Sort-Object @{Expression={$votes[$_]};Descending=$true})
    if($ranked.Count-gt 0-and$votes[$ranked[0]]-ge 2-and($ranked.Count-eq 1-or$votes[$ranked[0]]-gt$votes[$ranked[1]])){return $ranked[0]}
    throw '手机菜单已识别，但左下角 UID 未能读清；账号名单尚未应用。'
}
