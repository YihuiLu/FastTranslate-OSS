param([Parameter(Mandatory)] [string] $UnsignedInstaller, [string] $SignToolPath)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'SetupSignature.ps1')
$release = Join-Path $PSScriptRoot 'Release-Setup.ps1'
$tool = Resolve-WindowsSignTool $SignToolPath
$unsigned = (Get-Item -LiteralPath $UnsignedInstaller).FullName
$publisher = (Get-AuthenticodeSignature -LiteralPath $tool).SignerCertificate
$pin = @{ Publisher = $publisher.Subject; Thumbprint = $publisher.Thumbprint; SignToolPath = $tool }

function Assert-Rejected([string] $Label, [string] $Expected, [scriptblock] $Action) {
    try { & $Action }
    catch {
        if ($_.Exception.Message -notlike "$Expected*") { throw }
        Write-Output "PASS rejected $Label"
        return
    }
    throw "Unexpected success for $Label."
}

# Exercise real Microsoft signatures only on local test copies. No certificate or private key is created.
# 真实微软签名仅用于验证本地测试副本。测试不创建证书或私钥。
$scratch = Join-Path ([IO.Path]::GetTempPath()) ([guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($scratch)
try {
    $copy = Join-Path $scratch 'FastTranslate.exe'
    Copy-Item -LiteralPath $tool -Destination $copy
    Assert-PublisherSignature $copy $tool $publisher.Subject $publisher.Thumbprint
    Assert-InstalledCopy $tool $copy
    Write-Output 'PASS known signed SDK fixture, trusted timestamp and identical copy'
    Assert-Rejected 'wrong publisher' 'Unexpected publisher' {
        Assert-PublisherSignature $copy $tool 'CN=Example' $publisher.Thumbprint
    }
    Assert-Rejected 'wrong certificate' 'Unexpected publisher' {
        Assert-PublisherSignature $copy $tool $publisher.Subject ('0' * 40)
    }
    Assert-Rejected 'missing timestamp certificate' 'Missing certificate for required usage' {
        Assert-CertificateUsage $null '1.3.6.1.5.5.7.3.8'
    }
    Assert-Rejected 'code signing certificate as timestamp authority' 'Certificate lacks required usage' {
        Assert-CertificateUsage $publisher '1.3.6.1.5.5.7.3.8'
    }
    Assert-Rejected 'self-issued identity' 'Self-issued certificates' {
        Assert-CertificateUsage ([pscustomobject]@{ Subject = 'CN=Example'; Issuer = 'CN=Example' }) '1.3.6.1.5.5.7.3.3'
    }
    Assert-Rejected 'signed but unrelated executable' 'Unexpected product' {
        Assert-SetupIdentity $copy '1.0.0'
    }
    # Corrupt one byte of the disposable copy only. Never run the modified fixture.
    # 仅更改临时副本中的一个字节，绝不执行修改后的测试文件。
    $bytes = [IO.File]::ReadAllBytes($copy)
    $bytes[96] = $bytes[96] -bxor 1
    [IO.File]::WriteAllBytes($copy, $bytes)
    Assert-Rejected 'altered signed file' 'Missing or invalid embedded Authenticode signature' {
        Assert-PublisherSignature $copy $tool $publisher.Subject $publisher.Thumbprint
    }
    Assert-Rejected 'substituted installation' 'Installed executable differs' {
        Assert-InstalledCopy $tool $copy
    }
    Assert-Rejected 'substituted SDK tool' 'Expected Microsoft-signed' {
        Resolve-WindowsSignTool $unsigned
    }
    Assert-Rejected 'unsigned FastTranslate installer' 'Missing or invalid embedded Authenticode signature (NotSigned)' {
        & $release @pin -Installer $unsigned
    }

    # An impossible identity must fail before building anything or contacting a timestamp service.
    # 使用不存在的签名身份，必须在构建或请求时间戳之前失败。
    $output = Join-Path $scratch 'signed'
    $absent = @{ Publisher = 'CN=Example'; Thumbprint = '0' * 40; SignToolPath = $tool; Output = $output }
    Assert-Rejected 'credentials in timestamp URL' 'Supply a public RFC 3161' {
        & $release @absent -TimestampUrl 'https://user@example.invalid/tsa'
    }
    Assert-Rejected 'missing certificate' 'No signing certificate with that thumbprint' {
        & $release @absent -TimestampUrl 'https://example.invalid/tsa'
    }
    if (Test-Path -LiteralPath $output) { throw 'A rejected build left release output.' }
    Write-Output 'PASS no release output after preflight failures'
}
finally {
    Remove-Item -Recurse -Force -LiteralPath $scratch
}
