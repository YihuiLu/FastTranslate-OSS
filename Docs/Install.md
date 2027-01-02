# FastTranslate 1.3.1 公开测试版安装指南

第一次使用建议先选中英双向。测试其他语种时，双向对话选择两种语音，单向翻译固定输入和目标，多语会议只需选择一个目标。线上翻译能力取决于所选服务。[语种分级与实测](https://github.com/YihuiLu/FastTranslate-OSS/blob/v1.3.1-beta.1/Docs/Languages.md)

1.3.0 起默认每天最多自动检查一次更新。应用在检查成功后只发送平台、版本和首次启动、升级或活跃类别。在设置中关闭自动检查会同时停止计数，手动检查不计数。确认下载后，先校验签名清单和安装包，再由你按系统提示安装。桌面系统的签名提示仍然适用。[隐私说明](https://github.com/YihuiLu/FastTranslate-OSS/blob/v1.3.1-beta.1/PRIVACY.md)

**已经安装 1.3.0？** 这次仍按旧版提示安装。Mac 拖入「应用程序」替换，Windows 退出托盘后打开安装包，Android 从「下载」打开 APK 覆盖安装。带 Qwen 的本机定制版请沿用原签名和运行环境更新。

**从 1.3.1 开始**，检查更新时可查看变化、稍后提醒或跳过这版，手动检查可重新查看。先保存工作、结束同传，再确认更新。桌面版会尝试重新启动并在安装失败时回退。Android 由系统确认安装，若系统提示，只为本次使用的来源按需授权，也可从文件管理器安装。不要绕过系统安全提示。

**从[官方发布页](https://github.com/YihuiLu/FastTranslate-OSS/releases/tag/v1.3.1-beta.1)下载与你设备匹配的一个安装包和 [SHA256SUMS.txt](https://github.com/YihuiLu/FastTranslate-OSS/releases/download/v1.3.1-beta.1/SHA256SUMS.txt) · [国内备用](https://gitee.com/yifeilu/FastTranslate-OSS/releases/download/v1.3.1-beta.1/SHA256SUMS.txt)。** 页面底部的 Source code 是开发者用的源码。已有旧版请先结束同传、保存记录、另存重要草稿并退出应用，保留旧安装包。

| 设备 | 安装包 | 签名及限制 |
| --- | --- | --- |
| Apple 芯片，macOS 13.3 或更高 | [下载 DMG](https://github.com/YihuiLu/FastTranslate-OSS/releases/download/v1.3.1-beta.1/FastTranslate-macOS-1.3.1-arm64.dmg) · [国内备用](https://gitee.com/yifeilu/FastTranslate-OSS/releases/download/v1.3.1-beta.1/FastTranslate-macOS-1.3.1-arm64.dmg) | 临时签名，未经 Apple 公证。支持百炼在线识别、本地 Whisper，不带模型权重或 Qwen3-ASR 运行时 |
| Windows 11 x64 | [下载 EXE](https://github.com/YihuiLu/FastTranslate-OSS/releases/download/v1.3.1-beta.1/FastTranslate-Setup-1.3.1-x64.exe) · [国内备用](https://gitee.com/yifeilu/FastTranslate-OSS/releases/download/v1.3.1-beta.1/FastTranslate-Setup-1.3.1-x64.exe) | 未做发行签名，自带 .NET 运行时 |
| Android 10 或更高 | [下载 APK](https://github.com/YihuiLu/FastTranslate-OSS/releases/download/v1.3.1-beta.1/FastTranslate-Android-1.3.1.apk) · [国内备用](https://gitee.com/yifeilu/FastTranslate-OSS/releases/download/v1.3.1-beta.1/FastTranslate-Android-1.3.1.apk) | 项目密钥签名，版本号 9，可从同签名旧版升级 |

## 1. 检查下载

在文件所在目录打开终端，运行对应命令。把输出的 64 位十六进制值与清单中**相同文件名**所在行逐位比较，忽略大小写。只需检查你下载的包。

**Mac 终端**

```sh
shasum -a 256 FastTranslate-macOS-1.3.1-arm64.dmg
```

**Windows PowerShell**

```powershell
Get-FileHash -Algorithm SHA256 .\FastTranslate-Setup-1.3.1-x64.exe | Format-List
```

**Android** 可先在电脑下载，用上面的命令把文件名改成 `FastTranslate-Android-1.3.1.apk`，核对后传到手机。装有 Android SDK 的用户还可用 `apksigner verify --print-certs FastTranslate-Android-1.3.1.apk` 检查签名。项目证书 SHA-256 为 `625600d5ed6d9c1c45bc13f2f2dfb1c3c7f59427cdef45c66e6046095991234d`，与 APK 文件哈希用途不同。

SHA-256 用于检查文件内容是否与发布清单一致，无法证明发布者身份。来源不确定、校验值不符、系统报告恶意内容或设备管理策略禁止时请停止安装。请保留系统安全防护。

## 2. 安装或更新

### Mac

1. 从苹果菜单的「关于本机」确认芯片为 Apple 系列。菜单栏退出旧版。双击 DMG，把 FastTranslate 拖到 Applications，更新时确认替换。推出磁盘映像。
2. 在「应用程序」中打开 FastTranslate。系统可能因无法验证开发者而阻止打开。仅在确认来源和校验值、接受风险后，按 [Apple 的说明](https://support.apple.com/zh-cn/102445)前往「系统设置 → 隐私与安全性」查看是否允许「仍要打开」。若没有该选项，请停止并联系管理员或自行审查源码构建。
3. 从菜单栏打开「文本翻译」或「AI 同传」。划词按需授予辅助功能权限，录音按需允许麦克风或系统音频。升级后如需重新授权钥匙串，请核对应用和所请求的项目。曾用带 Qwen3-ASR 的自建版本，请切换到在线识别或先下载 Whisper。

### Windows

1. 右键托盘图标退出旧版，阅读并同意随包组件适用的 [Windows SDK 条款](https://aka.ms/WinSDKLicenseURL)后双击安装包。可能出现未知发布者或 [SmartScreen 声誉提示](https://learn.microsoft.com/en-us/windows/apps/package-and-deploy/smartscreen-reputation)。仅在确认可信并且系统策略允许时继续。无需管理员权限。
2. 确认安装，程序会更新当前用户的桌面和开始菜单快捷方式。从快捷方式启动，检查设置和记录。重复安装同一版本可修复快捷方式。
3. 主窗或托盘选择「工具条」，在其他应用选中文字再点击「翻译」。如果只想手动输入，选择「手动」。需要录音时在 Windows 隐私设置中允许桌面应用访问麦克风。

### Android

1. 打开下载好的 APK。若系统询问是否允许此来源安装，仅对这次使用的文件管理器按需授权，完成后可撤回。
2. 已安装旧版时选择更新。遇到签名冲突、降级或安装失败请停下并核对旧版来源，**不要卸载或清除数据**。参阅 [Android 应用签名](https://developer.android.com/studio/publish/app-signing)。
3. 首次使用麦克风、悬浮字幕或内部声音时按需授权。部分应用限制系统音频采集，可先用麦克风测试。

## 3. 完成第一次同传

1. 先看新手示例。客户端不附共享密钥。进入「设置 → 翻译方案」，配置自己的百炼北京地域密钥，按需检测翻译与识别。兼容文本接口只处理文字，语音识别要另行配置。
2. 打开「AI 同传」，选麦克风，点击「开始同传」，说一句「会议改到下午三点」，看到原文和译文后切换悬浮字幕，再点「结束同传」。确认收音已停止，按需保存记录。
3. 在线识别会把音频发送给所选识别服务，线上翻译会把文字发送给翻译服务。Mac 和 Windows 的混合模式也会在线翻译文字。测试和使用都可能产生费用，由服务商按账户计费。[服务与费用](https://github.com/YihuiLu/FastTranslate-OSS/blob/v1.3.1-beta.1/Docs/Services.md) · [隐私说明](https://github.com/YihuiLu/FastTranslate-OSS/blob/v1.3.1-beta.1/PRIVACY.md)

### 在 Windows 上使用本地识别

1. 打开「设置 → 翻译方案」，开启「在这台电脑上识别语音」。在「服务与密钥」配置文字翻译，首次使用推荐百炼北京区。
2. 打开「AI 同传」，下载 Whisper Base。下载时要联网，完成后可重复使用。先选 GPU 自动加速，驱动不兼容时改用 CPU。首次启动可能需要等待十几秒，后续速度取决于显卡与模型。
3. 确认本地识别已就绪，再开始同传。只需要原文时可选择「仅转写」。需要双语时关闭「仅转写」，确认翻译服务和网络可用。更换 GPU 或 CPU 不会切换到云端识别。

### 切换文字翻译服务

三端均可选百炼、DeepSeek、硅基流动或兼容接口。可在 Mac 和 Windows 的「服务与密钥」、Android 的「翻译方案」中选择。使用对应服务的专用密钥，保存后检测。原有百炼密钥不会自动带到第三方。选用其他文字服务后，百炼线上识别仍需要百炼密钥。

## 遇到问题

- 回退前先导出重要记录并保留草稿。Mac 退出后换回已备份的应用，Windows 从旧版本目录启动。Android 请保留当前数据并等待同签名修复包。[升级与恢复](https://github.com/YihuiLu/FastTranslate-OSS/blob/v1.3.1-beta.1/Docs/Upgrade.md)
- [反馈问题](https://github.com/YihuiLu/FastTranslate-OSS/issues)时写明系统、版本、安装步骤和脱敏报错。请勿附上密钥、真实录音或聊天记录。[安全问题请私下报告](https://github.com/YihuiLu/FastTranslate-OSS/blob/main/SECURITY.md)。
