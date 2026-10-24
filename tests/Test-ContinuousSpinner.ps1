param([string]$SourcePath=(Join-Path $PSScriptRoot '..\launcher\start-dsh.ps1'),[string]$OutputDir=(Join-Path $PSScriptRoot '..\output\validation'))
$ErrorActionPreference='Stop'
$assetDir=Split-Path -Parent (Resolve-Path -LiteralPath $SourcePath).Path
New-Item -ItemType Directory -Path $OutputDir -Force | Out-Null
. (Join-Path $assetDir 'Initialize-UiRuntime.ps1')
Initialize-DshNative; Initialize-DshWindow
Add-Type -ReferencedAssemblies @([Windows.Window].Assembly.Location,[Windows.Media.MediaPlayer].Assembly.Location,[Windows.Threading.Dispatcher].Assembly.Location,[System.Xaml.XamlReader].Assembly.Location,'System.dll') -TypeDefinition @'
using System;
using System.Reflection;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Threading;
public static class SpinnerProbe {
 public static double[] Read(Type api) {
  const BindingFlags hidden=BindingFlags.NonPublic|BindingFlags.Instance;
  object session=api.GetField("current",BindingFlags.NonPublic|BindingFlags.Static).GetValue(null);
  object window=session.GetType().GetField("window",hidden).GetValue(session);
  Dispatcher dispatcher=((DispatcherObject)window).Dispatcher;
  return (double[])dispatcher.Invoke(new Func<double[]>(delegate {
   Type type=window.GetType();
   RotateTransform rotation=(RotateTransform)type.GetField("loadingRotation",hidden).GetValue(window);
   Border fill=(Border)type.GetField("fill",hidden).GetValue(window);
   LinearGradientBrush gradient=fill.Background as LinearGradientBrush;
   return new double[]{rotation.Angle,gradient==null?0:gradient.GradientStops.Count};
  }));
 }
}
'@
$samples=@(); $seams=@(); $watch=[Diagnostics.Stopwatch]::StartNew()
try {
    if(-not [DshProgress]::Show('DeepSeek Harness','Waiting for service',(Join-Path $assetDir 'dsh-startup-loop.mp4'),(Join-Path $assetDir 'dsh-startup-poster.png'))){throw 'Show failed'}
    [DshProgress]::SetStage(45,'Waiting for service')
    $previous=$null; $previousLoops=0
    while($seams.Count -lt 2){
        if($watch.Elapsed.TotalSeconds -gt 55){throw 'Playback did not complete two loops'}
        $probe=[SpinnerProbe]::Read([DshProgress]); $now=$watch.Elapsed.TotalSeconds
        $loops=[DshProgress]::LoopCount
        if($probe[1] -ne 3){throw 'Progress gradient is missing'}
        if($previous -and $loops -gt $previousLoops){
            $expected=300*($now-$previous.Time)
            $phaseError=($probe[0]-$previous.Angle-$expected)%360
            if($phaseError -gt 180){$phaseError-=360}; if($phaseError -lt -180){$phaseError+=360}
            $seams += [pscustomobject]@{Loop=$loops;BeforeAngle=$previous.Angle;AfterAngle=$probe[0];PhaseErrorDegrees=$phaseError}
            if([Math]::Abs($phaseError) -gt 65){throw "Spinner phase discontinuity: $phaseError degrees"}
        }
        $previous=[pscustomobject]@{Time=$now;Angle=$probe[0]}; $previousLoops=$loops
        if($samples.Count -lt 10){$samples+=$probe[0]}
        Start-Sleep -Milliseconds 80
    }
    if(($samples|Measure-Object -Maximum -Minimum).Maximum-($samples|Measure-Object -Maximum -Minimum).Minimum -lt 30){throw 'Spinner did not rotate'}
    if([DshProgress]::MediaFailed -or [DshProgress]::IsFallback){throw 'Movie playback failed'}
    [pscustomobject]@{Pass=$true;SystemClientAreaAnimation=[Windows.SystemParameters]::ClientAreaAnimation;
        ReducedUiMotion=[DshProgress]::ReducedMotion;GradientStops=3;MediaLoops=[DshProgress]::LoopCount;
        SpinnerPhaseAtVideoLoops=$seams;InitialAngleSamples=$samples}|ConvertTo-Json -Depth 5|
        Tee-Object -FilePath (Join-Path $OutputDir 'continuous-spinner-result.json')
} finally {[DshProgress]::Close()}
