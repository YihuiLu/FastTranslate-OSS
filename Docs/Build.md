# 从源码构建 FastTranslate

[项目首页](../README.md) · [直接下载安装包](Install.md) · [发布核对](Publication.md)

三端共用 [语种目录](../Quality/languages.json)。请从完整仓库构建，保留 Quality 目录。调整语种后同步各平台内置映射、官网 `Site/assets/languages.json` 和[质量分级](Languages.md)，运行三端语言测试及 `python3 -m unittest discover -s Scripts`。

## 获取源码

```sh
git clone https://github.com/YihuiLu/FastTranslate-OSS.git
cd FastTranslate-OSS
```

- macOS 先安装 Xcode 命令行工具，运行 `swift test`。见[本机应用打包](#构建与安装)。
- Windows x64 使用 .NET 10 SDK，运行 `dotnet run --project Windows/SelectionProbe -c Release`。见[构建与验证](../Windows/README.md#构建和验证)。
- Android 使用 JDK 17 与 Android SDK 36，进入 `Android` 运行 `./gradlew assembleDebug`。见[构建与测试](../Android/README.md#构建与测试)。

## 构建与安装

以下命令面向 macOS，需要 Python 3.9 或更高版本。打包前先阅读[签名身份与分发限制](Signing.md)。

构建公开测试版的精简 DMG，在 Apple 芯片设备上运行 `bash Scripts/package_macos.sh --public-beta`。输出在 `build/public-beta/`，不捆绑 Python、Qwen 运行时或模型权重。

构建供本机使用的完整版本，运行以下命令。

```bash
bash Scripts/package_macos.sh
```

生成 ZIP 和 DMG，自动验证安装盘可挂载、应用签名、执行文件与安装目录链接，再生成校验值。仅需 ZIP 时运行 `bash Scripts/bundle.sh`。

构建需要 Xcode 命令行工具。在 macOS 26.2 及以上的 Apple Silicon 设备打包时，还需要 [uv](https://docs.astral.sh/uv/getting-started/installation/) 获取固定版本的 Python 和 MLX 依赖。构建脚本将 Qwen 运行时装进 App，使用时可从字幕设置下载模型，无需另装 Python。较早的系统仍可使用本地 Whisper。

安装前核对下载来源、版本、校验值和签名身份。本地自签名构建与正式公证发行包的信任范围不同。

本地构建可使用钥匙串中名为 "AITranslate Code Signing" 的证书。没有该证书时使用临时签名。正式发行脚本强制检查 Developer ID 与公证状态。

## 协作与验收

参阅[贡献与验收流程](../CONTRIBUTING.md)，按平台记录测试环境和未验证项。

- [提交问题或需求](https://github.com/YihuiLu/FastTranslate-OSS/issues/new/choose) 时注明平台、版本、复现步骤和预期结果。请在模板中选择影响平台。涉及两端的术语和翻译质量问题可在同一条记录里跟踪，分别列出验收结果。
- 每个平台独立配置服务凭据。仓库不保存真实密钥、签名证书、录音和会议记录。反馈时请用脱敏样例。
- 安卓端的构建、模拟器和真机验收分开记录，详见 [设备验收](../Android/README.md#设备验收)。桌面端涉及划词时，分别验证普通选区、可编辑文本原位替换和多选复制，确认工具条操作不干扰原应用。
