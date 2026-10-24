param(
    [ValidateSet('Compile','Capture','PreviewIsolation','StaticSample','Sample','Flows','Fallback','VideoLoop','Lifecycle')]
    [string]$Mode='Compile',
    [string]$SourcePath=(Join-Path $PSScriptRoot '..\launcher\start-dsh.ps1'),
    [string]$OutputDir=(Join-Path $PSScriptRoot '..\output\validation'),
    [int]$DurationSeconds=50
)
$ErrorActionPreference='Stop'
if($Mode -eq 'Flows'){
    & (Join-Path $PSScriptRoot 'Simulate-LauncherFlows.ps1') -SourcePath $SourcePath
} else {
    # Keep the old entry point, now exercising the active video UI.
    $videoMode=if($Mode -eq 'StaticSample'){'Sample'}else{$Mode}
    & (Join-Path $PSScriptRoot 'Test-VideoProgress.ps1') -Mode $videoMode -SourcePath $SourcePath -OutputDir $OutputDir -DurationSeconds $DurationSeconds
}
