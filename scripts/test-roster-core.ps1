$ErrorActionPreference='Stop';$root=Split-Path $PSScriptRoot -Parent;$utf8=New-Object Text.UTF8Encoding($false)
. (Join-Path $root 'roster-core.ps1')
$data=ConvertFrom-Json ([IO.File]::ReadAllText((Join-Path $root 'source/data.json'),$utf8));$checks=0
function Assert($v,$name){if(-not$v){throw $name};$script:checks++}
function Bad($fn,$name){$bad=$false;try{& $fn|Out-Null}catch{$bad=$true};Assert $bad $name}
function Grid-Name([string]$name,[string]$path=''){
    Get-RosterGridIdentity @(@{text=$name;x=152;y=15},@{text=$path;x=152;y=65})
}
Assert ((Resolve-RosterGridIdentity (Grid-Name '银狼LV.999') $data).id-eq'1506') 'A unique gold catalog name needs neither level nor readable path'
Assert ($null-eq(Resolve-RosterGridIdentity (Grid-Name '姬子' '记忆') $data)) 'A readable contradictory path prevents a match'
Assert ($null-eq(Resolve-RosterGridIdentity (Grid-Name '艾丝妲' '同谐') $data)) 'Four-star catalog entries cannot enter the roster'
Assert ($null-eq(Resolve-RosterGridIdentity (Grid-Name '星') $data)) 'Ambiguous protagonist form still needs a path'
Assert ((Resolve-RosterGridIdentity (Grid-Name '自定义昵称' '记忆') $data -Trailblazer).id-eq'8007') 'Verified nickname maps only to the observed path'
function Lines($name,$path='智识',$level='等级80/80'){return @(@{text=$name;y=15},@{text=$path;y=63},@{text=$level;y=130})}
Assert ((Get-RosterAccountUid @(@{text='UID:900000001'}))-eq'900000001') 'UID label required and parsed'
Bad {Get-RosterAccountUid @(@{text='900000001'})} 'Bare numbers cannot identify an account'
Bad {Get-RosterAccountUid @(@{text='UID:900000001 UID:900000002'})} 'Ambiguous account rejected'
$entries=Get-RosterMenuEntries @(@{text='角色 背包';words=@(@{text='角';x=1300;y=400;width=20;height=20},@{text='色';x=1322;y=400;width=20;height=20},@{text='背包';x=1550;y=400;width=40;height=20})})
Assert ($entries.Count-eq 2-and$entries[0].text-ceq'角色'-and$entries[1].text-ceq'背包') 'Merged full-screen OCR splits spatially distinct menu labels'
foreach($e in $data.charNames.PSObject.Properties|Where-Object{$_.Name-match'^[0-9]+$'-and$_.Name-notmatch'^80'}){
 $name=[string]$e.Value.name;$path='智识';if($name-match'^(.+)\s*[(（]([^()（）]+)[)）]$'){$name=$Matches[1].Trim();$path=$Matches[2]}
 $rosterProfileEntry=$data.profiles.PSObject.Properties[$e.Name];if($rosterProfileEntry){$path=@{Destruction='毁灭';Hunt='巡猎';Erudition='智识';Harmony='同谐';Nihility='虚无';Preservation='存护';Abundance='丰饶';Remembrance='记忆';Elation='欢愉'}[[string]$rosterProfileEntry.Value.path]}
 $r=ConvertFrom-RosterSummary (Lines $name $path) $data;Assert ($r.id-ceq$e.Name-and$r.rarity-eq$e.Value.rarity) ('Closed-set name '+$e.Name)
}
$r=ConvertFrom-RosterSummary (Lines '☆阮.梅' '同谐') $data;Assert ($r.id-eq'1303') 'Decorations and name dots normalized'
Bad {ConvertFrom-RosterSummary (Lines '姬子' '智识' '80') $data} 'Owned-character level evidence required'
Bad {ConvertFrom-RosterSummary (Lines '姬子' '智识' '等级99/80') $data} 'Invalid character level rejected'
Bad {ConvertFrom-RosterSummary (Lines '不存在的新角色') $data} 'Unknown characters never guessed'
Bad {Get-RosterPath @(@{text='巡猎 智识'})} 'Ambiguous path rejected'
$r=ConvertFrom-RosterSummary (Lines '自定义昵称' '记忆') $data $true;Assert ($r.id-eq'8007') 'Confirmed protagonist maps only observed path'
Assert (Test-RosterTrailblazerIntro @(@{text='角色简介 登上星穹列车 星核带来的危机'})) 'Protagonist information evidence'
Assert (-not(Test-RosterTrailblazerIntro @(@{text='角色简介 星穹列车'}))) 'Partial protagonist information is insufficient'
foreach($text in @('等级80/80','等级80','等级 80 左 0','等级80左00','等级80/8O','等级：1/20','等级60／70')){Assert ((Get-RosterLevel @(@{text=$text}))-in @(1,60,80)) ('Explicit current level remains readable without the dim cap: '+$text)}
foreach($text in @('80/80','角色等级80/80','等级8O/80','等级800/80','等级0/20','等级81/90','等级80/70','等级80/800')){Bad {Get-RosterLevel @(@{text=$text})} ('No guessed, misplaced or invalid level: '+$text)}
Bad {Get-RosterLevel @(@{text='等级60'},@{text='等级80'})} 'Conflicting current levels rejected'
$levelWords=@(@{text='等级80/80 0';y=130;words=@(@{text='等级';x=10;y=130;width=40;height=20},@{text='80/80';x=52;y=130;width=60;height=20},@{text='0';x=365;y=130;width=20;height=20})})
Assert ((Get-RosterLevel $levelWords)-eq 80) 'A distant search icon cannot append a digit to the level cap'
$elationIntro=@(@{text='角色简介 再次登上命运的舞台，谁是阿哈？我才是阿哈！'})
Assert (-not(Test-RosterTrailblazerIntro $elationIntro '欢愉')) 'A known ordinary Elation character introduction cannot identify the protagonist'
Assert (-not(Test-RosterTrailblazerIntro $elationIntro '记忆')) 'Elation introduction cannot validate a different path'
Assert (-not(Test-RosterTrailblazerIntro @(@{text='角色简介 谁是阿哈？我才是阿哈！'}) '欢愉')) 'Partial Elation introduction is insufficient'
Bad {ConvertFrom-RosterSummary (Lines '姬子' '欢愉') $data} 'A custom name that collides with another character must still match path'
$r=ConvertFrom-RosterSummary (Lines '姬子' '欢愉' '等级80左0') $data $true;Assert ($r.id-eq'8009') 'Confirmed custom-name Elation protagonist maps to the observed path'
$r=ConvertFrom-RosterSummary (Lines '星神*阿哈' '欢愉' '等级80左0') $data;Assert ($r.id-eq'1511') 'OCR asterisk and catalog star normalize to the same known character without protagonist fallback'
foreach($case in @(@('saber','毁灭','1014'),@('ARCHER','巡猎','1015'),@('银狼lv.999','欢愉','1506'))){$r=ConvertFrom-RosterSummary (Lines $case[0] $case[1] '等级80') $data;Assert ($r.id-ceq$case[2]) 'Catalog Latin case and punctuation do not change character identity'}
$r=ConvertFrom-RosterSummary (Lines 'Ｓａｂｅｒ' '毁灭' '等级８０／８０') $data;Assert ($r.id-ceq'1014'-and$r.level-eq 80) 'Unicode width variants preserve the same catalog identity and explicit current level'
$chars=@(@{id='1003';name='姬子';rarity=5});$roster=@{state='complete';complete=$true;source='game-character-ocr';accountUid='900000001';characters=$chars;visitedCount=1;digest=(Get-RosterDigest '900000001' $chars)}
Assert (Assert-AccountRoster $roster $data) 'Complete game roster accepted'
foreach($field in @('state','complete','source','accountUid','digest','characters','visitedCount')){
 $copy=ConvertFrom-Json (ConvertTo-Json $roster -Depth 10);switch($field){'state'{$copy.state='reading'};'complete'{$copy.complete=$false};'source'{$copy.source='manual'};'accountUid'{$copy.accountUid='unknown'};'digest'{$copy.digest='bad'};'characters'{$copy.characters=@(@{id='1001'})};'visitedCount'{$copy.visitedCount=0}}
 Bad {Assert-AccountRoster $copy $data} ('Invalid roster '+$field)
}
$copy=ConvertFrom-Json (ConvertTo-Json $roster -Depth 10);$copy.characters=@($copy.characters[0],$copy.characters[0]);$copy.visitedCount=2;Bad {Assert-AccountRoster $copy $data} 'Duplicate roster entry rejected'
Write-Output ('Roster parser/ownership checks passed: '+$checks+'; no game input.')
