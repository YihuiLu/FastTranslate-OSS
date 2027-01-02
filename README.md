# FastTranslate

**Open-source AI live interpretation.** Connect directly to a provider using your own API key. FastTranslate adds no markup. Get the [1.1.0 public beta](https://github.com/YihuiLu/FastTranslate-OSS/releases/tag/v1.1.0-beta.1) for Mac, Windows or Android.

**开源 AI 同传，直连不加价。** 用自己的 API 密钥，把会议、视频和面对面对话变成实时双语字幕。桌面上也能划词翻译、总结、解释、复制和朗读。

<img src="Resources/FastTranslate.png" width="84" alt="FastTranslate 双向对话图标">

内置百炼由客户端直接请求服务商，服务商按账户用量结算。FastTranslate 不代收接口费、不赚调用差价。三端也可选择自己的兼容文本接口。第三方网关的收费和数据处理取决于具体提供方。

**一小时线上同传的费用示例约为 1.22 元。** 假设百炼北京区收到 3,600 秒音频，使用 Qwen-MT Flash 翻译，输入、输出各 12,000 Token。预译、上下文、重试和实际发送时长都会影响账单。可在各端打开「费用估算」改用自己的用量。[查看算式和官方价格](Docs/Services.md#费用估算)

## 下载 1.1.0 公开测试版

[安装教程](Docs/Install.md) · [发布说明](https://github.com/YihuiLu/FastTranslate-OSS/releases/tag/v1.1.0-beta.1) · [SHA-256 校验清单](https://github.com/YihuiLu/FastTranslate-OSS/releases/download/v1.1.0-beta.1/SHA256SUMS.txt)

| 设备 | 下载 | 安装前须知 |
| --- | --- | --- |
| macOS 13.3+ · Apple 芯片 | [DMG](https://github.com/YihuiLu/FastTranslate-OSS/releases/download/v1.1.0-beta.1/FastTranslate-macOS-1.1.0-arm64.dmg) | 临时签名，未经 Apple 公证。百炼在线识别或本地 Whisper，模型需另下载 |
| Windows 11 · x64 | [EXE](https://github.com/YihuiLu/FastTranslate-OSS/releases/download/v1.1.0-beta.1/FastTranslate-Setup-1.1.0-x64.exe) | 未做发行签名，含 .NET 运行时 |
| Android 10+ | [APK](https://github.com/YihuiLu/FastTranslate-OSS/releases/download/v1.1.0-beta.1/FastTranslate-Android-1.1.0.apk) | 项目密钥签名，同签名覆盖升级 |

请先核对来源与校验值，备份重要记录。系统可能提示开发者无法验证。请保留系统安全防护。使用线上服务前请确认数据去向和计费方式。

[配置与费用](Docs/Services.md) · [隐私说明](PRIVACY.md) · [试用与长会验证](Docs/Pilot.md) · [贡献流程](CONTRIBUTING.md) · [安全报告](SECURITY.md) · [签名与公证](Docs/Signing.md)

项目自有代码采用 [Apache-2.0](LICENSE)，可商用及集成到闭源产品。再分发时保留许可、适用的版权与声明，修改过的文件标明改动。[项目声明](NOTICE) · [第三方组件](THIRD_PARTY_NOTICES.md) · [发布核对](Docs/Publication.md)

| 平台 | 主要功能 | 代码与构建 | 版本来源 |
| --- | --- | --- | --- |
| macOS | 划词操作、文本翻译、会议与悬浮字幕 | [Swift 源码](Sources/FastTranslate) · [构建与安装](#构建与安装) | [Info.plist](Resources/Info.plist) |
| Android | 双向同传、内部声音、语音播报、悬浮字幕 | [安卓工程](Android) · [构建与使用](Android/README.md) | [app/build.gradle](Android/app/build.gradle) |
| Windows | 五项划词操作、百炼实时双语字幕、悬浮字幕与托盘 | [预览版与实机验证](Windows/README.md) | [Windows 版本](Windows/SelectionProbe/SelectionProbe.csproj) |

## 从源码开始

```sh
git clone https://github.com/YihuiLu/FastTranslate-OSS.git
cd FastTranslate-OSS
```

- macOS 先安装 Xcode 命令行工具，运行 `swift test`。见[本机应用打包](#构建与安装)。
- Windows x64 使用 .NET 10 SDK，运行 `dotnet run --project Windows/SelectionProbe -c Release`。见[构建与验证](Windows/README.md#构建和验证)。
- Android 使用 JDK 17 与 Android SDK 36，进入 `Android` 运行 `./gradlew assembleDebug`。见[构建与测试](Android/README.md#构建与测试)。

## 快速开始

1. 在新手引导中查看离线示例，或进入「设置 → 服务与模型」。客户端不附带可用的共享密钥。
2. 使用百炼北京地域密钥，分别测试翻译和在线识别。需要其他服务时，单独配置兼容文本接口。保存并确认内容会发往哪个服务。
3. 进入「AI 同传」，确认输入设备与记录选项，点击「开始同传」。切换「悬浮字幕」可在其他应用上方查看译文。用「结束同传」停止收音。
4. 升级前结束正在进行的会话，备份重要记录。各端密钥、记录、费用估算和选项相互独立。

三端默认在本机加密保留手动输入的未发送草稿。最后编辑后 24 小时内重新打开应用可以继续编辑，恢复不会自动发送。清空、翻译成功或关闭保留会删除这份缓存。划词、实时转写、密钥和译文不属于手动输入草稿。[查看保存范围和安装方法](Docs/Upgrade.md)

### Android 1.1.0

使用 Android 10 或更新系统，升级使用同一签名的 APK。主页可以切换麦克风或内部声音，按需开启播报和悬浮。参见[安装、配置与设备验收](Android/README.md)。

### Windows 1.1.0

安装版已包含运行环境。先从托盘退出旧版，再运行 `FastTranslate-Setup-1.1.0-x64.exe`，确认更新当前用户的快捷方式。使用便携版时需另装 .NET 10 桌面运行时，解压完整发布包后运行 `FastTranslate.exe`。在主窗或托盘右键菜单中选「工具条」，再到其他应用拖选一段文字。点击「复制」「朗读」可在本机操作。配置百炼或兼容文本服务后，点击「翻译」「总结」「解释」可在原处查看结果。

从主窗或托盘打开「AI 同传」，选择麦克风、会议双路或系统声音，点击「开始同传」后音频会发送至百炼，文字会发送至选定的翻译服务。点击「悬浮字幕」可切换到置顶的上下双语视图，在两个视图中都能结束会话。

微信里要翻译同一条消息中的多行文字，可开启「高亮取词（OCR）」，连续拖选最多 10 行可见文字，核对识别结果后再点「翻译」。要复制多条独立消息，请使用微信自带的多选和复制。

「自动翻译」需单独确认，开启后拖选的文字可能直接发送到翻译服务并产生费用。若只想在主窗输入或粘贴，选「手动」并按 Ctrl + Enter 翻译。详见 [Windows 安装与隐私说明](Windows/README.md)和[实机验收方法](Windows/LiveChecks/README.md)。

### macOS 1.1.0

下载或自行打包后打开 DMG，把 FastTranslate 拖到「应用程序」。初次翻译如果出现授权提示，点「授权百炼密钥」并核对系统弹窗，完成后重试。取消授权不会清空输入。打开费用页或恢复草稿无需读取百炼密钥。

Mac 从菜单栏打开「文本翻译」。在 FastTranslate 窗口中，⌘1 打开文本翻译，⌘2 打开AI 同传，⌘3 打开会议记录，⌘, 打开设置。输入原文后按 ⌘↩ 翻译。

| 要做的事 | 设置位置 | 如何验证 |
| --- | --- | --- |
| 接入自有模型 | 设置 → 服务与模型 → 通用 API | 填写服务根地址、密钥和模型，保存后点「测试翻译」。模型列表不可用时可手动填入模型 ID |
| 使用百炼专用翻译 | 设置 → 服务与模型 → 阿里云百炼 | 保存北京地域密钥，选择 Flash 或 Plus 并测试 |
| 分开选用服务 | 设置 → 服务与模型 → 按任务选择服务 | 为总结、解释和追问选择通用 API 或百炼 Qwen Plus，点击「测试对话」。本机朗读可另选声音 |
| 比较模型 | 设置 → 模型评测 | 用 12 条固定例句核对术语、表情、数字和耗时。测试不会更改日常翻译服务。详见[文字与语音评测](Quality/README.md) |
| 调整划词 | 菜单栏直接切换，或设置 → 划词与快捷键 | 修改触发方式、工具条按钮和应用规则，使用非敏感样例检查普通选区和多选复制 |
| 配置术语 | 设置 → 风格与术语 | 新建一个配置，填写固定译法及保留原文的型号，再从文本翻译中选择 |
| 调整会议收音 | AI 同传 → 收音方式 / 识别与翻译 | 确认所选设备、音频去向和翻译服务后再开始。自定义识别地址使用 WSS，编辑后需保存 |

通用 API 地址示例为 `https://example.org/v1`，应用会追加 `/chat/completions` 和 `/models`。远端使用 HTTPS，开发时可使用本机回环 HTTP。请填写最终地址，应用拒绝请求重定向。更换地址需重新输入密钥。测试连接和模型评测会调用选中的服务，可能消耗额度。

Mac 0.9.5 将通用 API 和自定义语音识别密钥分别保存到本机钥匙串。升级时写入并回读成功后才清除当前应用偏好中的旧密钥。访问失败时请解锁钥匙串后重试，不要上传偏好文件。百炼沿用原来的钥匙串记录。回退到旧版后请核对地址，可能需要重新填写通用 API 和自定义语音识别密钥。

「风格与术语」支持导入 UTF-8 文本、制表符分隔的词对和应用导出的 JSON。每行填写一组，如 `扭矩 → torque` 可中英双向匹配，`控制器 ⇒ controller` 仅按指定方向使用。导入前可预览合并、去重或替换结果，修改配置前可撤销本次导入。用「本机试匹配」检查长词和冲突项。导出仅包含术语和保留词，分享前请检查人名和内部型号。

## 协作与验收

参阅[贡献与验收流程](CONTRIBUTING.md)，按平台记录测试环境和未验证项。

- [提交问题或需求](https://github.com/YihuiLu/FastTranslate-OSS/issues/new/choose) 时注明平台、版本、复现步骤和预期结果。请在模板中选择影响平台。涉及两端的术语和翻译质量问题可在同一条记录里跟踪，分别列出验收结果。
- 每个平台独立配置服务凭据。仓库不保存真实密钥、签名证书、录音和会议记录。反馈时请用脱敏样例。
- 安卓端的构建、模拟器和真机验收分开记录，详见 [设备验收](Android/README.md#设备验收)。桌面端涉及划词时，分别验证普通选区、可编辑文本原位替换和多选复制，确认工具条操作不干扰原应用。

## macOS 功能

- 在菜单栏「外观」或设置里切换浅色、深色和跟随系统。默认跟随系统，所有窗口共用并记住选择。
- 菜单栏直接切换自动划词、工具条或关闭默认触发，分应用规则可覆盖默认方式
- 菜单栏也可手动翻译所选文字或打开双栏文本翻译窗口，划词翻译的全局快捷键可在设置中启用
- 流式显示译文。完整返回后可复制、朗读，在支持的编辑框中还可替换原文。划词气泡里可单次反向重译或调整语气
- 工具条 / 操作条：翻译、总结、解释、复制、朗读（系统 TTS）
- 浮窗内继续提问：围绕选中内容多轮对话
- 支持自定义翻译配置，包含行业背景、语气、术语对照和保留词；划词、手动翻译及AI 同传共用，会议使用启动时所选配置。可填写仅供本机识别的人名和型号提示词
- 文本翻译支持自选目标语言（默认按整句判断中⇄英），@提及人名自动保留
- 翻译时默认保留常见微信表情（如 [微笑]、[捂脸]）和 emoji 的顺序与数量。自动判断语种时忽略表情，纯表情消息直接在本机返回。普通方括号内容仍按正文翻译，图片贴纸不在识别范围内
- 可按应用设置自动翻译、显示工具条或禁用
- 支持任意 OpenAI 兼容 API（DeepSeek、Kimi、OpenAI……），可拉取模型列表并测试连接
- 菜单栏「翻译服务」可切换通用 API、百炼 Qwen-MT Flash 或 Plus，用于划词、手动翻译和AI 同传译文。总结、解释及追问可独立选择通用 API 或百炼 Qwen Plus
- 通用 API、自定义语音接口及密钥需显式保存。按 Esc 或点击空白处关闭划词气泡，标题栏可拖动
- 公开测试版提供本地 Whisper。自行构建并包含 Qwen 运行时的 macOS 26.2 及以上 Apple Silicon 版本默认使用本地 Qwen3-ASR 0.6B（MLX GPU，约 713 MB）。亦可选 Whisper Base、Small 或 Large Turbo。本地识别模式的音频留在设备上
- Qwen 在独立进程运行，失败时可切换到已下载的 Whisper。Whisper 在 Apple Silicon 上可优先使用 Metal，或在字幕设置中选择 CPU
- 本地模型在启动字幕时加载。尾段音频识别完毕、启动取消或启动失败时会卸载模型
- 说话过程中显示临时原文。Qwen 以及使用 Metal 的 Whisper Base、Small 约 1.4 秒即可尝试首次识别
- 字幕支持百炼 Qwen3-ASR 实时识别和自定义兼容接口。开始线上识别后，会话音频会发送到选定的识别服务。遇到临时网络故障按 1、2、4 秒的间隔重试，恢复时补发最近 5 秒内尚未发送的声音。长时间断线可能缺句，鉴权失败、欠费或额度耗尽会直接提示
- 「长句预译」和「上下文翻译」默认开启，可在字幕启动页或设置中分别关闭。预译会增加翻译请求，停顿后用定稿重新翻译。预译结果不写入会议记录。识别中断时可用的草稿标为未定稿，不参与翻译和总结
- 本机识别和线上识别都会将文字发给所选翻译服务。启用上下文时，最多带上同一服务、同一会话最近 90 秒内的 3 条已译句对，每侧不超过 240 个字符。中英混说时参考识别语种，按方向匹配术语
- 在线会议采集麦克风与系统声音并本地混音；面对面模式只使用麦克风，视频与媒体模式只采集电脑声音
- 字幕设置页可选择输入麦克风，默认优先使用 MacBook 内置麦克风。「室内降噪」默认开启，在麦克风信号混入会议系统声音前处理低频轰鸣和稳定底噪，适用于本地及线上识别。「自动增益」默认开启，最多提升约 12 dB，不修改系统音量
- 字幕主窗可查看输入电平、增益和「质量统计」。会议记录保留识别异常、重连、翻译耗时等统计和重复内容折叠前的原文。没有标准答案的会议无法据此计算识别准确率
- 主窗和悬浮窗可相互切换，保留同一场会话。打开字幕窗口时显示 Dock 图标，关掉后可从菜单栏重新打开。两种窗口和菜单栏都能启停字幕
- 主窗口可切换双栏和单栏。悬浮窗上方显示原文，下方显示译文，可调整字号及背景不透明度。支持四边和四角缩放、滚动历史和自动跟随最新
- 连续 10 分钟未识别到说话时自动结束同传，记录按本场保存选项处理。字幕启动页或设置中可选 1、5、10、15、30 分钟或关闭。停止前 30 秒可点「继续收听」重新计时
- 可自动保存或在会话结束后手动保存原文、译文到本机。搜索原文和译文，筛选待核对片段，按当前配置补译失败的发言，导出 Markdown。总结覆盖整场定稿发言，不受搜索筛选影响。长会议分段整理后合并，会产生多次调用。取消或失败保留原总结

## 构建与安装

以下命令面向 macOS，需要 Python 3.9 或更高版本。打包前先阅读[签名身份与分发限制](Docs/Signing.md)。

构建公开测试版的精简 DMG，在 Apple 芯片设备上运行 `bash Scripts/package_macos.sh --public-beta`。输出在 `build/public-beta/`，不捆绑 Python、Qwen 运行时或模型权重。

构建供本机使用的完整版本，运行以下命令。

```bash
bash Scripts/package_macos.sh
```

生成 ZIP 和 DMG，自动验证安装盘可挂载、应用签名、执行文件与安装目录链接，再生成校验值。仅需 ZIP 时运行 `bash Scripts/bundle.sh`。

构建需要 Xcode 命令行工具。在 macOS 26.2 及以上的 Apple Silicon 设备打包时，还需要 [uv](https://docs.astral.sh/uv/getting-started/installation/) 获取固定版本的 Python 和 MLX 依赖。构建脚本将 Qwen 运行时装进 App，使用时可从字幕设置下载模型，无需另装 Python。较早的系统仍可使用本地 Whisper。

安装前核对下载来源、版本、校验值和签名身份。本地自签名构建与正式公证发行包的信任范围不同。

## 首次运行

- 使用划词时，从菜单栏的辅助功能提示进入系统设置授权。手动输入无需辅助功能权限。「文本翻译」底部可直接选择工具条、自动翻译或手动模式。
- 首次使用本地识别需下载所选模型。「线上识别」默认使用百炼 Qwen3-ASR Flash Realtime。已有自定义配置可继续使用原来的 WSS 服务、模型和独立密钥。[百炼实时识别协议](https://help.aliyun.com/zh/model-studio/qwen-asr-realtime-interaction-process)
- 面对面模式需要麦克风权限，视频与媒体需要系统音频录制权限，在线会议同时使用两者。使用电脑内置麦克风时请保持屏幕打开。

应用未运行时，可用 `open /Applications/FastTranslate.app --args --translate` 打开文本翻译。也可以传入 `--guide` 查看引导、`--estimate` 估算费用、`--captions` 打开 AI 同传或 `--records` 查看记录。`--start-captions` 会开始识别，附加 `--online-meeting` 可指定在线会议模式。

## 说明

- 划词通过辅助功能读取文字或选区范围。读取失败时，在「分应用划词」为该应用开启复制取词。拖选后显示已启用的动作，点击动作时才复制
- 本地构建可使用钥匙串中名为 "AITranslate Code Signing" 的证书。没有该证书时使用临时签名。正式发行脚本强制检查 Developer ID 与公证状态。
