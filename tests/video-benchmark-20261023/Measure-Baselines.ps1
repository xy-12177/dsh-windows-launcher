param([ValidateSet('Idle','Static')][string]$Mode,[string]$RunName,[int]$Seconds=20,[string]$OutputDirectory=$PSScriptRoot)
$ErrorActionPreference='Stop'
$samplePath=Join-Path $OutputDirectory "$RunName-samples.csv"
$resultPath=Join-Path $OutputDirectory "$RunName-result.json"
$counter=$null;try{$counter=[Diagnostics.PerformanceCounter]::new('Processor','% Processor Time','_Total');[void]$counter.NextValue()}catch{}
$rows=[System.Collections.Generic.List[object]]::new();$child=$null;$startUtc=[DateTime]::UtcNow
if($Mode -eq 'Static'){
    $scriptPath=(Resolve-Path (Join-Path $PSScriptRoot '..\..\launcher\start-dsh.ps1')).Path
    $args='-NoProfile -ExecutionPolicy Bypass -File "{0}" -Preview -PreviewSeconds {1}' -f $scriptPath,$Seconds
    $child=Start-Process -FilePath "$env:WINDIR\System32\WindowsPowerShell\v1.0\powershell.exe" -ArgumentList $args -PassThru -WindowStyle Hidden
}
$watch=[Diagnostics.Stopwatch]::StartNew();$previous=0.0;$lastCpu=0.0
while(((-not $child) -and $watch.Elapsed.TotalSeconds -lt $Seconds) -or ($child -and -not $child.HasExited -and $watch.Elapsed.TotalSeconds -lt ($Seconds+30))){
    Start-Sleep -Milliseconds 1000
    $elapsed=$watch.Elapsed.TotalSeconds;$interval=[Math]::Max(.001,$elapsed-$previous);$system=$null
    try{$system=[Math]::Round([double]$counter.NextValue(),2)}catch{}
    $cpu=$null;$working=$null;$private=$null;$cpuDelta=$null
    if($child){try{$child.Refresh();$cpu=$child.TotalProcessorTime.TotalSeconds;$working=$child.WorkingSet64;$private=$child.PrivateMemorySize64;$cpuDelta=$cpu-$lastCpu;$lastCpu=$cpu}catch{}}
    $rows.Add([pscustomobject]@{elapsed_seconds=[Math]::Round($elapsed,2);sample_interval_seconds=[Math]::Round($interval,3);process_cpu_seconds=$cpu;process_cpu_delta_seconds=$cpuDelta;process_cpu_percent_one_core=if($null -ne $cpuDelta){[Math]::Round(100*$cpuDelta/$interval,2)}else{$null};process_cpu_percent_total_machine=if($null -ne $cpuDelta){[Math]::Round(100*$cpuDelta/$interval/[Environment]::ProcessorCount,2)}else{$null};working_set_bytes=$working;private_bytes=$private;system_cpu_percent=$system})
    $previous=$elapsed
}
$watch.Stop();if($counter){$counter.Dispose()};if($child -and -not $child.HasExited){[void]$child.WaitForExit(15000)};if($child){$child.Refresh()}
$rows|Export-Csv -LiteralPath $samplePath -NoTypeInformation -Encoding UTF8
$duration=if($child){try{($child.ExitTime-$child.StartTime).TotalSeconds}catch{$null}}else{$watch.Elapsed.TotalSeconds}
$result=[pscustomobject]@{run_name=$RunName;mode=$Mode;started_utc=$startUtc.ToString('o');ended_utc=[DateTime]::UtcNow.ToString('o');process_id=if($child){$child.Id}else{$null};process_exit_code=if($child -and $child.HasExited){$child.ExitCode}else{$null};process_lifecycle_seconds=if($duration -and $duration -gt 0){[Math]::Round($duration,3)}else{$null};full_lifecycle_cpu_seconds=if($child){[Math]::Round($child.TotalProcessorTime.TotalSeconds,3)}else{$null};peak_sampled_working_set_bytes=if($rows.Count){($rows|Measure-Object working_set_bytes -Maximum).Maximum}else{$null};peak_sampled_private_bytes=if($rows.Count){($rows|Measure-Object private_bytes -Maximum).Maximum}else{$null};samples_csv=$samplePath;sample_count=$rows.Count}
$result|ConvertTo-Json -Depth 3|Set-Content -LiteralPath $resultPath -Encoding UTF8
$result|ConvertTo-Json -Depth 3
