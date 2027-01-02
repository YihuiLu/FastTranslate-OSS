# 桌面版签名与公证申请清单

[1.1.0 公开测试版](Install.md)的 Mac 包使用临时签名，未公证，Windows 包未做发行签名。以下流程仅用于后续正式发行。签名和公证工具默认不上传安装包到代码托管平台。只有主动执行 Mac 的 `submit` 才会把发行映像交给 Apple，Windows 正式签名需要连接所选时间戳服务。先用离线样本和本机构建验证。无需为运行单元测试购买证书。

## 申请前先定发布主体

- [ ] 确认个人或机构作为发布者，核对平台允许的地区、可公开的法定名称、身份材料、联络人、续费与撤销方式。确认有权发布相关源码、标识和依赖。
- [ ] 建立签名专用账户或机器，限定授权人员。私钥、令牌、钥匙串配置和恢复材料不进仓库、工件、录屏、CI 日志或聊天。记录证书有效期、续签负责人及到期前演练日期。
- [ ] 分开保存构建输入、签名后的文件摘要与签名验证结果。二进制分发前完成[第三方组件复核](../THIRD_PARTY_NOTICES.md)，单独审查打包依赖、模型与动态库的再分发条件。安装包不得包含开发者的服务凭据、主目录、私有测试数据或历史记录。内置评测仅使用公开的合成例句。

## macOS

### 账户和证书

1. 确定 [Apple Developer Program](https://developer.apple.com/programs/enroll/) 主体，准备启用双重认证的 Apple 账户。机构核对法定身份、签约权限与适用的 D‑U‑N‑S 信息。
2. 由 Account Holder 按 [Developer ID 证书流程](https://developer.apple.com/help/account/certificates/create-developer-id-certificates) 申请 **Developer ID Application**。本项目发行 DMG。Apple Development、Developer ID Installer、临时签名及自行信任的本地证书均不符合此流程。用钥匙串在签名机上生成 CSR，安装匹配私钥的证书与合适的中间证书。
3. 使用完整 Xcode。核对 `security find-identity -v -p codesigning`，确认签名团队与提交公证的账户一致。使用 `xcrun notarytool store-credentials` 的交互提示在钥匙串创建专用配置。只在本机填写应用专用密码或正确授权的 App Store Connect 凭据。
4. 在可信构建环境拉取经审查的完整源码，按[构建说明](../README.md#构建与安装)准备工具。签名期间不要更换分支、并行改写构建输入或更新依赖。

### 预检和发行

先设置 `FT_APPLE_TEAM_ID` 为十位团队标识，`FT_NOTARY_PROFILE` 为已保存的钥匙串配置名。如有多个有效身份，另设 `FT_APPLE_SIGN_ID` 为目标证书的 40 位指纹。指纹用于选择身份。签名和文件摘要分别由 codesign 和 SHA-256 生成。

```sh
python3 -m unittest discover -s Scripts
python3 Scripts/macos_release.py preflight
```

预检会在线读取公证账户历史以核验凭据，不提交文件。准备好将映像发给 Apple 后，执行下列命令。

```sh
python3 Scripts/macos_release.py submit
```

- 脚本在临时目录构建，识别并由内向外签署原生模块、Python、Whisper 框架、主应用和 DMG。开启强化运行时与安全时间戳，主程序只声明[音频输入权限](https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.security.device.audio-input)。保留库验证。签后执行 `--version` 检查 Whisper，加装 Qwen 运行时时另检验 Python 导入和 MLX 计算。
- 单独提交 DMG，等待最多 30 分钟。中断时使用日志中的 `python3 Scripts/macos_release.py resume 提交编号`。原映像、收据和公证日志保存在 `build/notary-pending/提交编号/`。复用原团队、原证书及原文件。拒绝、警告、服务异常或摘要不符时先在本机复核日志，不要发布暂存文件。
- 仅当公证结果为 Accepted、提交编号和摘要一致、日志无问题，且装订、签名、Gatekeeper、挂载和应用复验通过时，才将带票据的 DMG 与 `SHA256SUMS.txt` 保存在 `build/notarized/提交编号/`。内测构建产生的 ZIP 和 DMG 没有这张票据。
- 首发和换证均用另一台干净 Mac 进行隔离下载来源的首次启动与离线复验。用不同于构建者的账户检查运行时文件可读、可执行。检查 Gatekeeper、麦克风与系统音频授权、钥匙串拒绝及重试、两种本地模型、升级保留配置和回滚。不要移除隔离属性来通过验收。

参考 [Apple 签名顺序](https://developer.apple.com/documentation/xcode/creating-distribution-signed-code-for-the-mac)、[公证要求](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution)和[提交、查询与装订](https://developer.apple.com/documentation/security/customizing-the-notarization-workflow)。

## Windows

1. 核对签名主体和适用地区。按 [Microsoft Artifact Signing 地区要求](https://learn.microsoft.com/en-us/azure/artifact-signing/quickstart)确认能否申请 Public Trust。当前列表未覆盖中国大陆主体。可向面向所在地签发的公信代码签名 CA 核实个人或企业资格、证件、视频或电话验证、交付周期、硬件令牌或 HSM、续签及总费用。
2. 本仓库脚本支持带私钥且能在 Windows 证书存储中通过 SignTool 调用的证书。事先向 CA 确认密钥提供程序、驱动、硬件确认方式和 RFC 3161 时间戳地址。仅提供云端专有签名接口时需要额外集成。
3. 记录预期发布者名称、证书指纹和有效期。按 [Windows 发行检查](../Windows/Signing.md)验证当前机器和安装后的副本。使用 [SignTool](https://learn.microsoft.com/en-us/windows/win32/seccrypto/signtool) 验证 Authenticode、签名链、时间戳与文件摘要。用干净 Windows x64 账户测试下载、发布者名称、提示、升级、保留记录和回滚。单独记录 SmartScreen 的实际表现。
4. 时间戳失败、证书错误、发布者不符、文件修改或安装副本验证失败均停止发行。不得用仅在开发机上受信的证书代替发行身份。
