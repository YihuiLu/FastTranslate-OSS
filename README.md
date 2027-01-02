[English](README.en.md) / **简体中文** · [图集](Docs/Gallery.md) · [安装](Docs/Install.md) · [发布说明](https://github.com/YihuiLu/FastTranslate-OSS/releases/tag/v1.1.0-beta.1)

# ![FastTranslate · 开源 AI 同传，支持 macOS、Android 和 Windows](Docs/Media/hero-zh.webp)

**一小时双语同传，按[百炼北京区示例](#一小时的-122-元花在哪儿)估算约 1.22 元。** FastTranslate 是一款免费开源的 AI 同传工具。用自己的 API 密钥直连服务商，用多少付多少。我们不收会员费，也不在接口费上加价。

**下载 1.1.0 公开测试版**　[Mac · Apple 芯片](https://github.com/YihuiLu/FastTranslate-OSS/releases/download/v1.1.0-beta.1/FastTranslate-macOS-1.1.0-arm64.dmg) · [Windows · x64](https://github.com/YihuiLu/FastTranslate-OSS/releases/download/v1.1.0-beta.1/FastTranslate-Setup-1.1.0-x64.exe) · [Android · APK](https://github.com/YihuiLu/FastTranslate-OSS/releases/download/v1.1.0-beta.1/FastTranslate-Android-1.1.0.apk)

Mac 版使用临时签名，未经 Apple 公证。Windows 安装包未签名。首次安装请先看[安装教程](Docs/Install.md)，核对 [SHA-256 校验值](https://github.com/YihuiLu/FastTranslate-OSS/releases/download/v1.1.0-beta.1/SHA256SUMS.txt)。

## 周五发货，还是周五到货？

一场英文会议，可能只漏听了一个词，交货时间就差了好几天。FastTranslate 把原话和译文放在一起。听到 Friday，扫一眼原文，就知道对方说的是 ship 还是 arrive。

在 Mac 上，还可以把两个方向的对话分成左右两栏看。

![Mac 同传逐句显示周五发货和首批一百台的对话，随后切换为双栏](Docs/Media/mac-live.gif)

*画面来自三端实际运行的客户端。对话和译文使用演示样例，动图节奏经过剪辑。三台设备各自运行，数据不会自动同步。* [查看高清截图与采集说明](Docs/Gallery.md)

## 视频没字幕？把翻译悬在画面上

听英文课程、看海外发布会时，选择电脑的系统声音，打开悬浮字幕。想看清投影片上的图表，就把字幕挪到一边，调大字号，或者只留一行译文。

![Windows 悬浮字幕调整字号、切换极简模式并隐藏原文](Docs/Media/windows-overlay.gif)

## 面对面聊，把手机放在两个人中间

在 Android 上选好语言，打开麦克风。你说中文，对方说英语，手机会把双方的话译给彼此。想让对方听到译文，可以打开播报。也可以像右图这样，把原文和译文分开看。

<p align="center">
  <a href="Docs/Media/android-live.gif"><img src="Docs/Media/android-live.gif" width="40%" alt="Android 双语对话逐句出现，先显示识别中的文字，再显示定稿和译文"></a>
  &nbsp;&nbsp;
  <a href="Docs/Media/android-split.webp"><img src="Docs/Media/android-split.webp" width="40%" alt="Android 分屏模式，上方连续显示原文，下方显示对应译文"></a>
</p>

## 会后收到英文邮件，划一下就能看懂

选中一句话，点「翻译」，结果就出现在原文旁边。长邮件可以选「总结」，遇到不熟悉的术语可以点「解释」。工具条上还有复制和朗读。Mac 和 Windows 都能用，Windows 用户先从主窗或托盘开启「工具条」。

![在示例邮件中选中索要快递单号的英文，Mac 五项工具条和译文气泡依次出现](Docs/Media/mac-selection.gif)

## 昨天答应客户的事，今天还能查到

只记得对方提过单号？打开 Mac 上保存的会议，搜 `tracking`，就能找到那句原话和译文。也可以生成会后总结，或把双语记录导出成 Markdown。

![Mac 会议记录展示示例总结，输入 tracking 后找到索要单号的原话](Docs/Media/mac-history.gif)

## 一小时的 1.22 元花在哪儿？

偶尔接一通十分钟的跨国电话，值得为它买一个月的会员吗？用自己的账户接入，哪怕只开这一次，也能按实际用量付费。**还没填密钥，也可以先算算价格。**

![百炼北京区一小时费用估算，语音识别 1.188 元，文字翻译 0.0318 元，软件加价 0 元，合计约 1.22 元](Docs/Media/price-zh.svg)

上图按百炼北京区的 [Qwen3-ASR Flash Realtime](https://help.aliyun.com/zh/model-studio/qwen3-asr-flash-realtime) 接收 3,600 秒音频、[Qwen-MT Flash](https://help.aliyun.com/zh/model-studio/qwen-mt-flash) 翻译输入和输出各 12,000 Token 估算。按同样的用量比例，十分钟电话约 **0.20 元**，四小时培训约 **4.88 元**。地区、模型、预译、重试和实际用量都会影响账单。第三方网关可能另行收费。

[看看不同时长的费用](Docs/Gallery.md#费用估算) · [查看单价和计算过程](Docs/Services.md#费用估算)

## 第一次用，可以先不配密钥

1. 打开新手引导里的离线示例，点「下一句」看看字幕效果。示例不收音、不联网。
2. 要翻译自己的对话，在「设置 → 服务与模型」填入[百炼北京地域的 API 密钥](https://help.aliyun.com/zh/model-studio/get-api-key)，分别测试语音识别和翻译。文字翻译也可以用自己的兼容接口。
3. 选好音源，点「开始同传」。聊完记得点「结束同传」，需要回看时保存记录。

线上识别会把声音发给识别服务商，线上翻译会把文字发给翻译服务商。Mac 公开版可以下载 Whisper，在本机识别语音。文字翻译仍可能联网。[隐私说明](PRIVACY.md) · [服务配置](Docs/Services.md) · [安装与恢复](Docs/Upgrade.md)

## 一起把它做好

遇到听错的词、别扭的译文，或者某个软件里划词没反应，欢迎[告诉我们](https://github.com/YihuiLu/FastTranslate-OSS/issues/new/choose)。请写明系统、版本和能复现问题的脱敏例句。请勿上传密钥、真实录音或私人聊天。[安全问题请私下报告](SECURITY.md)。

[Mac 使用指南](Docs/macOS.md) · [Windows](Windows/README.md) · [Android](Android/README.md) · [源码构建](Docs/Build.md) · [参与贡献](CONTRIBUTING.md) · [Apache 2.0](LICENSE) · [项目声明](NOTICE) · [第三方组件](THIRD_PARTY_NOTICES.md)
