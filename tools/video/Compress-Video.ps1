param(
    [Parameter(Mandatory=$true)][string]$Source,
    [Parameter(Mandatory=$true)][string]$Destination,
    [ValidateRange(2,8192)][int]$Width=1280,
    [ValidateRange(2,8192)][int]$Height=720,
    [ValidateRange(100000,100000000)][int]$Bitrate=4000000
)
$ErrorActionPreference='Stop'
Add-Type -AssemblyName System.Runtime.WindowsRuntime
[Windows.Storage.StorageFile,Windows.Storage,ContentType=WindowsRuntime] | Out-Null
[Windows.Media.Transcoding.MediaTranscoder,Windows.Media,ContentType=WindowsRuntime] | Out-Null
[Windows.Media.MediaProperties.MediaEncodingProfile,Windows.Media,ContentType=WindowsRuntime] | Out-Null
[Windows.Media.MediaProperties.VideoEncodingQuality,Windows.Media,ContentType=WindowsRuntime] | Out-Null
[Windows.Storage.CreationCollisionOption,Windows.Storage,ContentType=WindowsRuntime] | Out-Null

function Wait-Operation($Operation,[Type]$ResultType) {
    $method=[System.WindowsRuntimeSystemExtensions].GetMethods() | Where-Object {
        $_.Name -eq 'AsTask' -and $_.IsGenericMethodDefinition -and
        $_.GetParameters().Count -eq 1 -and
        $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncOperation`1'
    } | Select-Object -First 1
    $task=$method.MakeGenericMethod($ResultType).Invoke($null,@($Operation))
    $task.GetAwaiter().GetResult()
}
$sourceFile=Wait-Operation ([Windows.Storage.StorageFile]::GetFileFromPathAsync([IO.Path]::GetFullPath($Source))) ([Windows.Storage.StorageFile])
$folderPath=[IO.Path]::GetDirectoryName([IO.Path]::GetFullPath($Destination))
$folder=Wait-Operation ([Windows.Storage.StorageFolder,Windows.Storage,ContentType=WindowsRuntime]::GetFolderFromPathAsync($folderPath)) ([Windows.Storage.StorageFolder])
$targetFile=Wait-Operation ($folder.CreateFileAsync([IO.Path]::GetFileName($Destination),[Windows.Storage.CreationCollisionOption]::ReplaceExisting)) ([Windows.Storage.StorageFile])
$profile=[Windows.Media.MediaProperties.MediaEncodingProfile]::CreateMp4([Windows.Media.MediaProperties.VideoEncodingQuality]::HD720p)
$profile.Video.Width=$Width
$profile.Video.Height=$Height
$profile.Video.Bitrate=$Bitrate
$profile.Video.FrameRate.Numerator=30
$profile.Video.FrameRate.Denominator=1
$profile.Audio=$null
$transcoder=New-Object Windows.Media.Transcoding.MediaTranscoder
$prepared=Wait-Operation ($transcoder.PrepareFileTranscodeAsync($sourceFile,$targetFile,$profile)) ([Windows.Media.Transcoding.PrepareTranscodeResult,Windows.Media,ContentType=WindowsRuntime])
if(-not $prepared.CanTranscode){throw "Transcoding preparation failed: $($prepared.FailureReason)"}
$operation=$prepared.TranscodeAsync()
$method=[System.WindowsRuntimeSystemExtensions].GetMethods() | Where-Object {
    $_.Name -eq 'AsTask' -and $_.IsGenericMethodDefinition -and
    $_.GetParameters().Count -eq 1 -and
    $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncActionWithProgress`1'
} | Select-Object -First 1
$task=$method.MakeGenericMethod([double]).Invoke($null,@($operation))
[void]$task.GetAwaiter().GetResult()
Get-Item -LiteralPath $Destination | Select-Object FullName,Length
