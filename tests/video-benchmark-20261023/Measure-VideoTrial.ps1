param(
    [Parameter(Mandatory=$true)][string]$VideoPath,
    [Parameter(Mandatory=$true)][string]$RunName,
    [string]$OutputDirectory,
    [switch]$CaptureScreenshot
)
$ErrorActionPreference='Stop'
if (-not $OutputDirectory) { $OutputDirectory=$PSScriptRoot }
$worker=Join-Path $PSScriptRoot 'Invoke-VideoTrial.ps1'
$samplePath=Join-Path $OutputDirectory "$RunName-lifecycle-samples.csv"
$resultPath=Join-Path $OutputDirectory "$RunName-lifecycle-result.json"
$cpuCounter=$null
try { $cpuCounter=[Diagnostics.PerformanceCounter]::new('Processor','% Processor Time','_Total'); [void]$cpuCounter.NextValue() } catch {}
$q='-NoProfile -ExecutionPolicy Bypass -STA -File "{0}" -VideoPath "{1}" -RunName "{2}" -OutputDirectory "{3}"{4}' -f $worker,$VideoPath,$RunName,$OutputDirectory, $(if($CaptureScreenshot){' -CaptureScreenshot'}else{''})
$startUtc=[DateTime]::UtcNow
$child=Start-Process -FilePath "$env:WINDIR\System32\WindowsPowerShell\v1.0\powershell.exe" -ArgumentList $q -PassThru -WindowStyle Hidden
$watch=[Diagnostics.Stopwatch]::StartNew()
$rows=[System.Collections.Generic.List[object]]::new()
$lastCpu=0.0;$lastTime=0.0;$gpuAvailable=$null
while (-not $child.HasExited) {
    Start-Sleep -Milliseconds 1000
    try {
        $child.Refresh();$elapsed=$watch.Elapsed.TotalSeconds;$cpu=$child.TotalProcessorTime.TotalSeconds
        $interval=[Math]::Max(0.001,$elapsed-$lastTime);$system=$null
        try {$system=[Math]::Round([double]$cpuCounter.NextValue(),2)}catch{}
        $gpu3d=$null;$gpuVideo=$null;$gpuTotal=$null;$gpuMemoryDedicated=$null;$gpuMemoryShared=$null
        try {
            $engine=Get-CimInstance -Namespace root/cimv2 -ClassName Win32_PerfFormattedData_GPUPerformanceCounters_GPUEngine -ErrorAction Stop | Where-Object {$_.Name -match "pid_$($child.Id)(?:_|$)"}
            $gpuAvailable=$true
            if ($engine) {
                $gpuTotal=0.0;$gpu3d=0.0;$gpuVideo=0.0
                foreach($e in $engine){$v=[double]$e.UtilizationPercentage;$gpuTotal+=$v;if($e.Name -match 'engtype_3D'){$gpu3d+=$v};if($e.Name -match 'engtype_VideoDecode'){$gpuVideo+=$v}}
            }
        } catch { $gpuAvailable=$false }
        try {
            $mem=Get-CimInstance -Namespace root/cimv2 -ClassName Win32_PerfFormattedData_GPUPerformanceCounters_GPUProcessMemory -ErrorAction Stop | Where-Object {$_.Name -match "pid_$($child.Id)(?:_|$)"}
            if($mem){$gpuMemoryDedicated=($mem|Measure-Object -Property DedicatedUsage -Sum).Sum;$gpuMemoryShared=($mem|Measure-Object -Property SharedUsage -Sum).Sum}
        }catch{}
        $rows.Add([pscustomobject]@{elapsed_seconds=[Math]::Round($elapsed,2);sample_interval_seconds=[Math]::Round($interval,3);process_cpu_seconds=[Math]::Round($cpu,3);process_cpu_delta_seconds=[Math]::Round(($cpu-$lastCpu),3);process_cpu_percent_one_core=[Math]::Round(100*($cpu-$lastCpu)/$interval,2);process_cpu_percent_total_machine=[Math]::Round(100*($cpu-$lastCpu)/$interval/[Environment]::ProcessorCount,2);working_set_bytes=$child.WorkingSet64;private_bytes=$child.PrivateMemorySize64;system_cpu_percent=$system;gpu_cim_available=$gpuAvailable;gpu_engine_sum_percent=$gpuTotal;gpu_3d_percent=$gpu3d;gpu_video_decode_percent=$gpuVideo;gpu_process_dedicated_bytes=$gpuMemoryDedicated;gpu_process_shared_bytes=$gpuMemoryShared})
        $lastCpu=$cpu;$lastTime=$elapsed
    } catch {}
}
$child.Refresh();$rows | Export-Csv -LiteralPath $samplePath -NoTypeInformation -Encoding UTF8
if ($cpuCounter) {$cpuCounter.Dispose()}
$result=[pscustomobject]@{run_name=$RunName;video_path=(Resolve-Path -LiteralPath $VideoPath).Path;process_id=$child.Id;process_exit_code=$child.ExitCode;started_utc=$startUtc.ToString('o');ended_utc=[DateTime]::UtcNow.ToString('o');full_lifecycle_cpu_seconds=[Math]::Round($child.TotalProcessorTime.TotalSeconds,3);peak_working_set_bytes=if($rows.Count){($rows|Measure-Object working_set_bytes -Maximum).Maximum}else{$null};peak_private_bytes=if($rows.Count){($rows|Measure-Object private_bytes -Maximum).Maximum}else{$null};peak_process_cpu_percent_total_machine=if($rows.Count){($rows|Measure-Object process_cpu_percent_total_machine -Maximum).Maximum}else{$null};samples_csv=$samplePath;worker_result_json=(Join-Path $OutputDirectory "$RunName-result.json");gpu_cim_available=$gpuAvailable;sample_count=$rows.Count}
$result|ConvertTo-Json -Depth 4|Set-Content -LiteralPath $resultPath -Encoding UTF8
$result|ConvertTo-Json -Depth 4
