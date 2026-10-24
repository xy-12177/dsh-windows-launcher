param([ValidateSet('static','video','reduced','cold')][string]$Case,[string]$AssetDir,[string]$ResultPath,[int]$Seconds=25,[int]$Port=0)
$ErrorActionPreference='Stop'
$env:DSH_LAUNCHER_TEST_REDUCED_MOTION=if($Case -eq 'reduced'){'1'}else{'0'}
$env:DSH_LAUNCHER_TEST_PRESENTATION=if($Case -eq 'static'){'static'}else{''}
$processStart=[Diagnostics.Process]::GetCurrentProcess().StartTime.ToUniversalTime()
$showAt=0.0;$snapshot=$null
try {
    if($Case -eq 'cold'){
        # Real dsh/port/readiness; intercept only the browser handoff in this
        # isolated fixture so the user's current browser/session is untouched.
        $source=Get-Content -LiteralPath (Join-Path $AssetDir 'start-dsh.ps1') -Raw
        $source=$source.Replace('$PSScriptRoot',("'"+$AssetDir.Replace("'","''")+"'"))
        $source=[regex]::Replace($source,'(?s)function Open-Ui \{.*?(?=\r?\nfunction Test-PortListening)',
            'function Open-Ui { param([string]$Url); [void](Invoke-WebRequest -UseBasicParsing -Uri $Url -TimeoutSec 10) }'+"`r`n")
        $source=[regex]::Replace($source,'(?s)function Show-Failure \{.*?(?=\r?\n# Read a file)',
            'function Show-Failure { param([string]$Message); throw $Message }'+"`r`n")
        $source=$source.Replace('exit 0','return').Replace('exit 1',"throw 'Isolated cold startup failed'")
        $source=$source.Replace("    Show-ProgressWindow -Stage '正在启动…'", "    `$global:DshMeasuredShowAt=([DateTime]::UtcNow-`$global:DshMeasuredProcessStart).TotalMilliseconds`r`n    Show-ProgressWindow -Stage '正在启动…'")
        $global:DshMeasuredProcessStart=$processStart
        & ([scriptblock]::Create($source)) -Port $Port -WorkDir (Join-Path $AssetDir 'work') -WaitMs 90000
        $showAt=$global:DshMeasuredShowAt
    } else {
        . (Join-Path $AssetDir 'Initialize-UiRuntime.ps1')
        Initialize-DshNative;Initialize-DshWindow
        $showAt=([DateTime]::UtcNow-$processStart).TotalMilliseconds
        if(-not [DshProgress]::Show('DeepSeek Harness','等待服务就绪…',(Join-Path $AssetDir 'dsh-startup-loop.mp4'),(Join-Path $AssetDir 'dsh-startup-poster.png'))){throw 'Show failed'}
        [DshProgress]::SetStage(45,'等待服务就绪…')
        Start-Sleep -Seconds $Seconds
        $snapshot=[DshProgress]::Snapshot()
        [DshProgress]::Close()
    }
    [pscustomobject]@{Case=$Case;ShowCallAtProcessMs=$showAt;ShowToVisibleMs=[DshProgress]::WindowVisibleMilliseconds;
        ProcessToVisibleEstimateMs=($showAt+[DshProgress]::WindowVisibleMilliseconds);
        MediaOpenFromShowMs=[DshProgress]::MediaOpenMilliseconds;FirstFrameEstimateFromShowMs=[DshProgress]::FirstFrameEstimateMilliseconds;
        ProcessToFirstFrameEstimateMs=if([DshProgress]::FirstFrameEstimateMilliseconds -ge 0){$showAt+[DshProgress]::FirstFrameEstimateMilliseconds}else{$null};
        ReducedMotion=[DshProgress]::ReducedMotion;Playback=$snapshot;StageConsistency=([DshProgress]::CurrentStage -eq '')
    }|ConvertTo-Json -Depth 5|Set-Content -LiteralPath $ResultPath -Encoding UTF8
} finally {if('DshProgress' -as [type]){[DshProgress]::Close()}}
