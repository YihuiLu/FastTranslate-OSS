# Windows 发行签名与验收

[1.3.1 公开测试版](README.md) 提供未签名安装包和 SHA-256 校验值。签名证书不随源码提供。`Build-Setup.ps1` 生成未签名的单文件程序。`Release-Setup.ps1` 只有在可信身份、时间戳和安装包的签名均通过检查后才会生成带校验值的发行目录。

## 在没有发行证书时运行检查

在 Windows x64 上准备 .NET 10 SDK、PowerShell 和 [Windows SDK 的 SignTool](https://learn.microsoft.com/en-us/windows/win32/seccrypto/signtool)。在仓库根目录执行以下命令。

```powershell
.\Windows\Build-Setup.ps1
$installer = Get-Item .\build\windows-setup\FastTranslate-Setup-*-x64.exe
if (@($installer).Count -ne 1) { throw 'Expected exactly one local installer.' }
.\Windows\Test-ReleaseChecks.ps1 -UnsignedInstaller $installer.FullName
```

脚本默认查找 Windows SDK 的 x64 SignTool，亦可通过 `-SignToolPath` 指定来自微软 SDK 的完整路径。它校验工具本身的微软签名，在临时目录用工具副本测试签名、时间戳和文件一致性，并验证错误发布者、错误证书、未签名安装包、错误副本及缺少证书等情况都会被拒绝。测试不创建证书、不安装程序、不申请时间戳。Windows 可能联网检查证书状态。通过这些测试只说明检查流程可用。

## 构建带签名的安装包

1. 从已审查的提交在受控 Windows 构建机上工作。不要给来自外部拉取请求的代码开放签名权限。确认 `SelectionProbe/SelectionProbe.csproj` 里的 `Version` 与 `ReleaseTag` 一致，且版本高于已分发的构建。同数字版本可递增测试序号或发布正式版。签名会改变文件字节，同版本不同内容会被安装程序拒绝。
2. 准备受支持的公开信任代码签名证书。脚本按完整 Subject 和 40 位证书指纹定位 Windows 个人证书存储区中的证书，签名由证书关联的密钥提供程序完成。默认使用 `CurrentUser\My`，机器证书需显式传入 `-Store LocalMachine`。指纹仅用于选证，文件与时间戳摘要均使用 SHA-256。不要导出私钥到项目，不要将 PFX、密码、令牌或硬件 PIN 传入脚本。
3. 从证书签发机构获取对应 RFC 3161 时间戳服务地址，优先选择 HTTPS。确认发布者全名与证书匹配，使用独立可信渠道取得指纹。下例只输入公开的证书信息和时间戳地址。

```powershell
$identity = @{
    Publisher = Read-Host 'Full certificate Subject'
    Thumbprint = Read-Host 'Certificate thumbprint (40 hex digits)'
}
$tsa = Read-Host 'Public RFC 3161 timestamp service URL'
.\Windows\Release-Setup.ps1 @identity -TimestampUrl $tsa
```

构建路径会先检查证书状态、用途和预期身份，再执行全新本地构建与签名。它仅接受 SignTool 成功退出，任何签名或验签警告都会导致失败。成功后 `build/windows-signed/<含测试序号的版本号>/` 同时包含安装包及**签名后**的 SHA-256 文件。已存在的同版本目录不会被覆盖。脚本不发布文件，不更改系统信任设置。

## 在干净的目标机上复核

使用相同版本的源码和脚本。通过独立可信渠道核对预期的 Publisher 与 Thumbprint，避免从待检 EXE 读取它们作为预期值。在新装、使用默认受信任根证书的 Windows 环境执行下列命令。

```powershell
$identity = @{
    Publisher = Read-Host 'Expected full certificate Subject'
    Thumbprint = Read-Host 'Expected certificate thumbprint (40 hex digits)'
}
$file = Read-Host 'Absolute path to the signed FastTranslate installer'
.\Windows\Release-Setup.ps1 @identity -Installer $file
```

先核对输出的 SHA-256 与发行记录。确认检查通过后，按[安装指南](README.md)在测试用户下安装，随后再次运行验签并检查已安装副本。

```powershell
.\Windows\Release-Setup.ps1 @identity -Installer $file -CheckInstalled
```

脚本检查产品和版本、内嵌 Authenticode 签名、发布者、证书指纹及时间戳用途，要求 `signtool verify /pa /all /tw` 返回 0。安装程序会原样复制自身，安装后的 `FastTranslate.exe` 必须与原包的 SHA-256 完全相同并独立通过验签。请另行记录首次运行提示、升级与回退结果。开发机上受信任的私有根证书不能证明面向其他用户的公开信任。

相关说明可查阅微软的 [SignTool 参数及退出码](https://learn.microsoft.com/en-us/windows/win32/seccrypto/signtool)、[文件签名验证](https://learn.microsoft.com/en-us/windows/win32/seccrypto/using-signtool-to-verify-a-file-signature) 和 [Get-AuthenticodeSignature](https://learn.microsoft.com/en-us/powershell/module/microsoft.powershell.security/get-authenticodesignature)。
