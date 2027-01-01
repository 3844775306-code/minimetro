# Run with Windows PowerShell 5.1 or PowerShell 7 in STA mode.
# No network, actual clipboard writes, visible windows or real credentials.
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
. (Join-Path $PSScriptRoot '..\tools\liveops\Login-Code.ps1')

$sample = 'Dummy-' + ('A' * 35) + '_Z'
function Set-RailweftClipboardData($Data, [bool]$Persist) {
    $script:attempts += @($Persist)
    $script:payload = $Data
    if ($script:attempts.Count -le $script:busy) {
        throw [Runtime.InteropServices.ExternalException]::new('Simulated clipboard failure')
    }
}
foreach ($busy in 0,1,2) {
    $attempts = @()
    $payload = $null
    $ok = Copy-RailweftCode $sample
    if ($ok -isnot [bool] -or $ok -ne ($busy -lt 2)) { throw "Incorrect result for $busy" }
    if (!$attempts[0] -or $attempts.Count -ne [Math]::Min($busy+1,2) -or $attempts[1]) {throw 'Retry sequence'}
    if ($payload.GetText() -cne $sample) {throw 'Wrong data'}
    foreach ($format in 'CanIncludeInClipboardHistory', 'CanUploadToCloudClipboard') {
        if (($payload.GetData($format).ToArray() -join ',') -ne '0,0,0,0') {throw 'Missing protection'}
    }
}
$window = New-RailweftCodeWindow $sample 24988
try {
    if ($window.Visible -or $window.Text -notmatch '127\.0\.0\.1:24988') {throw 'Window setup'}
    if ($window.Controls | Where-Object {$_.Text.Contains($sample)}) {throw 'Must be masked initially'}
    $reveal = $window.Controls | Where-Object {$_ -is [Windows.Forms.CheckBox]}
    $reveal.Checked = $true
    if ($window.Controls['manual'].Text -cne $sample) {throw 'Reveal failed'}
    $reveal.Checked = $false
    if ($window.Controls['manual'].Text.Contains($sample)) {throw 'Mask failed'}
} finally { $window.Dispose() }
if ($window.Tag) {throw 'Code retained after closing'}
Write-Host "PASS PowerShell $($PSVersionTable.PSVersion) clipboard success, retry, busy fallback, privacy flags and manual entry."
