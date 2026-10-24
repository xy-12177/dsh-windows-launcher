# DeepSeek Harness Web GUI launcher -- windowless.
#
# GOALS
#   1. One desktop click reliably puts the harness UI in front of the user.
#   2. No console window is left on screen, ever.
#
# WHY IT LOOKS LIKE THIS
#
#  * The harness server IS the long-lived process, so "no resident window"
#    means the server must run with no window at all -- not `cmd /k`. We
#    therefore spawn node.exe on dsh's bin.js directly (the same argv dsh.cmd
#    builds) with -WindowStyle Hidden and both streams redirected into .run\.
#    Node's writes to a redirected FILE are synchronous, so the URL line is on
#    disk the instant it is printed; a pipe or Tee-Object would have buffered it.
#
#  * We pass --no-open and open the browser ourselves. dsh's own handoff calls
#    ShellExecute, and when Edge is already running that only appends a
#    background TAB to an existing window, which Windows' foreground lock then
#    refuses to raise -- the "two consoles and nothing else" symptom. Opening
#    `msedge --new-window` plus an explicit foreground grab is what makes the
#    UI actually appear.
#
#  * --no-open is only safe because we read dsh's own token URL back out of the
#    log. Opening the bare root URL would show 401: the browser cookie is
#    minted by exchanging the process launch token at `/?token=...`.
#
#  * The token stays valid for the life of the server process, so .run\state.json
#    caches it next to the server PID. A second click on the shortcut reuses it
#    and re-opens the UI instead of 401-ing or booting a doomed second instance.
#
#  * A windowless launcher cannot report failure by printing, so every failure
#    path ends in a MessageBox carrying the tail of the server log.
#
# Usage:  start-dsh.vbs (desktop shortcut)  |  powershell -File start-dsh.ps1
param(
    [int]$Port = 4080,
    [int]$WaitMs = 180000,
    [string]$WorkDir = '',
    [switch]$AppWindow,
    [switch]$Preview,
    [switch]$StaticMascot,
    [int]$PreviewSeconds = 12
)

$ErrorActionPreference = 'Stop'

. (Join-Path $PSScriptRoot 'Initialize-UiRuntime.ps1')
Initialize-DshNative

# install.ps1 writes dsh-launcher.json next to this script; explicit
# parameters still win over it. The working directory must NOT default to the
# launcher folder: dsh's sandbox stamps a Low integrity label on its workspace,
# and Explorer then refuses to load the shortcut icon stored there.
$configFile = Join-Path $PSScriptRoot 'dsh-launcher.json'
if (Test-Path -LiteralPath $configFile) {
    try {
        $cfg = Get-Content -LiteralPath $configFile -Raw -Encoding UTF8 | ConvertFrom-Json
        if (-not $PSBoundParameters.ContainsKey('Port') -and $cfg.port) { $Port = [int]$cfg.port }
        if (-not $PSBoundParameters.ContainsKey('WorkDir') -and $cfg.workDir) { $WorkDir = [string]$cfg.workDir }
        if (-not $PSBoundParameters.ContainsKey('AppWindow') -and $cfg.appWindow) { $AppWindow = [switch]$true }
    } catch { }
}
if ([string]::IsNullOrWhiteSpace($WorkDir)) { $WorkDir = Join-Path $env:USERPROFILE 'dsh-workspace' }

$runDir    = Join-Path $PSScriptRoot '.run'
$outLog    = Join-Path $runDir 'server.log'
$errLog    = Join-Path $runDir 'server.err'
$stateFile = Join-Path $runDir 'state.json'

# --- launch progress window -------------------------------------------------
# The local animation runs on a dedicated STA Dispatcher while this script
# polls readiness. A separate footer reports the real startup stage and time;
# the movie is decorative and never delays a ready service.
function Initialize-ProgressWindow {
    Initialize-DshWindow
}

function Show-ProgressWindow {
    param([string]$Stage)
    Initialize-ProgressWindow
    $video = Join-Path $PSScriptRoot 'dsh-startup-loop.mp4'
    $poster = Join-Path $PSScriptRoot 'dsh-startup-poster.png'
    if (-not [DshProgress]::Show('DeepSeek Harness', $Stage, $video, $poster)) {
        throw 'The progress window failed to appear.'
    }
}
# --- failure reporting ------------------------------------------------------
function Show-Failure {
    param([string]$Message)
    try {
        Add-Type -AssemblyName System.Windows.Forms
        [void][System.Windows.Forms.MessageBox]::Show(
            $Message, 'DeepSeek Harness',
            [System.Windows.Forms.MessageBoxButtons]::OK,
            [System.Windows.Forms.MessageBoxIcon]::Error)
    } catch {
        try { (New-Object -ComObject WScript.Shell).Popup($Message, 0, 'DeepSeek Harness', 16) } catch { }
    }
}

# Read a file the server still holds open.
function Read-SharedText {
    param([string]$Path, [int]$TailChars = 0)
    if (-not (Test-Path -LiteralPath $Path)) { return '' }
    $text = ''
    try {
        $share = [System.IO.FileShare]::ReadWrite -bor [System.IO.FileShare]::Delete
        $fs = New-Object System.IO.FileStream($Path, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, $share)
        try {
            $sr = New-Object System.IO.StreamReader($fs)
            try { $text = $sr.ReadToEnd() } finally { $sr.Dispose() }
        } finally { $fs.Dispose() }
    } catch { return '' }
    if ($TailChars -gt 0 -and $text.Length -gt $TailChars) { return $text.Substring($text.Length - $TailChars) }
    return $text
}

# --- native window handling -------------------------------------------------
# DshFg is loaded with DshDpi before WPF; its browser behavior is unchanged.
function Get-EdgeWindowHandles {
    $edgePids = @(Get-Process -Name msedge -ErrorAction SilentlyContinue | ForEach-Object { $_.Id })
    if ($edgePids.Count -eq 0) { return @() }
    return @([DshFg]::WindowsOf([int[]]$edgePids))
}

function Resolve-Edge {
    $candidates = @(
        (Join-Path ${env:ProgramFiles(x86)} 'Microsoft\Edge\Application\msedge.exe'),
        (Join-Path $env:ProgramFiles 'Microsoft\Edge\Application\msedge.exe'),
        (Join-Path $env:LOCALAPPDATA 'Microsoft\Edge\Application\msedge.exe')
    )
    foreach ($c in $candidates) { if ($c -and (Test-Path -LiteralPath $c)) { return $c } }
    $key = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\App Paths\msedge.exe'
    try {
        $p = (Get-ItemProperty -Path $key -ErrorAction Stop).'(default)'
        if ($p -and (Test-Path -LiteralPath $p)) { return $p }
    } catch { }
    return $null
}

# Open the UI and make sure the user actually sees it.
function Open-Ui {
    param([string]$Url)
    $before = @{}
    foreach ($h in (Get-EdgeWindowHandles)) { $before[$h] = $true }

    $edge = Resolve-Edge
    if ($null -eq $edge) {
        Start-Process $Url          # no Edge installed: fall back to the default browser
        return
    }
    if ($AppWindow) { $edgeArgs = @("--app=$Url") } else { $edgeArgs = @('--new-window', $Url) }
    Start-Process -FilePath $edge -ArgumentList $edgeArgs

    # Wait for the window Edge is about to create, then take the foreground.
    $deadline = (Get-Date).AddSeconds(20)
    while ((Get-Date) -lt $deadline) {
        Start-Sleep -Milliseconds 200
        foreach ($h in (Get-EdgeWindowHandles)) {
            if (-not $before.ContainsKey($h)) { [DshFg]::Raise($h); return }
        }
    }
    # No new top-level window appeared (Edge reused one). Raise what it has.
    $any = @(Get-EdgeWindowHandles)
    if ($any.Count -gt 0) { [DshFg]::Raise($any[0]) }
}

function Test-PortListening {
    param([int]$PortNumber, [int]$TimeoutMs = 500)
    $client = New-Object System.Net.Sockets.TcpClient
    try {
        $iar = $client.BeginConnect('127.0.0.1', $PortNumber, $null, $null)
        if (-not $iar.AsyncWaitHandle.WaitOne($TimeoutMs)) { return $false }
        $client.EndConnect($iar)
        return $true
    } catch {
        return $false
    } finally {
        try { $client.Close() } catch { }
    }
}

function Get-PortOwnerPid {
    param([int]$PortNumber)
    try {
        $c = Get-NetTCPConnection -LocalPort $PortNumber -State Listen -ErrorAction Stop | Select-Object -First 1
        if ($null -ne $c) { return [int]$c.OwningProcess }
    } catch { }
    return 0
}

try {
    # --- launch progress window ---------------------------------------------
    Show-ProgressWindow -Stage '正在启动…'

    if ($Preview) {
        $previewMs = [Math]::Max(1000, $PreviewSeconds * 1000)
        $previewStages = @(@(10, '正在检查本地启动配置…'), @(38, '正在准备 DeepSeek Harness…'), @(68, '正在等待服务就绪…'), @(91, '正在打开浏览器…'))
        $each = [Math]::Max(1, [int]($previewMs / $previewStages.Count))
        foreach ($item in $previewStages) {
            [DshProgress]::SetStage($item[0], $item[1])
            Start-Sleep -Milliseconds $each
        }
        [DshProgress]::SetStage(100, '预览完成')
        Start-Sleep -Milliseconds 500
        [DshProgress]::Close()
        exit 0
    }

    if (-not (Test-Path -LiteralPath $WorkDir)) { New-Item -ItemType Directory -Path $WorkDir -Force | Out-Null }

    if (-not (Test-Path -LiteralPath $runDir)) { New-Item -ItemType Directory -Path $runDir -Force | Out-Null }

    # --- Case 1: a harness is already serving --------------------------------
    [DshProgress]::SetStage(5, '正在检查是否已有实例运行…')
    if (Test-PortListening -PortNumber $Port) {
        $ownerPid = Get-PortOwnerPid -PortNumber $Port
        $cachedUrl = ''
        if (Test-Path -LiteralPath $stateFile) {
            try {
                $state = Get-Content -LiteralPath $stateFile -Raw | ConvertFrom-Json
                if ($state.port -eq $Port -and $ownerPid -ne 0 -and [int]$state.pid -eq $ownerPid) {
                    $cachedUrl = [string]$state.url
                }
            } catch { }
        }
        if ([string]::IsNullOrWhiteSpace($cachedUrl)) {
            # Someone else owns the port. Edge may still hold a valid cookie;
            # if it does not, it shows 401, which is the honest state of things.
            $cachedUrl = "http://127.0.0.1:$Port/"
        }
        [DshProgress]::SetStage(90, '已在运行，正在打开浏览器…')
        Open-Ui -Url $cachedUrl
        [DshProgress]::SetStage(100, '完成')
        [DshProgress]::Close()
        exit 0
    }

    # --- Case 2: cold boot ----------------------------------------------------
    $nodeExe = $null
    $nodeCmd = Get-Command node.exe -ErrorAction SilentlyContinue
    if ($null -ne $nodeCmd) { $nodeExe = $nodeCmd.Source }
    if ($null -eq $nodeExe) {
        foreach ($c in @((Join-Path $env:ProgramFiles 'nodejs\node.exe'), (Join-Path ${env:ProgramFiles(x86)} 'nodejs\node.exe'))) {
            if (Test-Path -LiteralPath $c) { $nodeExe = $c; break }
        }
    }
    $binJs = Join-Path $env:APPDATA 'npm\node_modules\@deepseek-ai\dsh\lib\bin.js'

    Remove-Item -LiteralPath $outLog, $errLog -Force -ErrorAction SilentlyContinue

    if ($null -ne $nodeExe -and (Test-Path -LiteralPath $binJs)) {
        $file = $nodeExe
        $argv = @($binJs, 'web', '--port', "$Port", '--no-open')
    } else {
        # No direct node/bin.js: go through dsh.cmd, still windowless.
        $file = 'cmd.exe'
        $argv = @('/c', 'dsh', 'web', '--port', "$Port", '--no-open')
    }

    [DshProgress]::SetStage(30, '正在启动服务…')
    $proc = Start-Process -FilePath $file -ArgumentList $argv `
        -WorkingDirectory $WorkDir -WindowStyle Hidden -PassThru `
        -RedirectStandardOutput $outLog -RedirectStandardError $errLog

    # Wait for dsh's own token URL line, not merely for the bind: the URL is
    # printed from announceReady, after the plugin loader settles.
    $pattern = "http://127\.0\.0\.1:$Port/\?token=[A-Za-z0-9_\-]+"
    $url = ''
    $deadline = (Get-Date).AddMilliseconds($WaitMs)
    [DshProgress]::SetStage(45, '等待服务就绪…')
    while ((Get-Date) -lt $deadline) {
        $m = [regex]::Match((Read-SharedText -Path $outLog), $pattern)
        if ($m.Success) { $url = $m.Value; break }
        if ($proc.HasExited) { break }
        # The window loops its local animation and updates the elapsed clock, so it reads as
        # alive during a wait that can last 180s; the bar itself only moves on
        # stage transitions (never on a timer).
        Start-Sleep -Milliseconds 200
    }

    if ([string]::IsNullOrWhiteSpace($url)) {
        $tail = (Read-SharedText -Path $outLog -TailChars 1200).Trim()
        $tailErr = (Read-SharedText -Path $errLog -TailChars 1200).Trim()
        $why = "The harness did not report a ready URL within $([int]($WaitMs / 1000))s; the service may still be initializing in the background."
        if ($proc.HasExited) { $why = "The harness process exited with code $($proc.ExitCode)." }
        [DshProgress]::Close()
        Show-Failure ($why + "`r`n`r`nLogs: $runDir`r`n`r`n--- server.log ---`r`n$tail`r`n`r`n--- server.err ---`r`n$tailErr")
        exit 1
    }

    @{ pid = $proc.Id; port = $Port; url = $url; started = (Get-Date).ToString('o') } |
        ConvertTo-Json | Set-Content -LiteralPath $stateFile -Encoding UTF8

    [DshProgress]::SetStage(90, '正在打开浏览器…')
    Open-Ui -Url $url
    [DshProgress]::SetStage(100, '完成')
    [DshProgress]::Close()
    exit 0
} catch {
    if ('DshProgress' -as [type]) { [DshProgress]::Close() }
    Show-Failure ("The launcher failed before the harness could start.`r`n`r`n" + $_.Exception.Message + "`r`n`r`n" + $_.ScriptStackTrace)
    exit 1
}
