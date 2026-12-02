param([string]$RecordedExport = '',[int]$ExpectedFiveStars=2820)
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
. (Join-Path $root 'live-core.ps1')

# Load only the archive handlers. This never starts a server, exporter or game process.
$ast = [System.Management.Automation.Language.Parser]::ParseFile((Join-Path $root 'server.ps1'),[ref]$null,[ref]$null)
foreach ($name in @('Json','Test-CaptureRunning','Capture-Status','Stop-Capture','Get-LatestCapture','Get-SavedCapture')) {
    $fn = $ast.Find({param($node) $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq $name},$false)
    . ([scriptblock]::Create($fn.Extent.Text))
}
function Get-OpenLiveGameSession { return $script:fixtureSession }
function Assert-Case($Pass,[string]$Case) { if (-not $Pass) { throw $Case } }

$dataBase = Join-Path $root ('work/fast-capture-'+[Guid]::NewGuid().ToString('N'))
$pending = Join-Path $dataBase 'captures/pending'
[IO.Directory]::CreateDirectory($pending) | Out-Null
try {
    $path = Join-Path $dataBase 'status.json'
    Write-LiveFile $path '{"step":1}'
    $open = [IO.File]::Open($path,[IO.FileMode]::Open,[IO.FileAccess]::Read,([IO.FileShare]::ReadWrite-bor[IO.FileShare]::Delete))
    try { Write-LiveFile $path '{"step":2}' } finally { $open.Dispose() }
    Assert-Case ((Read-LiveFile $path) -eq '{"step":2}') 'Replace while a status reader is open'
    Assert-Case (@(Get-ChildItem -LiteralPath $dataBase -Filter '*.tmp').Count -eq 0) 'Atomic writer left temporary files'
    $script:fixtureSession = '100:200:300'
    $archive = '{"source":"reliquary_archiver","metadata":{"uid":"100000000"},"relics":[{"rarity":5}]}'
    foreach ($scenario in @('complete','changed','stopped','invalid','no-uid','timeout','waiting','stop-after-export')) {
        $script:liveBag = $null
        $output = Join-Path $pending ($scenario+'.json')
        $script:capture = @{id=$scenario;state='running';session=$fixtureSession;started=Get-Date;output=$output;process=@{HasExited=$true;ExitCode=0}}
        switch ($scenario) {
            'changed' { $capture.session = '101:201:301' }
            'stopped' { Stop-Capture | Out-Null }
            'timeout' { $capture.started = (Get-Date).AddSeconds(-140);$capture.process.HasExited=$false }
            'waiting' { $capture.process.HasExited = $false }
        }
        if ($scenario -ne 'timeout') {
            $content = switch ($scenario) {
                'invalid' { '{"relics":' }
                'no-uid' { '{"relics":[]}' }
                default { $archive }
            }
            Write-LiveFile $output $content
        }
        if ($scenario -eq 'stop-after-export') {
            Assert-Case ((Stop-Capture).state -eq 'complete') 'A completed export takes priority over a late stop'
        }
        $status = Capture-Status | ConvertFrom-Json
        $expected = switch ($scenario) {
            {$_ -in @('invalid','timeout')} { 'failed' }
            'stopped' { 'stopped' }
            'waiting' { 'running' }
            default { 'complete' }
        }
        Assert-Case ($status.state -eq $expected) "Wrong outcome for $scenario"
        $expectedReady = $scenario -in @('complete','stop-after-export')
        Assert-Case ([bool]$status.ready -eq ($expectedReady -or $scenario -eq 'changed')) "Wrong ready state for $scenario"
        Assert-Case ([bool]$script:liveBag -eq $expectedReady) "Wrong session authorization for $scenario"
        if ($scenario -eq 'complete') {
            Assert-Case ($status.data.relics.Count -eq 1) 'Batch result lost the relic'
            $script:liveBag=$null
            $saved=Get-LatestCapture | ConvertFrom-Json
            Assert-Case ($saved.data.relics.Count -eq 1 -and $saved.ready) 'Saved export can resume after a restart'
            Assert-Case ((Capture-Status | ConvertFrom-Json).ready -eq $true) 'Repeated poll lost readiness'
        }
    }
    if ($RecordedExport) {
        $file = Join-Path $pending 'recorded.json'
        [IO.File]::Copy($RecordedExport,$file)
        $script:capture = @{id='recorded';state='running';session=$fixtureSession;started=Get-Date;output=$file;process=@{HasExited=$true}}
        $status = Capture-Status | ConvertFrom-Json
        Assert-Case ($status.state -eq 'complete' -and $status.ready) 'Recorded export not accepted'
        $count = @($status.data.relics | Where-Object {$_.rarity -eq 5}).Count
        Assert-Case ($count -eq $ExpectedFiveStars) 'Recorded export lost five-star relics'
        Write-Output "Recorded Reliquary export: $count five-star relics accepted."
    }
    Write-Output 'Reliquary archive, timeout, cancellation, session binding and atomic status passed. Game input: 0.'
} finally {
    $verified = (Resolve-Path -LiteralPath $dataBase).Path
    if ($verified.StartsWith((Join-Path $root 'work/fast-capture-'),[StringComparison]::OrdinalIgnoreCase)) {
        Remove-Item -LiteralPath $verified -Recurse -Force
    }
}
