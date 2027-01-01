[CmdletBinding()]
param(
    [switch]$SelfTest,
    [ValidateRange(1024,65535)][int]$PreferredPort = 24720
)
# Run interactively through the adjacent .cmd. SelfTest uses no clipboard or GUI.
$ErrorActionPreference = 'Stop'
$ssh = (Get-Command ssh.exe -CommandType Application | Select-Object -First 1).Source
$key = Join-Path $env:USERPROFILE '.ssh\cr_shanghai'
$known = Join-Path $env:USERPROFILE '.ssh\cr_shanghai_hosts'
if (!(Test-Path -LiteralPath $key -PathType Leaf) -or !(Test-Path -LiteralPath $known -PathType Leaf)) {
    throw '这台电脑缺少已授权的 SSH 密钥或已核验的服务器指纹。'
}
$address = 'root@139.224.40.126'
$remote = '/usr/bin/python3 -Bs /opt/railweft/ops/current/server/liveops/connect.py'
$code = $null
$copied = $false
$proc = $null
$helper = $null
. (Join-Path $PSScriptRoot 'Login-Code.ps1')

function Find-RailweftPort([int]$Preferred) {
    foreach ($candidate in @($Preferred, 0)) {
        $probe = [Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback, $candidate)
        try {
            $probe.ExclusiveAddressUse = $true
            $probe.Start(1)
            return [int]$probe.LocalEndpoint.Port
        } catch [Net.Sockets.SocketException] {
            if (!$candidate) { throw '找不到可用的本地端口。' }
        } finally { $probe.Stop() }
    }
}

function Assert-RailweftChannel {
    $owner = @(Get-NetTCPConnection -LocalAddress 127.0.0.1 -LocalPort $port -State Listen -ErrorAction SilentlyContinue)
    if ($proc.HasExited -or $owner.Count -ne 1 -or $owner[0].OwningProcess -ne $proc.Id) {
        throw '管理通道没有就绪，请关闭此窗口后重新启动。'
    }
}

function Invoke-RailweftCheck([string]$MethodName, [hashtable]$Body, [int]$Expected = 200) {
    $content = [Net.Http.StringContent]::new(($Body | ConvertTo-Json -Compress), [Text.Encoding]::UTF8, 'application/json')
    $response = $client.PostAsync("$url/api/$MethodName", $content).GetAwaiter().GetResult()
    try {
        if ([int]$response.StatusCode -ne $Expected) {throw "检查 $MethodName 未通过 ($([int]$response.StatusCode))"}
        return ($response.Content.ReadAsStringAsync().GetAwaiter().GetResult() | ConvertFrom-Json)
    } finally { $response.Dispose(); $content.Dispose() }
}

function Test-RailweftAccess {
    Add-Type -AssemblyName System.Net.Http
    $handler = [Net.Http.HttpClientHandler]::new()
    $handler.AllowAutoRedirect = $false
    $handler.UseProxy = $false
    $client = [Net.Http.HttpClient]::new($handler)
    try {
        $client.Timeout = [TimeSpan]::FromSeconds(15)
        $client.DefaultRequestHeaders.Add('Origin', $url)
        $html = $client.GetStringAsync("$url/").GetAwaiter().GetResult()
        if (!$html.Contains('id="console"')) {throw '无法确认调度台页面。'}
        $null = Invoke-RailweftCheck 'state' @{} 401
        Assert-RailweftChannel
        $login = Invoke-RailweftCheck 'login' @{code=$code}
        if ($login.token -cnotmatch '^[A-Za-z0-9_-]{43}$') {throw '无法确认会话。'}
        $null = Invoke-RailweftCheck 'login' @{code=$code} 401
        $client.DefaultRequestHeaders.Authorization = [Net.Http.Headers.AuthenticationHeaderValue]::new('Bearer', $login.token)
        $state = Invoke-RailweftCheck 'state' @{}
        $report = Invoke-RailweftCheck 'overview' @{}
        if ($report.days.Count -ne 30 -or $null -eq $state.serial) {throw '统计或版本信息不完整。'}
        $null = Invoke-RailweftCheck 'history' @{before=([long]$state.revision + 1)}
        $empty = ($null -eq $state.live.notice -and $null -eq $state.live.event)
        Write-Host "PASS SSH, one-use login, statistics and history. Revision $($state.revision), empty live feed = $empty"
        $null = Invoke-RailweftCheck 'logout' @{}
    } finally { $client.Dispose() }
}

try {
    $port = Find-RailweftPort $PreferredPort
    $flags = @('-F','NUL','-T','-o','BatchMode=yes','-o','IdentitiesOnly=yes','-o','ForwardAgent=no',
        '-o','StrictHostKeyChecking=yes','-o','UpdateHostKeys=no','-o',"UserKnownHostsFile=$known",
        '-o','ConnectTimeout=15','-o','ExitOnForwardFailure=yes','-o','ServerAliveInterval=20',
        '-o','ServerAliveCountMax=3','-i',$key,'-L',"127.0.0.1:$($port):127.0.0.1:17482",$address,$remote)
    $info = [Diagnostics.ProcessStartInfo]::new()
    $info.FileName = $ssh
    $info.Arguments = ($flags | ForEach-Object { '"'+$_+'"' }) -join ' '
    $info.UseShellExecute = $false
    $info.CreateNoWindow = $true
    $info.RedirectStandardOutput = $true
    $info.RedirectStandardError = $true
    $info.RedirectStandardInput = $true
    Write-Host '织轨 · 正在连接私有调度台…'
    $proc = [Diagnostics.Process]::Start($info)
    $line = $proc.StandardOutput.ReadLineAsync()
    if (!$line.Wait(25000) -or $line.Result -cnotmatch '^[A-Za-z0-9_-]{43}$') {
        throw '未能建立 SSH 通道。请检查网络、服务器指纹和部署权限。'
    }
    $code = $line.Result
    $line = $null
    $timer = [Diagnostics.Stopwatch]::StartNew()
    $url = "http://127.0.0.1:$port"
    Assert-RailweftChannel
    Write-Host "本次管理地址 $url"
    if ($SelfTest) {
        Test-RailweftAccess
    } else {
        Add-Type -AssemblyName System.Windows.Forms
        Add-Type -AssemblyName System.Drawing
        $copied = Copy-RailweftCode $code
        Assert-RailweftChannel
        try { Start-Process -FilePath $url -WindowStyle Normal }
        catch { Write-Warning '请在浏览器中手动打开上方的本次管理地址。' }
        if ($copied) {
            Write-Host '在「一次性登录码」中按 Ctrl+V，点击「进入调度台」。60 秒后尝试清除剪贴板里的登录码。'
        } else {
            Write-Host '剪贴板不可用，连接仍在。请用备用窗口把登录码拖到本次管理页的登录码框。'
            $helper = New-RailweftCodeWindow $code $port
            $helper.Show()
        }
        Write-Host '无法粘贴时，在此窗口按 R 打开备用窗口。登录码两分钟内有效。'
        Write-Host '操作期间请保留此窗口。按回车或在网页退出，均可结束连接。'
        while (!$proc.HasExited -and $timer.Elapsed.TotalSeconds -lt 7320) {
            # Delayed clipboard rendering and the optional modeless window both need an STA message pump.
            [Windows.Forms.Application]::DoEvents()
            if (![Console]::IsInputRedirected -and [Console]::KeyAvailable) {
                $pressed = [Console]::ReadKey($true).Key
                if ($pressed -eq 'Enter') { break }
                if ($pressed -eq 'R' -and $code -and $timer.Elapsed.TotalSeconds -lt 120) {
                    Assert-RailweftChannel
                    if (!$helper -or $helper.IsDisposed) { $helper = New-RailweftCodeWindow $code $port }
                    $helper.Show()
                    $helper.Activate()
                }
            }
            if ($copied -and $timer.Elapsed.TotalSeconds -ge 60 -and (Clear-RailweftClipboard $code)) {
                $copied = $false
            }
            if ($code -and $timer.Elapsed.TotalSeconds -ge 120) {
                if ($helper) { $helper.Dispose(); $helper = $null }
                if ($copied) { Write-Warning '剪贴板正忙，请手动清除已过期的登录码。' }
                $copied = $false
                $code = $null
            }
            Start-Sleep -Milliseconds 50
        }
        Write-Host '调度台已关闭。再次使用请重新打开启动器。'
    }
} finally {
    if ($helper) { $helper.Dispose() }
    if ($copied -and !(Clear-RailweftClipboard $code)) {Write-Warning '剪贴板正忙，请手动清除一次性登录码。'}
    $code = $null
    if ($proc) {
        try {
            if (!$proc.HasExited) {
                $proc.StandardInput.Close()
                if (!$proc.WaitForExit(2500)) { $proc.Kill(); $null = $proc.WaitForExit(3000) }
            }
        } finally { $proc.Dispose() }
    }
}
