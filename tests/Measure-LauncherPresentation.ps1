param([ValidateSet('static','video','reduced','cold')][string]$Case,
    [string]$AssetDir=(Join-Path $PSScriptRoot '..\launcher'),
    [string]$OutputDir=(Join-Path $PSScriptRoot '..\output\validation\performance'),[int]$Seconds=25)
$ErrorActionPreference='Stop'
$AssetDir=(Resolve-Path -LiteralPath $AssetDir).Path
if($Case -eq 'cold' -and $AssetDir -eq (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..\launcher')).Path){
    throw 'Cold-start benchmarks require an isolated copy of launcher assets; do not use the active launcher folder.'
}
New-Item -ItemType Directory -Path $OutputDir -Force|Out-Null
$OutputDir=(Resolve-Path -LiteralPath $OutputDir).Path
Add-Type -TypeDefinition @'
using System; using System.Runtime.InteropServices;
public static class PresentationProbe {
 private delegate bool EnumProc(IntPtr h,IntPtr l);
 [DllImport("user32.dll")] static extern bool EnumWindows(EnumProc p,IntPtr l);
 [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr h);
 [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h,out uint pid);
 [DllImport("user32.dll")] static extern int GetWindowTextLength(IntPtr h);
 public static bool Visible(int own) {bool yes=false;EnumWindows(delegate(IntPtr h,IntPtr l){uint pid;GetWindowThreadProcessId(h,out pid);
  if(pid==(uint)own && IsWindowVisible(h) && GetWindowTextLength(h)>0){yes=true;return false;}return true;},IntPtr.Zero);return yes;}
}
'@
$port=0
if($Case -eq 'cold'){
    $listener=[Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback,0);$listener.Start();$port=$listener.LocalEndpoint.Port;$listener.Stop()
}
$worker=Join-Path $PSScriptRoot 'PresentationWorker.ps1'
$resultPath=Join-Path $OutputDir ($Case+'-events.json')
$args='-NoProfile -ExecutionPolicy Bypass -STA -File "{0}" -Case {1} -AssetDir "{2}" -ResultPath "{3}" -Seconds {4} -Port {5}' -f $worker,$Case,$AssetDir,$resultPath,$Seconds,$port
$child=Start-Process -FilePath "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe" -ArgumentList $args -WindowStyle Hidden -PassThru -RedirectStandardError (Join-Path $OutputDir ($Case+'-stderr.txt')) -RedirectStandardOutput (Join-Path $OutputDir ($Case+'-stdout.txt'))
$null=$child.Handle
$watch=[Diagnostics.Stopwatch]::StartNew();$rows=[Collections.Generic.List[object]]::new();$visibleAt=$null;$lastVisible=0.0
while(-not $child.HasExited){
    $child.Refresh();$now=$watch.Elapsed.TotalSeconds;$visible=[PresentationProbe]::Visible($child.Id)
    if($visible){$lastVisible=$now;if($null -eq $visibleAt){$visibleAt=([DateTime]::UtcNow-$child.StartTime.ToUniversalTime()).TotalMilliseconds}}
    try{$rows.Add([pscustomobject]@{Seconds=$now;CPUSeconds=$child.TotalProcessorTime.TotalSeconds;WS=$child.WorkingSet64;Private=$child.PrivateMemorySize64;Visible=$visible})}catch{}
    if($now -gt 150){$child.Kill();throw 'Presentation benchmark timed out'}
    Start-Sleep -Milliseconds 100
}
$child.WaitForExit();$child.Refresh()
$rows|Export-Csv -LiteralPath (Join-Path $OutputDir ($Case+'-samples.csv')) -NoTypeInformation -Encoding UTF8
$events=if(Test-Path -LiteralPath $resultPath){Get-Content -LiteralPath $resultPath -Raw|ConvertFrom-Json}else{$null}
$cpu=0.0;$wall=0.0
for($i=1;$i -lt $rows.Count;$i++){
    $a=$rows[$i-1];$b=$rows[$i]
    if($a.Visible -and $b.Visible -and $a.Seconds -ge ($visibleAt/1000+2) -and $b.Seconds -le ($lastVisible-2)){
        $cpu+=$b.CPUSeconds-$a.CPUSeconds;$wall+=$b.Seconds-$a.Seconds
    }
}
$summary=[pscustomobject]@{Case=$Case;ExitCode=$child.ExitCode;ActualProcessToVisibleMs=$visibleAt;SteadyCPUPercent=if($wall -gt 0){100*$cpu/$wall/[Environment]::ProcessorCount}else{$null};
    SteadySampleSeconds=$wall;PeakWorkingSetMiB=(($rows|Measure-Object WS -Maximum).Maximum/1MB);PeakPrivateMiB=(($rows|Measure-Object Private -Maximum).Maximum/1MB);
    FullLifecycleCPUSeconds=$child.TotalProcessorTime.TotalSeconds;LifecycleSeconds=($child.ExitTime-$child.StartTime).TotalSeconds;Events=$events}
$summary|ConvertTo-Json -Depth 7|Set-Content -LiteralPath (Join-Path $OutputDir ($Case+'-summary.json')) -Encoding UTF8
$summary|ConvertTo-Json -Depth 7
if($Case -eq 'cold'){
    $owned=@(Get-CimInstance Win32_Process -Filter "ParentProcessId=$($child.Id)"|Where-Object{$_.CommandLine -match ('--port\s+'+$port+'(?:\s|$)')})
    foreach($process in $owned){Stop-Process -Id $process.ProcessId -ErrorAction SilentlyContinue}
}
if($child.ExitCode -ne 0){throw "Presentation worker failed: see $Case-stderr.txt"}
