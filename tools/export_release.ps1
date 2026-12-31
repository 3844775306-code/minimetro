#requires -Version 7.0
# Build from a clean, private working copy. Does not publish or modify player data.
[CmdletBinding()]
param(
    [string]$Godot = 'godot',
    [ValidateSet('Windows', 'Android', 'Web', 'Press')]
    [string[]]$Platforms = @('Windows', 'Web', 'Press'),
    [string]$Output,
    [string]$Trailer
)
$ErrorActionPreference = 'Stop'
$source = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
$project = Get-Content -LiteralPath "$source/project.godot" -Raw -Encoding utf8
if ($project -notmatch '(?m)^config/version="(\d+\.\d+\.\d+(?:-rc\.\d+)?)"') { throw 'Missing application version.' }
$version = $Matches[1]
$label = "Railweft-$version"
$isCandidate = $version -match '-rc\.\d+$'
if (!$Output) { $Output = "$source/build/$version" }
if ($Platforms -contains 'Android') {
    foreach ($key in 'PATH','USER','PASSWORD') {
        if (![Environment]::GetEnvironmentVariable("GODOT_ANDROID_KEYSTORE_RELEASE_$key")) {
            throw "Set GODOT_ANDROID_KEYSTORE_RELEASE_$key for the signing process."
        }
    }
    if (!(Test-Path -LiteralPath $env:GODOT_ANDROID_KEYSTORE_RELEASE_PATH -PathType Leaf)) {
        throw 'Signing key unavailable.'
    }
}
if ($Platforms -contains 'Web') {
    $ffmpeg = (Get-Command -Name 'ffmpeg' -CommandType Application -ErrorAction Stop | Select-Object -First 1).Source
}
if ($Trailer) { $Trailer = (Resolve-Path -LiteralPath $Trailer).Path }
$target = (New-Item -ItemType Directory -Path $Output -Force).FullName
if (!$Trailer -and (Test-Path -LiteralPath "$target/$label-trailer.mp4")) { $Trailer = "$target/$label-trailer.mp4" }
$root = (Get-Item -LiteralPath ([IO.Path]::GetTempPath())).FullName
$name = 'railweft-export-' + [guid]::NewGuid().ToString('N')
$workspace = (New-Item -ItemType Directory -Path (Join-Path $root $name)).FullName
$stage = (New-Item -ItemType Directory -Path "$workspace/game").FullName
$products = (New-Item -ItemType Directory -Path "$workspace/files").FullName
function Invoke-RailweftExport([string]$Preset, [string]$Path) {
    $options = @('--headless', '--path', $stage)
    if ($Preset -eq 'Import') { $options += '--import' }
    else { $options += @('--export-release', $Preset, $Path) }
    Write-Host "Railweft $version - $Preset"
    $ErrorActionPreference = 'Continue'
    $log = & $engine @options 2>&1 | ForEach-Object {
        $line = [string]$_
        foreach ($secret in @($env:GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD, $env:GODOT_ANDROID_KEYSTORE_RELEASE_PATH)) {
            if ($secret) { $line = $line.Replace($secret,'[redacted]') }
        }
        $line
    }
    $status = $LASTEXITCODE
    if ($status -ne 0 -or ($log -match 'SCRIPT ERROR|ERROR:|EXPORT_FAILED') -or
        ($Path -and !(Test-Path -LiteralPath $Path -PathType Leaf))) {
        $log | Select-String -Pattern 'ERROR|WARNING|failed' | Select-Object -First 12 | ForEach-Object { Write-Host $_ }
        throw "$Preset failed (exit $status)."
    }
}
function Compress-RailweftDirectory([string]$Directory, [string]$Asset) {
    [IO.Compression.ZipFile]::CreateFromDirectory($Directory, "$products/$label-$Asset.zip",
        [IO.Compression.CompressionLevel]::Optimal, $false)
}
try {
    if ($Platforms | Where-Object { $_ -ne 'Press' }) {
        $engine = (Get-Command -Name $Godot -CommandType Application -ErrorAction Stop | Select-Object -First 1).Source
        foreach ($path in 'art','audio','autoload','cloud','data','input','map_editor','model','sim',
                'tutorial','ui','view','web','main.gd','main.gd.uid','main.tscn','project.godot',
                'icon.svg','icon.svg.import','export_presets.cfg') {
            Copy-Item -LiteralPath "$source/$path" -Destination $stage -Recurse -Force
        }
        New-Item -ItemType Directory -Path "$stage/tools" | Out-Null
        foreach ($file in 'demo_setup.gd','demo_setup.gd.uid') {
            Copy-Item -LiteralPath "$source/tools/$file" -Destination "$stage/tools"
        }
        # Public builds never inherit a developer's database, cloud credentials or test data.
        [IO.File]::WriteAllText("$stage/cloud/supabase_config.json", '{"enabled":false,"community_v2":false}')
        if ($isCandidate) {
            # Use a separate app on Android and a separate Windows save directory for local candidates.
            $presetFile = Join-Path $stage 'export_presets.cfg'
            $preset = [IO.File]::ReadAllText($presetFile)
            $preset = $preset.Replace('package/unique_name="io.github.u3844775306.railweft"','package/unique_name="io.github.u3844775306.railweft.preview"')
            $preset = $preset.Replace('package/name="织轨 Railweft"','package/name="织轨 Preview"')
            [IO.File]::WriteAllText($presetFile, $preset)
            $candidateProject = $project.Replace('Godot/app_userdata/MiniMetro','Godot/app_userdata/RailweftPreview')
            [IO.File]::WriteAllText("$stage/project.godot", $candidateProject)
        }
        Invoke-RailweftExport 'Import' ''
    }
    if ($Platforms -contains 'Windows') {
        Invoke-RailweftExport 'Windows Desktop' "$products/$label-windows-x64.exe"
    }
    if ($Platforms -contains 'Web') {
        $site = (New-Item -ItemType Directory -Path "$workspace/web").FullName
        Invoke-RailweftExport 'Web' "$site/play.html"
        foreach ($file in 'index.html','station.css','station.js','RailweftLatin.woff2','RailweftHan.woff2','title.svg','day.webp','night.webp') {
            Copy-Item -LiteralPath "$source/web/$file" -Destination $site
        }
        Copy-Item -LiteralPath "$source/icon.svg" -Destination $site
        Copy-Item -LiteralPath "$source/art/THIRD_PARTY_NOTICES.txt" -Destination "$site/notices.txt"
        [IO.File]::WriteAllText("$site/.nojekyll",'')
        foreach ($picture in 'network','compare','puzzle','campaign','workshop') {
            & $ffmpeg -v error -i "$source/docs/press/$picture.png" -frames:v 1 -c:v libwebp -quality 95 -compression_level 6 "$site/$picture.webp"
            if ($LASTEXITCODE -ne 0) { throw "Cannot prepare $picture." }
        }
        & $ffmpeg -v error -i "$source/docs/press/cover.png" -frames:v 1 -q:v 2 "$site/cover.jpg"
        if ($LASTEXITCODE -ne 0) { throw 'Cannot prepare cover.' }
        if ($Trailer) {
            Copy-Item -LiteralPath $Trailer -Destination "$site/trailer.mp4"
            Copy-Item -LiteralPath $Trailer -Destination "$products/$label-trailer.mp4"
        } else {
            # A source-only checkout can use the official hosted trailer without bundling the MP4.
            foreach ($path in "$site/index.html","$site/station.js") {
                $html = [IO.File]::ReadAllText($path).Replace('trailer.mp4', 'https://3844775306-code.github.io/minimetro/trailer.mp4')
                [IO.File]::WriteAllText($path, $html)
            }
        }
        Compress-RailweftDirectory $site 'web'
    }
    if ($Platforms -contains 'Android') {
        $apk = "$products/$label-android.apk"
        Invoke-RailweftExport 'Android' $apk
        if (Test-Path -LiteralPath "$apk.idsig") { Remove-Item -LiteralPath "$apk.idsig" }
    }
    if ($Platforms -contains 'Press') {
        $press = (New-Item -ItemType Directory -Path "$workspace/press").FullName
        Get-ChildItem -LiteralPath "$source/docs/press" -File | Where-Object { $_.Extension -in '.png','.md' } |
            Copy-Item -Destination $press
        Copy-Item -LiteralPath "$source/icon.svg","$source/art/railweft.svg","$source/art/wordmark.svg",
            "$source/art/icon_1024.png","$source/web/title.svg" -Destination $press
        Compress-RailweftDirectory $press 'press-kit'
    }
    Get-ChildItem -LiteralPath $products -File | Copy-Item -Destination $target -Force
    $checksums = Get-ChildItem -LiteralPath $target -File -Filter "$label-*" |
        Where-Object { $_.Extension -in '.mp4','.exe','.apk','.zip' } | Sort-Object Name |
        ForEach-Object { (Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256).Hash.ToLowerInvariant() + '  ' + $_.Name }
    [IO.File]::WriteAllLines("$target/SHA256SUMS.txt", [string[]]$checksums)
    $checksums
} finally {
    $temp = Get-Item -LiteralPath $workspace
    if ($temp.FullName -eq (Join-Path $root $name) -and $temp.Name -eq $name -and
        !($temp.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
        Remove-Item -LiteralPath $temp.FullName -Recurse -Force
    }
}
