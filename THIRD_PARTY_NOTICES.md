# Third-party notices / 第三方组件声明

[LICENSE](LICENSE) applies to FastTranslate's original work. Third-party components keep their own terms. This source distribution includes the Gradle wrapper and license texts. It does not supply application installers, model weights, runtime packages or service credentials.

项目自有代码采用 [Apache-2.0](LICENSE)。下列组件各自适用其原许可。仓库含 Gradle 包装器和许可文本，模型权重、运行时依赖和服务凭据均需另行获取。

| Component / 组件 | Usage / 用途 | License or verification / 许可或核对入口 |
| --- | --- | --- |
| [Gradle](https://github.com/gradle/gradle) | Android 构建脚本及包装器 | Apache-2.0，保留脚本头部声明和 `gradle-wrapper.jar` 中的 `META-INF/LICENSE` |
| [whisper.cpp](https://github.com/ggml-org/whisper.cpp) | macOS 构建时按校验值获取框架 | [MIT · ggml authors](Resources/ThirdParty/whisper.cpp-LICENSE.txt) |
| [YaRN](https://github.com/jquesnelle/yarn) | ggml 内置的旋转位置编码扩展 | [MIT · Jeffrey Quesnelle and Bowen Peng](Resources/ThirdParty/YaRN-LICENSE.txt) |
| [Whisper](https://github.com/openai/whisper) | 可选本地识别 | [MIT · OpenAI](Resources/ThirdParty/Whisper-LICENSE.txt) |
| [Qwen3-ASR](https://huggingface.co/Qwen/Qwen3-ASR-0.6B) | 可选本地识别 | [Apache-2.0](Resources/ThirdParty/Qwen3-ASR-LICENSE.txt)，另核对所用量化版本的模型卡 |
| [Whisper.net 1.9.6](https://github.com/sandrohanea/whisper.net)、whisper.cpp、ggml、Microsoft.Extensions.AI.Abstractions | Windows 本地识别与 Vulkan、CPU 运行时，OpenAI Whisper 权重按需下载 | [MIT 与版权声明](Windows/SelectionProbe/Whisper-NOTICE.txt) |
| [NAudio](https://github.com/naudio/NAudio) | Windows Core、Wasapi | [MIT 及版权声明](Windows/SelectionProbe/NAudio-LICENSE.txt) |
| [Windows SDK for .NET](https://www.nuget.org/packages/Microsoft.Windows.SDK.NET.Ref) | Windows 文字识别与运行时 | [SDK 条款](https://aka.ms/WinSDKLicenseURL)、[分发清单](https://learn.microsoft.com/en-us/legal/windows-sdk/redist#microsoftwindowssdknetref)及[随包声明](Windows/SelectionProbe/WindowsSDK-NOTICE.txt) |
| [OkHttp](https://github.com/square/okhttp) | Android 网络请求 | Apache-2.0，另见 [Android 依赖说明](Android/app/src/main/assets/third-party/NOTICE.txt)与附带许可 |

## Public beta / 公开测试版

The macOS public beta ships with whisper.cpp, without model weights or the optional Python runtime. Windows and Android ship with the applicable runtime notices.

macOS 公开测试包包含 whisper.cpp，模型权重由用户另行下载，不分发 Python、MLX 及其传递依赖。Windows 和 Android 安装包附带对应的第三方声明。云端服务与自有密钥单独配置。

## Before redistributing binaries / 再分发二进制文件之前

- macOS 按 [Python 版本与打包脚本](Scripts/bundle_qwen_runtime.sh) 和 [固定依赖列表](Runtime/Qwen/requirements.txt) 核对实际文件。随包 Python 配置已改成运行时定位。保留 Python、MLX、Transformers 及全部传递依赖的许可、版权与修改声明。对 [soxr](https://pypi.org/project/soxr/) 及 SoundFile 所含 [libsndfile](https://github.com/libsndfile/libsndfile) 等单独核对适用 LGPL 版本、对应源码、替换与重新链接要求，包含签名对替换的影响。
- Windows 检查发布目录中的 .NET 运行时、第三方声明、NAudio 与安装器资源。Android 检查发布变体的完整运行时依赖和 APK 内的声明。构建工具、测试依赖与最终随包代码分开登记。
- 逐版本记录组件名称、来源、版本、摘要、修改、分发方式和对应声明。核对完成后再公开相应安装包。本清单不能替代成品的依赖和许可审查。
- 云端服务、模型与品牌使用另受相关条款约束。FastTranslate 名称与标识不得用于暗示未经授权的官方背书。
