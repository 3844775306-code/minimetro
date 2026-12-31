#requires -Version 7.0
# Compare real window frame times on one machine. Use -Results to re-check a saved batch.
[CmdletBinding(DefaultParameterSetName='Capture')]
param(
    [Parameter(ParameterSetName='Capture',Mandatory)][string]$Previous,
    [Parameter(ParameterSetName='Capture')][string]$Release,
    [Parameter(ParameterSetName='Capture')][string]$Godot = 'godot',
    [Parameter(ParameterSetName='Capture')][ValidateRange(1,24)][int]$Runs = 6,
    [Parameter(ParameterSetName='Capture')][string]$Output,
    [Parameter(ParameterSetName='Results',Mandatory)][string]$Results,
    [switch]$EnforceBudget
)
$ErrorActionPreference='Stop'
$project=(Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
function Get-FrameMedian([double[]]$Values) {
    $sorted=@($Values|Sort-Object)
    $mid=[int][Math]::Floor($sorted.Count/2)
    if ($sorted.Count % 2) { return $sorted[$mid] }
    return 0.5*($sorted[$mid-1]+$sorted[$mid])
}

if ($PSCmdlet.ParameterSetName -eq 'Capture') {
    $engine=(Get-Command $Godot -CommandType Application | Select-Object -First 1).Source
    $roots=@{before=(Resolve-Path -LiteralPath $Previous).Path;cur=$project}
    if ($Release) { $roots.v1=(Resolve-Path -LiteralPath $Release).Path }
    foreach ($dir in $roots.Values) {
        if (!(Test-Path -LiteralPath "$dir/project.godot")) { throw "No Godot project in $dir." }
        $cloud=Get-Content -LiteralPath "$dir/cloud/supabase_config.json" -Raw | ConvertFrom-Json
        if ($cloud.enabled) { throw "Use offline project copies for benchmarking." }
    }
    if (($roots.Values | Sort-Object -Unique).Count -ne $roots.Count) { throw 'Use distinct project directories.' }
    if (!$Output) { $Output=Join-Path $project ('build/frames-'+(Get-Date -Format 'yyyyMMdd-HHmmss')) }
    $Results=(New-Item -ItemType Directory -Path $Output -Force).FullName
    if (Get-ChildItem -LiteralPath $Results -Filter 'fps-*.json') { throw 'Choose a new directory for these measurements.' }
    $old=@{}
    $profiles=(Get-Item -LiteralPath ([IO.Path]::GetTempPath())).FullName
    $name='railweft-frames-'+[guid]::NewGuid().ToString('N')
    $homePath=(New-Item -ItemType Directory -Path (Join-Path $profiles $name)).FullName
    try {
        foreach ($key in 'APPDATA','LOCALAPPDATA','HOME','XDG_CONFIG_HOME','XDG_DATA_HOME','XDG_CACHE_HOME') {
            $old[$key]=[Environment]::GetEnvironmentVariable($key,'Process')
            [Environment]::SetEnvironmentVariable($key,$homePath,'Process')
        }
        foreach ($dir in $roots.Values) {
            & $engine --headless --path $dir --import *> "$homePath/import.log"
            if ($LASTEXITCODE -or (Select-String -Path "$homePath/import.log" -Pattern 'ERROR:|SCRIPT ERROR')) {
                Get-Content "$homePath/import.log" -Tail 12
                throw "Import failed for $dir"
            }
        }
        # Rotate launch order, then reverse the entire sequence for reduced motion.
        $orders='v1 before cur','cur v1 before','before cur v1','v1 cur before','before v1 cur','cur before v1'
        if (!$Release) { $orders='before cur','cur before' }
        $sequence=@(for ($i=0;$i -lt $Runs;$i++) { $orders[$i % $orders.Count].Split(' ') })
        $firstState = ''
        $run=@('--audio-driver','Dummy','--windowed','--position','-10000,-10000','--disable-vsync',
            '--fixed-fps','60','--max-fps','0','--resolution','1280x720','--quit-after','1140',
            '--script',"$project/tools/frame_lab.gd",'--','--frames=420','--skip-onboarding')
        foreach ($mode in 'std','low') {
            if ($mode -eq 'low') { [Array]::Reverse($sequence) }
            $i=0
            foreach ($key in $sequence) {
                $round=1+[int][Math]::Floor($i/$roots.Count)
                $i++
                $label="fps-$mode$round-$key"
                $extra=@("--raw=$Results/$label.json")
                if ($mode -eq 'low') { $extra+='--reduced' }
                if ($round -eq 1 -and ($mode -eq 'std' -or $key -eq 'cur')) { $extra+="--still=$Results/$label.png" }
                Write-Host "Measuring $label"
                & $engine --path $roots[$key] @run @extra *> "$Results/$label.log"
                if ($LASTEXITCODE -or (Select-String -Path "$Results/$label.log" -Pattern 'ERROR:|SCRIPT ERROR')) {
                    Get-Content "$Results/$label.log" -Tail 12
                    throw "Rendering failed. See $Results/$label.log"
                }
                $sample=Get-Content -LiteralPath "$Results/$label.json" -Raw|ConvertFrom-Json
                $id=($sample.delivered,$sample.waiting,$sample.riding,$sample.positions,$sample.steps) -join '|'
                if (!$firstState) { $firstState=$id }
                if ($id -ne $firstState) { throw "Simulation changed at $label ($firstState vs $id)." }
                Write-Host "  P95 $($sample.p95_ms) ms, $($sample.draw_calls) draw calls, state $id"
            }
        }
    } finally {
        foreach ($key in $old.Keys) { [Environment]::SetEnvironmentVariable($key,$old[$key],'Process') }
        $temp=Get-Item -LiteralPath $homePath
        if ($temp.FullName -eq (Join-Path $profiles $name) -and $temp.Name -eq $name -and
            !($temp.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
            Remove-Item -LiteralPath $temp.FullName -Recurse -Force
        }
    }
}

$records=@()
$signature=''
foreach ($f in Get-ChildItem -LiteralPath $Results -File -Filter 'fps-*.json') {
    if ($f.Name -notmatch '^fps-(std|low)([1-9]\d*)-(cur|before|v1)\.json$') { continue }
    $mode,$round,$key=$Matches[1],[int]$Matches[2],$Matches[3]
    $t=Get-Content -LiteralPath $f.FullName -Raw | ConvertFrom-Json
    if ($t.reduced -ne ($mode -eq 'low') -or $t.display -eq 'headless' -or $t.warmup -ne 120 -or
        [Math]::Abs($t.steps-540) -gt 1 -or $t.samples -ne 420 -or $t.frame_us.Count -ne 420 -or $t.stops -ne 60 -or $t.lines -ne 10 -or
        $t.trains -ne 30 -or ($t.delivered+$t.waiting+$t.riding) -ne 540 -or $t.draw_calls -le 0) {
        throw "Bad frame sample in $($f.Name)"
    }
    $state=($t.gpu,$t.display,$t.driver,$t.size,$t.steps,$t.delivered,$t.waiting,$t.riding,$t.positions) -join '|'
    if (!$signature) { $signature=$state }
    if ($state -ne $signature) { throw "Device or simulation state differs in $($f.Name)" }
    $timing=@($t.frame_us|Sort-Object)
    foreach ($rank in 50,95,99) {
        $field=if ($rank -eq 50) { 'median_ms' } else { "p$($rank)_ms" }
        $index=[int][Math]::Ceiling($t.samples*$rank/100.0)-1
        if ([Math]::Abs($timing[$index]/1000.0-$t.$field) -gt 0.00001) { throw "Wrong $field in $($f.Name)" }
    }
    $records+=[pscustomobject]@{mode=$mode;version=$key;round=$round;p50=$t.median_ms;p95=$t.p95_ms;p99=$t.p99_ms;calls=$t.draw_calls}
}
if (!$records.Count) { throw 'No frame_lab output detected.' }
$versions=if ($records.version -contains 'v1') { @('v1','before','cur') } else { @('before','cur') }
$count=($records.round|Measure-Object -Maximum).Maximum
$missed=$false
Write-Host "State $signature"
$summary=foreach ($mode in 'std','low') {
    $prior=@($records|Where-Object {$_.mode -eq $mode -and $_.version -eq 'before'})
    if (!$prior.Count) { throw "Missing baseline $mode" }
    $previous=Get-FrameMedian $prior.p95
    foreach ($key in $versions) {
        $set=@($records|Where-Object {$_.mode -eq $mode -and $_.version -eq $key})
        if ($set.Count -ne $count -or @($set.round|Sort-Object -Unique).Count -ne $count) { throw "Incomplete $mode $key batch" }
        $p95=Get-FrameMedian $set.p95
        $diff=100*($p95/$previous-1)
        if ($key -eq 'cur' -and $diff -gt 10) { $missed=$true }
        [pscustomobject]@{mode=$mode;version=$key;runs=$count;median_ms=(Get-FrameMedian $set.p50);p95_ms=$p95;
            p99_ms=(Get-FrameMedian $set.p99);calls=(Get-FrameMedian $set.calls);vs_previous_pct=[Math]::Round($diff,2)}
    }
}
$summary
if ($EnforceBudget -and $missed) { throw 'P95 exceeded 110% of the previous build.' }
