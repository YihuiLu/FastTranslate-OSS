[CmdletBinding(DefaultParameterSetName = 'Build')]
param(
    [Parameter(Mandatory)] [ValidateNotNullOrEmpty()] [string] $Publisher,
    [Parameter(Mandatory)] [ValidatePattern('^[0-9a-fA-F]{40}$')] [string] $Thumbprint,
    [string] $SignToolPath,
    [Parameter(Mandatory, ParameterSetName = 'Build')] [uri] $TimestampUrl,
    [Parameter(ParameterSetName = 'Build')] [ValidateSet('CurrentUser', 'LocalMachine')] [string] $Store = 'CurrentUser',
    [Parameter(ParameterSetName = 'Build')] [string] $Output = (Join-Path $PSScriptRoot '..\build\windows-signed'),
    [Parameter(Mandatory, ParameterSetName = 'Verify')] [string] $Installer,
    [Parameter(ParameterSetName = 'Verify')] [switch] $CheckInstalled
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'SetupSignature.ps1')
$project = Join-Path $PSScriptRoot 'SelectionProbe\SelectionProbe.csproj'
$manifest = [xml](Get-Content -Raw -LiteralPath $project)
$version = $manifest.Project.PropertyGroup.Version
$tag = $manifest.SelectSingleNode("//AssemblyMetadata[@Include='ReleaseTag']").Value
if ($tag -cnotmatch ('\Av' + [regex]::Escape($version) + '(?:-beta\.[1-9][0-9]{0,8})?\z')) { throw 'Invalid Windows release tag.' }
$installVersion = $tag.Substring(1)
if ($version -notmatch '^\d+\.\d+\.\d+$') { throw 'Expected a three-part Windows version.' }
$name = "FastTranslate-Setup-$version-x64.exe"

if ($PSCmdlet.ParameterSetName -eq 'Verify') {
    $setup = Get-Item -LiteralPath $Installer
    if ($setup.Name -ine $name) { throw "Expected $name." }
    $tool = Resolve-WindowsSignTool $SignToolPath
    Assert-SetupIdentity $setup.FullName $version
    Assert-PublisherSignature $setup.FullName $tool $Publisher $Thumbprint
    if ($CheckInstalled) {
        $installed = Join-Path $env:LOCALAPPDATA "Programs\FastTranslate\$installVersion\FastTranslate.exe"
        Assert-InstalledCopy $setup.FullName $installed
        Assert-PublisherSignature $installed $tool $Publisher $Thumbprint
    }
    Get-FileHash -LiteralPath $setup.FullName -Algorithm SHA256
    return
}

if (!$TimestampUrl.IsAbsoluteUri -or $TimestampUrl.Scheme -notin 'http','https' -or
    $TimestampUrl.UserInfo -or $TimestampUrl.Query -or $TimestampUrl.Fragment) {
    throw 'Supply a public RFC 3161 timestamp URL without credentials, queries, or fragments.'
}
$certPath = "Cert:\$Store\My\$Thumbprint"
if (!(Test-Path -LiteralPath $certPath)) { throw "No signing certificate with that thumbprint in $Store\My." }
$cert = Get-Item -LiteralPath $certPath
if (!$cert.HasPrivateKey -or $cert.Subject -cne $Publisher -or $cert.Thumbprint -ne $Thumbprint -or !$cert.Verify()) {
    throw 'Expected a trusted, current certificate with the specified publisher and a usable key.'
}
Assert-CertificateUsage $cert '1.3.6.1.5.5.7.3.3'
$tool = Resolve-WindowsSignTool $SignToolPath
$root = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Output)
$destination = Join-Path $root $installVersion
if (Test-Path -LiteralPath $destination) { throw 'Release directory already exists. Verify it or choose a new output directory.' }
$staging = Join-Path $root ([guid]::NewGuid().ToString('N'))
$bundle = Join-Path $staging 'bundle'
[void][IO.Directory]::CreateDirectory($bundle)
try {
    # Only sign a fresh local build. Never sign an externally supplied installer.
    # 仅对新构建的本地安装包签名，外部提供的程序只能验签。
    & (Join-Path $PSScriptRoot 'Build-Setup.ps1') -Output $staging | Where-Object { $_ -is [string] } | Out-Host
    $file = Join-Path $bundle $name
    Move-Item -LiteralPath (Join-Path $staging $name) -Destination $file
    Assert-SetupIdentity $file $version
    if ((Get-AuthenticodeSignature -LiteralPath $file).Status -ne 'NotSigned') {
        throw 'Expected an unsigned build before signing.'
    }

    # /sha1 selects the certificate. Both file and timestamp digests use SHA-256.
    # /sha1 仅用于定位证书。文件与时间戳摘要均使用 SHA-256。
    $storeArgs = @('/s', 'My')
    if ($Store -eq 'LocalMachine') { $storeArgs += '/sm' }
    & $tool sign @storeArgs /sha1 $Thumbprint /fd SHA256 /tr $TimestampUrl.AbsoluteUri /td SHA256 $file | Out-Host
    if ($LASTEXITCODE -ne 0) { throw "SignTool signing failed or warned ($LASTEXITCODE)." }
    Assert-PublisherSignature $file $tool $Publisher $Thumbprint

    # Publish the binary and its post-signing digest together once every check passes.
    # 仅在全部检查通过后，将程序和签名后的摘要一并移入发行目录。
    $hash = (Get-FileHash -Algorithm SHA256 -LiteralPath $file).Hash
    [IO.File]::WriteAllText("$file.sha256", "$hash  $name" + [Environment]::NewLine, [Text.Encoding]::ASCII)
    [IO.Directory]::Move($bundle, $destination)
    Get-FileHash -Algorithm SHA256 -LiteralPath (Join-Path $destination $name)
}
finally {
    if (Test-Path -LiteralPath $staging) { Remove-Item -Recurse -Force -LiteralPath $staging }
}
