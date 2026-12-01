$ErrorActionPreference='Stop';$root=Split-Path $PSScriptRoot -Parent;$JobDirectory=Join-Path $root ('work/menu-state-'+[Guid]::NewGuid().ToString('N'));[IO.Directory]::CreateDirectory($JobDirectory)|Out-Null
. (Join-Path $root 'roster-core.ps1');. (Join-Path $root 'roster-navigation.ps1')
Add-Type -TypeDefinition @'
public sealed class MenuFrame:System.IDisposable {public void Dispose(){}}
public static class RelicNative {public static int Captures,Taps;public static MenuFrame Capture(object w){Captures++;return new MenuFrame();}public static void TapNavigation(object w,string key){Taps++;}}
'@
$checks=0;function Assert($v,$m){if(-not$v){throw $m};$script:checks++}
function Bad($fn,$pattern,$m){$errorText='';try{& $fn|Out-Null}catch{$errorText=$_.Exception.Message};Assert ($errorText-match$pattern) $m}
function Line($text,$x,$y){return @{text=$text;x=$x;y=$y;width=44;height=22}}
$base=@((Line '角 色' 1710 650),(Line '商 店' 1300 400),(Line '编 队' 1320 910));$m=Get-RosterMenuState $base;Assert ($m.kind-eq'menu'-and$m.rolePoint[0]-eq 1732) 'Role plus phone context is enough without requiring the backpack label'
$m=Get-RosterMenuState @((Line '设置' 1810 300),(Line '登出' 1810 400),(Line '退出' 1810 500));Assert ($m.kind-eq'login') 'Login screen explicitly detected'
$m=Get-RosterMenuState @((Line '角色' 1710 650));Assert (-not$m.rolePoint) 'An isolated role label cannot trigger a click'
$m=Get-RosterMenuState @($base+(Line '角色' 1580 650));Assert (-not$m.rolePoint) 'Ambiguous role labels do not yield a click point'
$mapped=ConvertFrom-RosterScaledOcr @(@{text='角色';x=930;y=1110;width=90;height=60;words=@(@{text='角色';x=930;y=1110;width=90;height=60})}) @{x=1260;y=280} 3 30;Assert ($mapped[0].x-eq 1560-and$mapped[0].y-eq 640-and$mapped[0].width-eq 30) 'Scaled and padded OCR maps back to exact client coordinates'
foreach($label in @('UID','U1D','ULD','U旧','U《D','出D')){Assert ((Get-RosterAccountUid @(@{text=($label+':900000001')}) -Footer)-eq'900000001') 'Closed-set footer UID label noise tolerated'}
Assert ((Get-RosterAccountUid @(@{text='U《D二900000001'}) -Footer)-ceq'900000001') 'Footer colon glyph noise does not alter any account digit'
Bad {Get-RosterAccountUid @(@{text='900000001'}) -Footer} '唯一' 'Bare numbers are never accepted as an account'
Bad {Get-RosterAccountUid @(@{text='UID:90000000B'}) -Footer} '唯一' 'Account digit errors are not guessed'
. (Join-Path $root 'roster-menu.ps1')
$script:MarkerOcr='zh';$script:MarkerEnglishOcr=$null
function Read-RosterMappedRegion($b,$r,$n,$mode,$engine){return ,@(@{text=$script:uidVotes[[string]$engine+'-'+$mode];x=38;y=1043;width=140;height=17})}
$script:uidVotes=@{'zh-0'='UID:900000001';'zh-1'='U旧:900000001';'zh-2'='unreadable'}
Assert ((Read-RosterFooterUid $null)-ceq'900000001') 'Agreeing footer methods work without an English OCR language installed'
$script:uidVotes=@{'zh-0'='UID:900000001';'zh-1'='unreadable';'zh-2'='unreadable'}
Bad {Read-RosterFooterUid $null} 'UID' 'One isolated UID OCR result is insufficient'
$script:MarkerEnglishOcr='en';$script:uidVotes=@{'en-0'='UID:900000001';'en-1'='UID:900000002';'en-2'='unreadable';'zh-0'='UID:900000001';'zh-1'='UID:900000002';'zh-2'='unreadable'}
Bad {Read-RosterFooterUid $null} 'UID' 'Conflicting tied account votes are rejected'
function Read-RosterNeutralUid($b,$spread,$engine){return $script:neutralUidVotes[[string]$spread]}
$script:MarkerEnglishOcr=$null;$script:uidVotes=@{'zh-0'='UID:9B0000001';'zh-1'='unreadable';'zh-2'='unreadable'};$script:neutralUidVotes=@{'10'='900000001';'20'='900000001'}
Assert ((Read-RosterFooterUid $null)-ceq'900000001') 'Independent neutral text masks recover explicit digits when the colorful background corrupts ordinary OCR'
$script:neutralUidVotes=@{'10'='900000001';'20'='900000002'}
Bad {Read-RosterFooterUid $null} 'UID' 'Conflicting neutral digit masks cannot bind an account'
$script:uidVotes=@{'zh-0'='UID:900000002';'zh-1'='UID:900000002';'zh-2'='unreadable'};$script:neutralUidVotes=@{'10'='900000001';'20'='900000001'}
Bad {Read-RosterFooterUid $null} '不一致' 'Disagreeing ordinary and neutral-mask consensuses cannot bind an account'
$script:neutralUidVotes=@{}
foreach($prefix in @('UID:','U|D:','U旧．','就','U《D二','出D：','')){Assert ((Get-RosterFooterUidValue @(@{text=($prefix+'900000001');x=38;y=1043;width=140;height=17}))-ceq'900000001') 'Footer identity depends on complete digits rather than the OCR label'}
foreach($text in @('UID:90000000','UID:90000000111','UID:90000000B','UID:900000001B')){Bad {Get-RosterFooterUidValue @(@{text=$text;x=38;y=1043;width=140;height=17})} 'UID' 'Truncated, extra or corrupt account digits rejected'}
Bad {Get-RosterFooterUidValue @(@{text='UID:900000001';x=1300;y=30;width=140;height=17})} 'UID' 'Header and arbitrary screen numbers are outside the accepted UID region'
Bad {Get-RosterFooterUidValue @(@{text='UID:900000001';x=[double]::NaN;y=1043;width=140;height=17})} 'UID' 'Invalid UID geometry rejected'
Bad {Get-RosterFooterUidValue @(@{text='900000001';x=38;y=1043;width=140;height=17},@{text='900000002';x=38;y=1043;width=140;height=17})} 'UID' 'Conflicting footer values rejected'
Assert ((Get-RosterFooterUidValue @(@{text='UID：９０００００００１';x=38;y=1043;width=140;height=17}))-ceq'900000001') 'Unicode digit width is normalized without guessing any account digit'
function Check-Stop {if($script:cancelAt-gt 0-and[RelicNative]::Captures-ge$script:cancelAt){throw(New-Object OperationCanceledException('Model stop'))}}
function Start-Sleep {}
function Read-RosterMenuFrame($b){$i=[Math]::Min($script:sequence.Count-1,[RelicNative]::Captures-1);return $script:sequence[$i]}
function Read-RosterFooterUid($b){if($script:badUidCaptures-contains[RelicNative]::Captures){throw 'Unreadable model UID'};return $script:uidSequence[[Math]::Min($script:uidSequence.Count-1,[RelicNative]::Captures-1)]}
function Reset($items){[RelicNative]::Captures=0;[RelicNative]::Taps=0;$script:sequence=@($items);$script:uidSequence=@('900000001');$script:badUidCaptures=@();$script:cancelAt=0}
$ready=@{kind='menu';anchorCount=3;roleCount=1;rolePoint=@(1732,666)};$partial=@{kind='menu';anchorCount=2;roleCount=0;rolePoint=$null};$unknown=@{kind='unknown';anchorCount=0;roleCount=0;rolePoint=$null};$login=@{kind='login';anchorCount=0;roleCount=0;rolePoint=$null}
Reset (,@($ready));$r=Open-GameAccountMenu;Assert ($r.accountUid-eq'900000001'-and[RelicNative]::Captures-eq 2-and[RelicNative]::Taps-eq 0) 'Already open menu requires two stable captures and no Escape'
Reset @($partial,$partial,$ready,$ready);Open-GameAccountMenu|Out-Null;Assert ([RelicNative]::Taps-eq 0) 'Animation and missing labels cause waiting, never menu toggling'
Reset @($unknown,$unknown,$unknown,$ready,$ready);Open-GameAccountMenu|Out-Null;Assert ([RelicNative]::Taps-eq 1) 'Confirmed non-menu frames cause one bounded Escape before finding the phone'
Reset (,@($ready));$script:badUidCaptures=@(1,2);Open-GameAccountMenu|Out-Null;Assert ([RelicNative]::Captures-eq 4-and[RelicNative]::Taps-eq 0) 'Temporary UID OCR failure retries inside the open phone menu'
Reset (,@($ready));$script:uidSequence=@('900000001','900000002','900000002');$r=Open-GameAccountMenu;Assert ($r.accountUid-eq'900000002'-and[RelicNative]::Captures-eq 3) 'Mixed account frames do not count as stable identity'
Reset (,@($login));Bad {Open-GameAccountMenu} '登录页' 'Login produces a precise error';Assert ([RelicNative]::Taps-eq 0) 'No Escape or login click sent on a login screen'
Reset (,@($partial));Bad {Open-GameAccountMenu} '角色.*稳定' 'Persistent menu OCR failure preserves menu and explains cause';Assert ([RelicNative]::Taps-eq 0) 'No Escape even after all menu-only retries'
Reset (,@($unknown));Bad {Open-GameAccountMenu} '手机菜单' 'Unrecognized non-menu has a bounded failure';Assert ([RelicNative]::Taps-le 3) 'Unknown screen cannot cause an Escape loop'
Reset (,@($ready));$script:cancelAt=1;Bad {Open-GameAccountMenu} 'Model stop' 'Stop honored before subsequent OCR or navigation';Assert ([RelicNative]::Taps-eq 0) 'Cancellation produces no navigation'
Write-Output ('Roster menu/parser/retry checks passed: '+$checks+'; synthetic frames and input doubles only, actual game input: 0.')
