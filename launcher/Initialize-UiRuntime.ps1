# Windows PowerShell 5.1; caches only assemblies built from the adjacent sources.
function Import-DshAssembly {
    param([string]$Name,[string]$TypeName,[string[]]$References,[string]$Dependency='')
    $source=Join-Path $PSScriptRoot ($Name+'.cs')
    # Compute locally: a GUI child can inherit PSModulePath from PowerShell 7,
    # where Windows PowerShell 5.1 cannot autoload the Get-FileHash script.
    $sourceSha=[Security.Cryptography.SHA256]::Create()
    try{$fingerprint=([BitConverter]::ToString($sourceSha.ComputeHash([IO.File]::ReadAllBytes($source)))).Replace('-','')+$Dependency}finally{$sourceSha.Dispose()}
    $sha=[Security.Cryptography.SHA256]::Create()
    try{$key=([BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($fingerprint)))).Replace('-','').Substring(0,20)}finally{$sha.Dispose()}
    $cache=Join-Path $PSScriptRoot '.ui-cache'
    New-Item -ItemType Directory -Path $cache -Force|Out-Null
    $dll=Join-Path $cache ($Name+'.'+$key+'.dll')
    if(-not (Test-Path -LiteralPath $dll)){
        Add-Type -Path $source -ReferencedAssemblies $References -OutputAssembly $dll|Out-Null
    }
    # Generated from the adjacent source, loaded as bytes so workspace zone /
    # integrity metadata does not make .NET treat this local build as remote.
    if(-not ($TypeName -as [type])){[void][Reflection.Assembly]::Load([IO.File]::ReadAllBytes($dll))}
    return $dll
}
function Initialize-DshNative {
    $script:DshNativeAssemblyPath=Import-DshAssembly -Name 'DshNative' -TypeName 'DshDpi' -References @('System.dll','System.Core.dll')
    [DshDpi]::Enable()
}
function Initialize-DshWindow {
    Add-Type -AssemblyName System.Windows.Forms,PresentationFramework,PresentationCore,WindowsBase,System.Xaml
    $refs=@([Windows.Window].Assembly.Location,[Windows.Media.MediaPlayer].Assembly.Location,
        [Windows.Threading.Dispatcher].Assembly.Location,[System.Xaml.XamlReader].Assembly.Location,
        $script:DshNativeAssemblyPath,'System.dll','System.Core.dll')
    [void](Import-DshAssembly -Name 'DshVideoProgress' -TypeName 'DshProgress' -References $refs -Dependency $script:DshNativeAssemblyPath)
}
