[English](README.en.md) / **简体中文** · [安装](Docs/Install.md) · [演示](Docs/Gallery.md) · [费用对比](Docs/Pricing.md) · [版本](https://github.com/YihuiLu/FastTranslate-OSS/releases/tag/v1.3.1-beta.1)

# FastTranslate · 免费开源的多语言 AI 同传软件

法国同事说法语，你用日语答，双方都能看到原话和译文。多人开会时，可以把不同语言的发言统一译成中文。看外语网课能开悬浮字幕，读邮件可以在电脑上划词翻译。

**Mac、Windows、Android 均可自由配对。** 百炼线上方案覆盖 26 种语音语言（粤语另列，共 27 个入口），文字翻译有 92 个选项，含简繁体等变体。[查一对语言能怎么用](https://translate.maker3dtech.com/#languages) · [语种分级和实测限制](Docs/Languages.md)

**[AI 会议同传](#ai-会议同传)　·　[视频即时翻译](#视频即时翻译)　·　[面对面翻译](#面对面翻译)　·　[划词翻译](#划词翻译)**

[15 秒快看](https://translate.maker3dtech.com/fasttranslate-130-15s.mp4)　·　[40 秒完整版](https://translate.maker3dtech.com/fasttranslate-130-full.mp4)（均为中文旁白）　·　[三分钟上手](https://translate.maker3dtech.com/guide/)　·　[产品官网](https://translate.maker3dtech.com/)

**软件免费，线上服务按量付费。** 用自己申请的 API 密钥直连服务商，FastTranslate 不收会员费，也不加价。按[百炼北京区示例用量](Docs/Pricing.md)估算，Mac 和 Windows 用混合模式（本地识别、线上翻译）约 **0.03 元/小时**。Mac、Windows 和 Android 都能用全云端模式，约 **1.22 元/小时**。[按会议时长算一算](https://translate.maker3dtech.com/#prices)

[下载公开测试版](#下载公开测试版)　·　[对比三端功能](#三端功能完成度)　·　[看看一个月花多少](#每周两场会一个月多少钱)

![FastTranslate 在 Mac、Android 和 Windows 上逐句显示同一段会议的原文和译文](Docs/Media/hero-zh.webp)

## 下载公开测试版

| 适用设备 · 1.3.1 | GitHub 下载 | [Gitee 国内备用](https://gitee.com/yifeilu/FastTranslate-OSS) |
| --- | --- | --- |
| Mac · Apple 芯片，macOS 13.3+ | [DMG](https://github.com/YihuiLu/FastTranslate-OSS/releases/download/v1.3.1-beta.1/FastTranslate-macOS-1.3.1-arm64.dmg) | [DMG](https://gitee.com/yifeilu/FastTranslate-OSS/releases/download/v1.3.1-beta.1/FastTranslate-macOS-1.3.1-arm64.dmg) |
| Windows 11 x64 | [EXE](https://github.com/YihuiLu/FastTranslate-OSS/releases/download/v1.3.1-beta.1/FastTranslate-Setup-1.3.1-x64.exe) | [EXE](https://gitee.com/yifeilu/FastTranslate-OSS/releases/download/v1.3.1-beta.1/FastTranslate-Setup-1.3.1-x64.exe) |
| Android 10+ | [APK](https://github.com/YihuiLu/FastTranslate-OSS/releases/download/v1.3.1-beta.1/FastTranslate-Android-1.3.1.apk) | [APK](https://gitee.com/yifeilu/FastTranslate-OSS/releases/download/v1.3.1-beta.1/FastTranslate-Android-1.3.1.apk) |
| 文件校验 | [SHA-256](https://github.com/YihuiLu/FastTranslate-OSS/releases/download/v1.3.1-beta.1/SHA256SUMS.txt) | [SHA-256](https://gitee.com/yifeilu/FastTranslate-OSS/releases/download/v1.3.1-beta.1/SHA256SUMS.txt) |

**1.3.1 更新更省心。** 可先看更新说明，选立即更新、稍后提醒或跳过这版。同传期间暂缓安装。Mac 和 Windows 支持安装失败回退，Android 交给系统确认。从 1.3.0 升级仍按旧版提示完成本次安装。[升级与恢复](Docs/Upgrade.md) · [关闭自动检查和汇总计数](PRIVACY.md)

Mac 版使用临时签名，未经 Apple 公证。Windows 安装包未签名。首次安装请先看[安装教程](Docs/Install.md)，核对下载文件的 SHA-256 校验值。

## 开始第一场同传

1. **先看看字幕。** 打开新手引导的离线示例，点「下一句」。这是预设对话，不收音、不联网，无需密钥。
2. **连接服务。** 安装包不含 API 密钥或赠送额度。第一次使用，建议按「设置 → 翻译方案」的引导填入[自己申请的百炼北京区密钥](https://help.aliyun.com/zh/model-studio/get-api-key)，一把密钥就能用线上识别和翻译。文字翻译也可以接入[兼容接口](Docs/Services.md#兼容接口)。
3. **用麦克风试一句。** 打开「AI 同传」，选择麦克风和中英互译，点「开始同传」。说一句「会议改到下午三点」，看看译文里的时间对不对。点「结束同传」，确认收音停止，按需保存[会议记录](#会议记录与总结)。

正式会议请先征得参与者同意。线上识别会把音频发给识别服务。Mac 和 Windows 可用 [Whisper 本地识别](#混合模式为什么便宜)，让音频留在电脑上。混合模式仍需联网，文字会发给翻译服务，包括启用的预译和上下文。[隐私说明](PRIVACY.md) · [服务配置](Docs/Services.md) · [升级与恢复](Docs/Upgrade.md)

## AI 会议同传

| 想做什么 | 选择模式 | 例子 |
| --- | --- | --- |
| 两个人轮流说 | 双向对话 | 日语 ⇄ 法语，按说话人使用的语言自动换方向 |
| 只听讲解 | 单向翻译 | 西班牙语 → 韩语，输入语种固定 |
| 一场会听多种语言 | 多语会议 | 自动识别每段发言，统一显示为选定的译文 |

![Windows 实测日法双向同传，使用合成语音，双方约定明天下午三点开会](Site/assets/language-pair.webp)

双向对话要求两边都能识别语音。单向和多语会议可以选文字目标。不同语言的识别率会有差异，短句、重叠发言、方言和专名请复核原文。

**线上开会和现场讨论，都能实时看双语字幕。** 线上开会时，Mac 和 Windows 可以同时收听电脑声音和麦克风。大家坐在同一间会议室里，选麦克风就行。

客户谈到交期和数量时，对照原话核对「周五发货」「首批 100 台」这些细节。Mac 还可以把双方的发言分成两栏看。

![Mac 同传逐句显示周五发货和首批一百台的对话，随后切换为双栏](Docs/Media/mac-live.gif)

*演示来自实际运行的客户端，使用预设对话和译文。动图调整过节奏，三台设备各自运行，记录不会跨端同步。* [查看三端截图和采集说明](Docs/Gallery.md)

## 视频即时翻译

外语网课没有中文字幕？在电脑上选择系统声音，打开悬浮字幕，让译文跟着视频走。遇到图表，把字幕拖到旁边，或切换成只看译文。Android 也能翻译允许采集内部声音的应用。

![Windows 悬浮字幕调整字号、切换极简模式并隐藏原文](Docs/Media/windows-overlay.gif)

## 面对面翻译

旅行时问路，或在展会上和海外客户聊产品，把 Android 手机放在两个人中间，选好语言，打开麦克风。两个人轮流说，屏幕逐句显示双方的话和译文。也可以打开译文播报，或分屏看原文和译文。

<p align="center">
  <a href="Docs/Media/android-live.gif"><img src="Docs/Media/android-live.gif" width="40%" alt="Android 双语对话逐句出现，先显示识别中的文字，再显示定稿和译文"></a>
  &nbsp;&nbsp;
  <a href="Docs/Media/android-split.webp"><img src="Docs/Media/android-split.webp" width="40%" alt="Android 分屏模式，上方连续显示原文，下方显示对应译文"></a>
</p>

## 划词翻译

读外文邮件或网页时，选中一句，点「翻译」，直接在原文旁边看译文。长邮件点「总结」，遇到生词点「解释」。工具条还能复制和朗读。Mac 和 Windows 都支持划词，Windows 请先在主窗或托盘开启「工具条」。

![在示例邮件中选中索要快递单号的英文，Mac 五项工具条和译文气泡依次出现](Docs/Media/mac-selection.gif)

## 会议记录与总结

昨天答应发快递单号，今天想再核对一下？在 Mac 保存的双语记录里搜 `tracking`，就能找到那句原话。还可以导出 Markdown，或调用配置的对话服务生成会议总结。

![Mac 会议记录展示示例总结，输入 tracking 后找到索要单号的原话](Docs/Media/mac-history.gif)

## 每周两场会，一个月多少钱？

每周两场，每场一小时，四周下来，混合模式的接口费约 **0.25 元**，全云端约 **9.76 元**。每月开会 20 小时的话，两种模式分别约 **0.64 元** 和 **24.40 元**。

![每月 8 小时和 20 小时双语字幕费用，混合模式约 0.25 和 0.64 元，全云端约 9.76 和 24.40 元，同言翻译 39 和 75 元，Transpilot 59 和 139 元，小白同声传译 69.80 和 119.70 元](Docs/Media/compare-zh.svg)

按中国大陆个人用户单月中英双语字幕比较。FastTranslate 估算接口费，其他产品按能覆盖该时长的月卡和加购包计算，未抵扣试用、年付优惠或已有余额。部分套餐还含语音同传、会议纪要等服务。图中只比较支出，各产品的功能、延迟和翻译质量会有差异。

[查看套餐组合与计算过程](Docs/Pricing.md) · [同言翻译](https://www.transyncai.com/zh/pricing/) · [Transpilot](https://transpilot.io/zh-cn/pricing) · [小白同声传译](https://apps.apple.com/cn/app/%E5%B0%8F%E7%99%BD%E5%90%8C%E5%A3%B0%E4%BC%A0%E8%AF%91/id6807602149)

## 混合模式为什么便宜？

同传要先把声音转成文字，再翻译文字。按下面的例子，一小时里光是线上语音识别就要 1.188 元。在 Mac 或 Windows 上下载 Whisper 并开启本地识别后，**音频留在电脑上，只需为线上文字翻译付费**。

![一小时费用拆分。本地识别 0 元或云端识别 1.188 元，加上文字翻译 0.0318 元，分别约为 0.03 元和 1.22 元](Docs/Media/price-zh.svg)

两种模式都按百炼 [Qwen-MT Flash](https://help.aliyun.com/zh/model-studio/qwen-mt-flash) 每小时输入、输出各 12,000 Token 估算。全云端另计 [Qwen3-ASR Flash Realtime](https://help.aliyun.com/zh/model-studio/qwen3-asr-flash-realtime) 的 3,600 秒音频。实际用量会随语速、预译、上下文和重试变化。未计设备开销或会后总结。

[Windows 本地识别与 GPU](Docs/Install.md#在-windows-上使用本地识别) · [在 Mac 开启本地识别](Docs/macOS.md#用-whisper-在本机识别) · [看三端费用估算演示](Docs/Gallery.md#费用估算) · [先试离线示例](#开始第一场同传)

## 三端功能完成度

| 功能 | Mac | Windows | Android |
| --- | --- | --- | --- |
| AI 会议同传 | 麦克风和系统声音 | 麦克风和系统声音 | 单选麦克风或内部声音 |
| 视频即时翻译、悬浮字幕 | 支持 | 支持 | 播放应用需允许采集 |
| 面对面翻译、手动输入 | 支持 | 支持 | 支持 |
| 语音模式 · 百炼 | 双向 / 单向 / 多语 | 双向 / 单向 / 多语 | 双向 / 单向 / 多语 |
| 文字语言选项 · Qwen-MT Flash | 92 | 92 | 92 |
| 本地语音识别 | Whisper · Metal | Whisper · Vulkan 或 CPU | 暂无 |
| 混合模式 | 支持 | 支持 | 暂无 |
| 仅转写、会后补译 | — | 支持 | — |
| 划词翻译、总结、解释、复制、朗读 | 支持 | 支持 | 暂无 |
| 记录搜索与导出 | 支持 | 支持 | 支持 |
| 多服务商文字翻译、试译对比、费用估算 | 支持 | 支持 | 支持 |

**Windows 本地识别。** 先试 Whisper Base。支持 Vulkan 的电脑可以用 GPU 加速，也可以用 CPU。下载模型后识别语音无需购买接口额度，翻译文字仍需配置服务。

三端都推荐从**百炼北京区**开始，一把密钥即可完成线上识别和翻译。也可以把文字交给 DeepSeek、硅基流动或自己的兼容接口。[看三端设置实图](Docs/Gallery.md#120-选翻译方案) · [查看服务商配置与试译方法](Docs/Services.md)

## 一起把它做好

听错了一个词、译文读着别扭，或者划词没反应？欢迎[告诉我们](https://github.com/YihuiLu/FastTranslate-OSS/issues/new/choose)。请附上系统、版本和脱敏例句，别上传密钥、真实录音或私人聊天。[安全问题请私下报告](SECURITY.md)。

想支持开发？欢迎给项目点星、提交测试结果，或把[功能海报](Site/assets/poster-features.jpg)和[费用对比图](Site/assets/poster-costs.jpg)分享给用得上的朋友。打赏入口暂未开放。

[Mac 使用指南](Docs/macOS.md) · [Windows](Windows/README.md) · [Android](Android/README.md) · [源码构建](Docs/Build.md) · [参与贡献](CONTRIBUTING.md) · [Apache 2.0](LICENSE) · [项目声明](NOTICE) · [第三方组件](THIRD_PARTY_NOTICES.md)
