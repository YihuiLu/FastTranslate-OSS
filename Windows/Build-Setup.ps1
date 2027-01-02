param(
    [string] $Output = (Join-Path $PSScriptRoot '..\build\windows-setup'),
    [ValidatePattern('\A[0-9]+\.[0-9]+\.[0-9]+-preview\.[1-9][0-9]*\z')]
    [string] $PreviewVersion
)

$ErrorActionPreference = 'Stop'
$project = Join-Path $PSScriptRoot 'SelectionProbe\SelectionProbe.csproj'
$version = ([xml](Get-Content -Raw $project)).Project.PropertyGroup.Version
$Output = [IO.Path]::GetFullPath($Output)
$work = Join-Path $Output 'artifacts'
$publish = Join-Path $Output 'publish'
$notices = Join-Path $Output 'ThirdPartyNotices.txt'

# Bundle only the notices matching the resolved runtime. / 按实际解析的运行时版本打包对应声明。
$flags = @('-r','win-x64',"-p:ArtifactsPath=$work",'-p:SelfContained=true','-p:PublishSingleFile=true',
    '-p:EnableSourceControlManagerQueries=false','-p:IncludeSourceRevisionInInformationalVersion=false',
    '-p:PublishRepositoryUrl=false','-p:RepositoryUrl=','-p:SourceRevisionId=')
# An opt-in preview gets its own install path without changing the shared release version.
# 单独试用包使用独立的版本目录，三端公开版版本号保持不变。
if ($PreviewVersion) {
    $version = $PreviewVersion
    $flags += "-p:Version=$version"
}
dotnet restore $project @flags
if ($LASTEXITCODE) { throw 'Restore failed' }
$assets = Get-Content -Raw (Join-Path $work 'obj\SelectionProbe\project.assets.json') | ConvertFrom-Json
$packages = $assets.packageFolders.PSObject.Properties.Name
$dependencies = $assets.project.frameworks.PSObject.Properties.Value.downloadDependencies
# Keep the project license and attribution in the single installed notice file.
# 将项目许可与署名保留在单文件安装器释放的声明文件中。
$source = Split-Path -Parent $PSScriptRoot
$parts = foreach ($name in @('NOTICE', 'LICENSE', 'THIRD_PARTY_NOTICES.md', 'Windows\SelectionProbe\NAudio-LICENSE.txt', 'Windows\SelectionProbe\WindowsSDK-NOTICE.txt', 'Windows\SelectionProbe\Whisper-NOTICE.txt')) {
    $name
    [IO.File]::ReadAllText((Join-Path $source $name))
}
[IO.File]::WriteAllLines($notices, [string[]]$parts, [Text.Encoding]::UTF8)
foreach ($entry in @(
    @('Microsoft.NETCore.App.Runtime.win-x64', 'LICENSE.TXT'),
    @('Microsoft.NETCore.App.Runtime.win-x64', 'THIRD-PARTY-NOTICES.TXT'),
    @('Microsoft.WindowsDesktop.App.Runtime.win-x64', 'LICENSE')
)) {
    $runtime = $dependencies | Where-Object { $_.name -eq $entry[0] }
    $build = $runtime.version.Split(',')[0].TrimStart('[')
    $relative = $entry[0] + '\' + $build + '\' + $entry[1]
    $path = $packages | ForEach-Object { Join-Path $_ $relative } | Where-Object { Test-Path $_ } | Select-Object -First 1
    if (!$path) { throw "Runtime notice missing: $relative" }
    Add-Content -Encoding UTF8 $notices ("`n`n" + $entry[0] + " " + $build + "`n" + [IO.File]::ReadAllText($path))
}
dotnet publish $project @flags --no-restore -c Release -o $publish "-p:DistributionNotices=$notices" `
    -p:EnableCompressionInSingleFile=true -p:IncludeAllContentForSelfExtract=true -p:DebugType=None -p:DebugSymbols=false
if ($LASTEXITCODE) { throw 'Publish failed' }
$exe = Join-Path $Output "FastTranslate-Setup-$version-x64.exe"
Copy-Item (Join-Path $publish 'FastTranslate.exe') $exe -Force
$result = Get-FileHash -Algorithm SHA256 $exe
"$($result.Hash.ToLowerInvariant())  $([IO.Path]::GetFileName($exe))" | Set-Content -LiteralPath "$exe.sha256" -Encoding Ascii
$result
