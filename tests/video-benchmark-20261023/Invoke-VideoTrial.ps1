param(
    [Parameter(Mandatory=$true)][string]$VideoPath,
    [Parameter(Mandatory=$true)][string]$RunName,
    [string]$OutputDirectory = $PSScriptRoot,
    [switch]$CaptureScreenshot
)

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase, System.Drawing
Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;
public static class VideoTrialNative {
  [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; }
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr hwnd, out RECT rect);
}
"@
$video = (Resolve-Path -LiteralPath $VideoPath).Path
New-Item -ItemType Directory -Path $OutputDirectory -Force | Out-Null
$samplesPath = Join-Path $OutputDirectory "$RunName-samples.csv"
$resultPath = Join-Path $OutputDirectory "$RunName-result.json"
$screenshotPath = Join-Path $OutputDirectory "$RunName-playing.png"

$script:rows = [System.Collections.Generic.List[object]]::new()
$script:opened = $false
$script:ended = $false
$script:failed = $null
$script:openedAt = $null
$script:endedAt = $null
$script:naturalWidth = 0.0
$script:naturalHeight = 0.0
$script:contentWidthDip = 0.0
$script:contentHeightDip = 0.0
$script:dpiScaleX = 1.0
$script:dpiScaleY = 1.0
$script:positionLog = [System.Collections.Generic.List[object]]::new()
$script:startUtc = [DateTime]::UtcNow
$script:timerStart = [Diagnostics.Stopwatch]::StartNew()
$script:lastSampleElapsed = 0.0

$window = [Windows.Window]::new()
$window.Title = "Video performance trial: $RunName"
$window.Width = 760
$window.Height = 360
$window.ResizeMode = 'NoResize'
$window.WindowStartupLocation = 'CenterScreen'
$window.Background = [Windows.Media.Brushes]::Black
$window.ShowInTaskbar = $true
$window.Topmost = [bool]$CaptureScreenshot
$media = [Windows.Controls.MediaElement]::new()
$media.LoadedBehavior = [Windows.Controls.MediaState]::Manual
$media.UnloadedBehavior = [Windows.Controls.MediaState]::Stop
$media.Stretch = [Windows.Media.Stretch]::Uniform
$media.Volume = 0.0
$media.ScrubbingEnabled = $true
$window.Content = $media

$media.add_MediaOpened({
    $script:opened = $true
    $script:openedAt = [DateTime]::UtcNow
    $script:naturalWidth = [double]$media.NaturalVideoWidth
    $script:naturalHeight = [double]$media.NaturalVideoHeight
    $media.Play()
})
$media.add_MediaEnded({ $script:ended = $true; $script:endedAt = [DateTime]::UtcNow; $window.Dispatcher.Invoke([action]{ $window.Close() }) })
$media.add_MediaFailed({ param($s,$e) $script:failed = $e.ErrorException.ToString(); $window.Dispatcher.Invoke([action]{ $window.Close() }) })
$window.add_Loaded({ $media.Source = [Uri]::new($video); $media.Play() })

$timer = [Windows.Threading.DispatcherTimer]::new()
$timer.Interval = [TimeSpan]::FromSeconds(1)
$timer.add_Tick({
    $sampleElapsed = $script:timerStart.Elapsed.TotalSeconds
    $position = $null
    if ($script:opened) { try { $position = [Math]::Round($media.Position.TotalSeconds,3) } catch {} }
    $script:rows.Add([pscustomobject]@{
        elapsed_seconds=[Math]::Round($sampleElapsed,2)
        phase=if($script:opened){'playing'}else{'startup'}
        media_position_seconds=$position
    })
    if ($position -ne $null) { $script:positionLog.Add([pscustomobject]@{elapsed_seconds=[Math]::Round($script:timerStart.Elapsed.TotalSeconds,2);media_position_seconds=$position}) }
    if ($CaptureScreenshot -and $script:opened -and -not (Test-Path -LiteralPath $screenshotPath) -and $script:timerStart.Elapsed.TotalSeconds -ge 3) {
        try {
            $handle = (New-Object Windows.Interop.WindowInteropHelper($window)).Handle
            $rect = New-Object VideoTrialNative+RECT
            [void][VideoTrialNative]::GetWindowRect($handle,[ref]$rect)
            $bmp = [Drawing.Bitmap]::new($rect.Right-$rect.Left,$rect.Bottom-$rect.Top)
            $g = [Drawing.Graphics]::FromImage($bmp)
            $g.CopyFromScreen($rect.Left,$rect.Top,0,0,$bmp.Size)
            $bmp.Save($screenshotPath,[Drawing.Imaging.ImageFormat]::Png)
            $g.Dispose();$bmp.Dispose()
        } catch { $script:screenshotError = $_.Exception.Message }
    }
})
$window.add_ContentRendered({
    $script:contentWidthDip = $media.ActualWidth
    $script:contentHeightDip = $media.ActualHeight
    try { $dpi = [Windows.Media.VisualTreeHelper]::GetDpi($window); $script:dpiScaleX=$dpi.DpiScaleX; $script:dpiScaleY=$dpi.DpiScaleY } catch {}
    if ($CaptureScreenshot) { [void]$window.Activate() }
    $timer.Start()
})
$window.add_Closed({ $timer.Stop() })
[void]$window.ShowDialog()
$timer.Stop()
$script:rows | Export-Csv -LiteralPath $samplesPath -NoTypeInformation -Encoding UTF8
$summary = [pscustomobject]@{
    run_name=$RunName; video_path=$video; video_bytes=(Get-Item -LiteralPath $video).Length
    process_id=$PID; started_utc=$script:startUtc.ToString('o'); ended_utc=[DateTime]::UtcNow.ToString('o')
    media_opened=$script:opened; media_ended=$script:ended; media_failed=$script:failed
    natural_video_width=$script:naturalWidth; natural_video_height=$script:naturalHeight
    actual_content_width_dip=[Math]::Round($script:contentWidthDip,1); actual_content_height_dip=[Math]::Round($script:contentHeightDip,1)
    actual_content_width_physical=[Math]::Round($script:contentWidthDip*$script:dpiScaleX,0); actual_content_height_physical=[Math]::Round($script:contentHeightDip*$script:dpiScaleY,0)
    opened_utc=if($script:openedAt){$script:openedAt.ToString('o')}else{$null}
    ended_utc_media=if($script:endedAt){$script:endedAt.ToString('o')}else{$null}
    playback_seconds=if($script:openedAt -and $script:endedAt){[Math]::Round(($script:endedAt-$script:openedAt).TotalSeconds,3)}else{$null}
    sample_count=$script:rows.Count; samples_csv=$samplesPath
    screenshot=if(Test-Path -LiteralPath $screenshotPath){$screenshotPath}else{$null}
    screenshot_error=$script:screenshotError; media_positions=$script:positionLog
}
$summary | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $resultPath -Encoding UTF8
$summary | ConvertTo-Json -Depth 6
if (-not $script:opened -or $script:failed) { exit 2 }
