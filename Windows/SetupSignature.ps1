# Shared Authenticode checks for release and local verification. / 正式发行与本机复核共用的签名检查。
function Resolve-WindowsSignTool([string] $Path) {
    if (!$Path) {
        $root = [Environment]::GetFolderPath('ProgramFilesX86')
        $Path = Get-ChildItem -Path (Join-Path $root 'Windows Kits\10\bin\*\x64\signtool.exe') -File |
            Sort-Object { [version]$_.Directory.Parent.Name } -Descending | Select-Object -First 1 -ExpandProperty FullName
    }
    if (!$Path) { throw 'Install Windows SDK or specify -SignToolPath.' }
    $tool = Get-Item -LiteralPath $Path
    $signature = Get-AuthenticodeSignature -LiteralPath $tool.FullName
    if ($tool.Name -ine 'signtool.exe' -or $tool.VersionInfo.OriginalFilename -ine 'signtool.exe' -or
        $signature.Status -ne 'Valid' -or $signature.SignatureType -ne 'Authenticode' -or
        $signature.SignerCertificate.Subject -notmatch '^CN=Microsoft (Corporation|Windows), O=Microsoft Corporation,') {
        throw 'Expected Microsoft-signed Windows SDK SignTool.'
    }
    return $tool.FullName
}

function Assert-CertificateUsage($Certificate, [string] $Oid) {
    if (!$Certificate) { throw "Missing certificate for required usage $Oid." }
    if ($Certificate.Subject -eq $Certificate.Issuer) { throw 'Self-issued certificates cannot prove publisher identity.' }
    $usage = $Certificate.Extensions | Where-Object { $_.Oid.Value -eq '2.5.29.37' }
    if ($usage.EnhancedKeyUsages.Value -notcontains $Oid) { throw "Certificate lacks required usage $Oid." }
}

function Assert-PublisherSignature([string] $Path, [string] $Tool, [string] $Publisher, [string] $Thumbprint) {
    $signature = Get-AuthenticodeSignature -LiteralPath $Path
    if ($signature.Status -ne 'Valid' -or $signature.SignatureType -ne 'Authenticode') {
        throw "Missing or invalid embedded Authenticode signature ($($signature.Status))."
    }
    if ($signature.SignerCertificate.Subject -cne $Publisher -or $signature.SignerCertificate.Thumbprint -ne $Thumbprint) {
        throw 'Unexpected publisher or certificate thumbprint.'
    }
    Assert-CertificateUsage $signature.SignerCertificate '1.3.6.1.5.5.7.3.3'
    Assert-CertificateUsage $signature.TimeStamperCertificate '1.3.6.1.5.5.7.3.8'
    # /tw reports a missing timestamp as a warning. Require a clean exit.
    # /tw 将缺失时间戳报告为警告。仅接受退出码 0。
    & $Tool verify /pa /all /tw /q $Path | Out-Host
    if ($LASTEXITCODE -ne 0) { throw "SignTool verification failed or warned ($LASTEXITCODE)." }
}

function Assert-SetupIdentity([string] $Path, [string] $Version) {
    $info = (Get-Item -LiteralPath $Path).VersionInfo
    if ($info.ProductName -cne 'FastTranslate' -or $info.OriginalFilename -ine 'FastTranslate.dll' -or
        $info.FileVersion -ne "$Version.0") {
        throw "Unexpected product or version. Expected FastTranslate $Version."
    }
}

function Assert-InstalledCopy([string] $Installer, [string] $Installed) {
    # Setup copies the single file unchanged, including the Authenticode certificate table.
    # 安装程序逐字节复制单文件，包括 Authenticode 证书表。
    if ((Get-FileHash -Algorithm SHA256 -LiteralPath $Installer).Hash -ne
        (Get-FileHash -Algorithm SHA256 -LiteralPath $Installed).Hash) {
        throw 'Installed executable differs from the signed installer.'
    }
}
