# Run from PowerShell with a Godot 4.7 console executable. No online services required.
[CmdletBinding()]
param(
    [string] $Godot = 'godot',
    [switch] $Extended,
    [switch] $PuzzleBalance
)

$ErrorActionPreference = 'Stop'
$project = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
$engine = (Get-Command -Name $Godot -CommandType Application -ErrorAction Stop | Select-Object -First 1).Source
$root = [IO.Path]::GetFullPath([IO.Path]::GetTempPath())
$profileName = 'metro-check-' + [guid]::NewGuid().ToString('N')
$temporary = New-Item -ItemType Directory -Path (Join-Path $root $profileName)
$old = @{}

function Invoke-MetroValidation {
    param(
        [string] $Label,
        [string[]] $Options,
        [string] $Expected,
        [int] $ExitCode = 0
    )
    Write-Host "Checking $Label"
    $ErrorActionPreference = 'Continue'
    $log = & $engine --headless --path $project @Options 2>&1 | ForEach-Object { "$_" }
    $status = $LASTEXITCODE
    $ErrorActionPreference = 'Stop'
    $errors = @($log | Select-String -Pattern 'SCRIPT ERROR|ERROR:|WARNING:|^FAIL |leaked|Orphan StringName|CLOUD_CONFIG .*live=true')
    if ($status -ne $ExitCode -or $errors.Count -gt 0 -or ($Expected -and -not ($log -match $Expected))) {
        $errors | Select-Object -First 25 | ForEach-Object { Write-Host $_ }
        $log | Select-Object -Last 15 | ForEach-Object { Write-Host $_ }
        throw "Failed $Label (exit $status)"
    }
    $log | Select-String 'PASSED|^ROUTES |^CAMPAIGN 12|^BENCH |^RESULT |^METRO_CHECK|^RATE |^LAB DONE' |
        ForEach-Object { Write-Host $_ }
    if ($Label -eq 'six-week operations') {
        if (@($log -match '0 unlinked .* 252 snapshots').Count -ne 12 -or @($log -match '^DRAIN .* 0 left').Count -ne 12) {
            throw 'Expected 12 fully connected, reproducible cities with empty final queues.'
        }
    }
}

try {
    foreach ($name in @('APPDATA', 'LOCALAPPDATA', 'XDG_DATA_HOME', 'XDG_CONFIG_HOME', 'XDG_CACHE_HOME', 'HOME')) {
        $old[$name] = [Environment]::GetEnvironmentVariable($name, 'Process')
        [Environment]::SetEnvironmentVariable($name, $temporary.FullName, 'Process')
    }
    Invoke-MetroValidation 'resource import' @('--import') ''
    Invoke-MetroValidation 'launch' @('--fixed-fps','60','--quit-after','320') 'CLOUD_CONFIG .*live=false'
    Invoke-MetroValidation 'models' @('--script','res://tests/run_tests.gd','--quit-after','3000') '^TESTS PASSED'
    Invoke-MetroValidation 'scene and input flow' @('--fixed-fps','60','--script','res://tests/run_flow.gd','--quit-after','3000') '^FLOW PASSED'
    foreach ($sample in @('wuhan','chongqing')) {
        $pack = Join-Path $project "data/samples/$sample.mt12"
        Invoke-MetroValidation $sample @('--script','res://tools/review_creation.gd','--',$pack) '^METRO_CHECK_OK '
    }
    $bad = Join-Path $temporary.FullName 'truncated.mt12'
    [IO.File]::WriteAllText($bad, 'MT12.truncated')
    Invoke-MetroValidation 'rejection of truncated codes' @('--script','res://tools/review_creation.gd','--',$bad) '^METRO_CHECK_FAILED ' 1
    if ($PuzzleBalance) {
        Invoke-MetroValidation 'puzzle difficulty' @('--script','res://tools/puzzle_lab.gd','--','--samples=96','--seed=2026','--verify') '^LAB DONE .*errors=0'
    }
    if ($Extended) {
        Invoke-MetroValidation 'terrain' @('--script','res://tools/route_lab.gd','--','--samples=300','--seed=37') '^ROUTES PASSED .*errors=0'
        Invoke-MetroValidation 'network load' @('--script','res://tools/performance_lab.gd','--','--ticks=7200','--queue=200','--fleet=5','--repeat=2') '^RESULT '
        Invoke-MetroValidation 'six-week operations' @('--script','res://tools/campaign_lab.gd','--','--city=all','--weeks=6','--seed=71','--schedule','--drain=1800') '^CAMPAIGN 12 cities .* 0 failures'
    }
    Write-Host 'LOCAL RELEASE CHECKS PASSED'
} finally {
    foreach ($name in $old.Keys) {
        [Environment]::SetEnvironmentVariable($name, $old[$name], 'Process')
    }
    $actual = Get-Item -LiteralPath $temporary.FullName
    if ($actual.Name -eq $profileName -and $actual.Parent.FullName -eq (Get-Item -LiteralPath $root).FullName -and
        -not ($actual.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
        Remove-Item -LiteralPath $actual.FullName -Recurse -Force
    }
}
