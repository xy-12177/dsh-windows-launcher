param(
    [ValidateSet('Compile','Capture','PreviewIsolation','VideoLoop','Fallback','Lifecycle','Sample')]
    [string]$Mode='Compile',
    [string]$SourcePath=(Join-Path $PSScriptRoot '..\launcher\start-dsh.ps1'),
    [string]$OutputDir=(Join-Path $PSScriptRoot '..\output\validation'),
    [int]$DurationSeconds=50,
    [ValidateSet('1','1.25','1.5','2')][string]$Scale,
    [ValidateSet('System','On','Off')][string]$ReducedMotion='System',
    [switch]$Win10Fallback
)
$ErrorActionPreference='Stop'
$assetDir=Split-Path -Parent (Resolve-Path -LiteralPath $SourcePath).Path
$video=Join-Path $assetDir 'dsh-startup-loop.mp4'
$poster=Join-Path $assetDir 'dsh-startup-poster.png'
New-Item -ItemType Directory -Path $OutputDir -Force | Out-Null
if($Scale){$env:DSH_LAUNCHER_TEST_SCALE=$Scale}
if($ReducedMotion -ne 'System'){$env:DSH_LAUNCHER_TEST_REDUCED_MOTION=if($ReducedMotion -eq 'On'){'1'}else{'0'}}
if($Win10Fallback){$env:DSH_LAUNCHER_TEST_WIN10='1'}
. (Join-Path $assetDir 'Initialize-UiRuntime.ps1')
Initialize-DshNative
Initialize-DshWindow
if ($Mode -in @('Capture','VideoLoop')) {
    $references = @([Windows.Window].Assembly.Location,[Windows.Media.MediaPlayer].Assembly.Location,
        [Windows.Threading.Dispatcher].Assembly.Location,[System.Xaml.XamlReader].Assembly.Location,'System.dll')
    Add-Type -ReferencedAssemblies $references -TypeDefinition @"
using System;
using System.IO;
using System.Reflection;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Media.Imaging;

public static class SceneProbe {
    public static void Check(Type api, string stage, int percent, string output) {
        const BindingFlags internalField = BindingFlags.Instance | BindingFlags.NonPublic;
        object session = api.GetField("current", BindingFlags.Static | BindingFlags.NonPublic).GetValue(null);
        Window window = (Window)session.GetType().GetField("window", internalField).GetValue(session);
        window.Dispatcher.Invoke(new Action(delegate {
            window.UpdateLayout();
            Type type = window.GetType();
            Border fill = (Border)type.GetField("fill", internalField).GetValue(window);
            TextBlock label = (TextBlock)type.GetField("stageText", internalField).GetValue(window);
            TextBlock number = (TextBlock)type.GetField("percentText", internalField).GetValue(window);
            double width = ((FrameworkElement)fill.Parent).ActualWidth;
            if (width <= 0 || Math.Abs(fill.ActualWidth - width * percent / 100.0) > 1.1 ||
                label.Text != stage || number.Text != percent + "%" || label.ActualWidth < 250)
                throw new InvalidOperationException("Stage and progress overlay do not match the launcher.");
            if (String.IsNullOrEmpty(output)) {
                TextBlock elapsed = (TextBlock)type.GetField("elapsedText", internalField).GetValue(window);
                if (!elapsed.IsVisible || String.IsNullOrWhiteSpace(elapsed.Text))
                    throw new InvalidOperationException("Elapsed time disappeared after a video loop.");
                return;
            }
            // Render only our own WPF tree. MediaElement can be black in software
            // captures, so use the matching poster for a deterministic first frame.
            FrameworkElement view = (FrameworkElement)window.Content;
            MediaElement movie = (MediaElement)type.GetField("media", internalField).GetValue(window);
            if (movie != null) movie.Visibility = Visibility.Hidden;
            window.UpdateLayout();
            Matrix dpi = PresentationSource.FromVisual(view).CompositionTarget.TransformToDevice;
            RenderTargetBitmap frame = new RenderTargetBitmap(
                (int)Math.Round(view.ActualWidth * dpi.M11), (int)Math.Round(view.ActualHeight * dpi.M22),
                96 * dpi.M11, 96 * dpi.M22, PixelFormats.Pbgra32);
            frame.Render(view);
            PngBitmapEncoder png = new PngBitmapEncoder();
            png.Frames.Add(BitmapFrame.Create(frame));
            using (Stream stream = File.Create(output)) png.Save(stream);
        }));
    }
}
"@
}
Add-Type -TypeDefinition @'
using System;
using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Threading;
public static class VideoTestNative {
 [DllImport("user32.dll")] public static extern bool IsWindow(IntPtr h);
 [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
 [DllImport("user32.dll")] private static extern bool PostMessage(IntPtr h,uint m,IntPtr w,IntPtr l);
 [DllImport("user32.dll")] private static extern bool EnumWindows(EnumProc proc,IntPtr arg);
 [DllImport("user32.dll")] private static extern uint GetWindowThreadProcessId(IntPtr h,out uint pid);
 private delegate bool EnumProc(IntPtr h,IntPtr arg);
 public static void CloseWindow(IntPtr h) { PostMessage(h,0x0010,IntPtr.Zero,IntPtr.Zero); }
 public static int VisibleCount() {
  int count=0; uint own=(uint)Process.GetCurrentProcess().Id;
  EnumWindows(delegate(IntPtr h,IntPtr arg) { uint pid; GetWindowThreadProcessId(h,out pid);
   if(pid==own && IsWindowVisible(h)) count++; return true; },IntPtr.Zero); return count;
 }
 public static bool[] ConcurrentShow(Type api,string video,string poster) {
  bool[] result=new bool[2]; Exception[] errors=new Exception[2];
  ManualResetEvent start=new ManualResetEvent(false); Thread[] threads=new Thread[2];
  for(int i=0;i<2;i++) { int slot=i; threads[i]=new Thread(delegate() {
   start.WaitOne(); try { result[slot]=(bool)api.GetMethod("Show").Invoke(null,
    new object[]{"DSH video validation","Concurrent startup",video,poster}); }
   catch(Exception e) { errors[slot]=e; }
  }); threads[i].IsBackground=true; threads[i].Start(); }
  start.Set(); foreach(Thread t in threads) if(!t.Join(12000)) throw new Exception("Concurrent Show timed out");
  start.Dispose(); foreach(Exception e in errors) if(e!=null) throw e; return result;
 }
}
'@
function Wait-Until {
    param([scriptblock]$Condition,[int]$Seconds=12,[string]$Label='condition')
    $watch=[Diagnostics.Stopwatch]::StartNew()
    while(-not (& $Condition)) {
        if($watch.Elapsed.TotalSeconds -gt $Seconds){throw "Timed out waiting for $Label"}
        Start-Sleep -Milliseconds 100
    }
}
function Assert-Visible {
    if(-not [DshProgress]::IsRunning -or -not [VideoTestNative]::IsWindowVisible([DshProgress]::WindowHandle)){
        throw 'The progress API did not publish a visible native window.'
    }
}
function Assert-Closed([IntPtr]$Handle) {
    Wait-Until { -not [VideoTestNative]::IsWindow($Handle) -and -not [DshProgress]::IsRunning } -Label 'window cleanup'
}
function Get-RunSnapshot {
    $dir=Join-Path $assetDir '.run'
    if(Test-Path -LiteralPath $dir){
        @(Get-ChildItem -LiteralPath $dir -File -Recurse | ForEach-Object {"$($_.FullName)|$($_.Length)|$($_.LastWriteTimeUtc.Ticks)"} | Sort-Object)
    }
}
try {
 switch($Mode) {
  'Compile' {
    if(-not (Test-Path -LiteralPath $video) -or -not (Test-Path -LiteralPath $poster)){throw 'Bundled video/poster missing.'}
    Write-Output 'PASS: video window compiles and bundled assets exist.'
  }
  'PreviewIsolation' {
    $before=@(Get-RunSnapshot)
    $isolatedWork=Join-Path $OutputDir ('must-not-create-'+[guid]::NewGuid().ToString('N'))
    $arguments='-NoProfile -ExecutionPolicy Bypass -STA -File "{0}" -Preview -PreviewSeconds 2 -WorkDir "{1}"' -f (Resolve-Path $SourcePath).Path,$isolatedWork
    $child=Start-Process -FilePath "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe" -ArgumentList $arguments -WindowStyle Hidden -PassThru
    if(-not $child.WaitForExit(25000)){$child.Kill();throw 'Actual launcher Preview did not exit.'}
    if($child.ExitCode -ne 0){throw "Actual launcher Preview exit code $($child.ExitCode)"}
    if(Test-Path -LiteralPath $isolatedWork){throw 'Preview created WorkDir.'}
    $after=@(Get-RunSnapshot)
    if(($before -join "`n") -ne ($after -join "`n")){throw 'Preview modified launcher/.run.'}
    Write-Output 'PASS: actual launcher Preview exits without creating WorkDir or modifying runtime files.'
  }
  'Fallback' {
    $bad=Join-Path $OutputDir 'corrupt-test-video.mp4'
    [IO.File]::WriteAllBytes($bad,[byte[]](1,2,3,4,5,6))
    foreach($case in @(@{Name='missing';Video=(Join-Path $OutputDir 'absent.mp4');Poster=$poster},
                       @{Name='corrupt';Video=$bad;Poster=$poster},
                       @{Name='both-missing';Video=(Join-Path $OutputDir 'absent.mp4');Poster=(Join-Path $OutputDir 'absent.png')})){
        if(-not [DshProgress]::Show('DSH video validation','Fallback startup',$case.Video,$case.Poster)){throw 'Fallback Show failed.'}
        Assert-Visible
        Wait-Until {[DshProgress]::IsFallback} -Label "$($case.Name) fallback"
        [DshProgress]::SetStage(64,'Fallback still reports the startup stage')
        Start-Sleep -Milliseconds 350
        if([DshProgress]::CurrentPercent -ne 64){throw 'Fallback lost stage updates.'}
        if($case.Name -eq 'corrupt' -and -not [DshProgress]::MediaFailed){throw 'Invalid media did not report MediaFailed.'}
        $handle=[DshProgress]::WindowHandle
        [DshProgress]::Close();Assert-Closed $handle
        Write-Output "PASS: $($case.Name) media keeps a visible status window and closes."
    }
  }
  'Lifecycle' {
    [DshProgress]::Close()
    for($i=0;$i -lt 3;$i++){
        if(-not [DshProgress]::Show('DSH video validation','Repeated startup',$video,$poster)){throw 'Repeated Show failed.'}
        Assert-Visible;$handle=[DshProgress]::WindowHandle
        [DshProgress]::Close();[DshProgress]::Close();Assert-Closed $handle
    }
    $result=[VideoTestNative]::ConcurrentShow([DshProgress],$video,$poster)
    if($result -contains $false){throw 'Concurrent Show did not reuse a ready session.'}
    Assert-Visible
    if([VideoTestNative]::VisibleCount() -ne 1){throw 'Concurrent Show created duplicate visible windows.'}
    $handle=[DshProgress]::WindowHandle
    [VideoTestNative]::CloseWindow($handle);Assert-Closed $handle;[DshProgress]::Close()
    Write-Output 'PASS: repeated Show/Close, concurrent Show, and native close release the window.'
  }
  default {
    if(-not [DshProgress]::Show('DSH video validation','正在等待服务就绪…',$video,$poster)){throw 'Video Show failed.'}
    Assert-Visible
    [DshProgress]::SetStage(45,'正在等待服务就绪…')
    if($env:DSH_LAUNCHER_TEST_PRESENTATION -ne 'static'){
        Wait-Until {[DshProgress]::MediaOpenCount -ge 1 -and [DshProgress]::CurrentPositionSeconds -gt 0.3} -Label 'actual media playback'
        if([DshProgress]::MediaFailed -or [DshProgress]::IsFallback){throw 'Bundled clip did not play.'}
    }
    if($Mode -eq 'Capture'){
        Start-Sleep -Milliseconds 250
        $name=if($Scale){'validation-video-preview-'+$Scale+'.png'}else{'validation-video-preview.png'}
        if($Win10Fallback){$name='validation-video-preview-win10.png'}
        [SceneProbe]::Check([DshProgress],'正在等待服务就绪…',45,[IO.Path]::GetFullPath((Join-Path $OutputDir $name)))
    } elseif($Mode -eq 'VideoLoop'){
        Wait-Until {[DshProgress]::LoopCount -ge 2} -Seconds ([Math]::Max(36,$DurationSeconds)) -Label 'two real MediaEnded loops'
        [SceneProbe]::Check([DshProgress],'正在等待服务就绪…',45,$null)
        [DshProgress]::SetStage(90,'正在打开浏览器…')
        Start-Sleep -Milliseconds 350
        [SceneProbe]::Check([DshProgress],'正在打开浏览器…',90,$null)
        Wait-Until { [DshProgress]::CurrentPositionSeconds -gt 0.5 -and [DshProgress]::CurrentPositionSeconds -lt 4 } -Label 'playback after second loop'
        if ([DshProgress]::MediaFailed -or [DshProgress]::IsFallback) {throw 'Playback stopped during a loop.'}
        Assert-Visible
        $snapshot=[DshProgress]::Snapshot()
        $snapshot|ConvertTo-Json|Set-Content -LiteralPath (Join-Path $OutputDir 'video-loop-result.json') -Encoding UTF8
        $snapshot|ConvertTo-Json -Compress
    } else {
        Start-Sleep -Seconds ([Math]::Max(1,$DurationSeconds))
    }
    $handle=[DshProgress]::WindowHandle
    [DshProgress]::Close();Assert-Closed $handle
    Write-Output "PASS: $Mode plays the bundled media and releases the window."
  }
 }
} finally {[DshProgress]::Close()}
