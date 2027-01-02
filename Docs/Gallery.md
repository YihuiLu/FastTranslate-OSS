[English](Gallery.en.md) / **简体中文** · [项目首页](../README.md) · [费用对比](Pricing.md) · [下载安装](Install.md)

# 同一段对话，在三种设备上怎么看？

客户问周五能不能发第一批货。供应商确认首批 100 台已经备好，答应发货后把快递单号发过去。下面用这段对话展示三端的使用方式，点击静态图可以放大查看。

## 1.3.0 选择语言组合

下面另外用日法交流举例。双向对话选两种语音，多语会议只选一个目标。[查看语种和限制](Languages.md)。

| Mac · 多语会议 | Windows · 日法双向 |
| --- | --- |
| ![Mac 在独立测试配置中选择多语会议](../Site/assets/mac-meeting.webp) | ![Windows 双向对话语言选择](../Site/assets/language-setup.webp) |

<p align="center"><img src="../Site/assets/android-pair.webp" width="32%" alt="Android 模拟器中的日法双向对话选择器"></p>

## 1.2.0 选翻译方案

| Mac · 混合模式 | Windows · 本地识别 |
| --- | --- |
| [![Mac 在翻译方案中选中混合模式，显示 Whisper Base 和百炼 Qwen-MT Flash](Media/mac-hybrid.webp)](Media/mac-hybrid.webp) | [![Windows 选择本地识别，GPU 优先，提供模型下载和导入](Media/windows-local.webp)](Media/windows-local.webp) |

<p align="center"><a href="Media/android-plan.webp"><img src="Media/android-plan.webp" width="34%" alt="Android 翻译方案，可选百炼、DeepSeek、硅基流动或自定义接口"></a></p>

桌面版可以把声音留在电脑上。Android 采用线上语音识别，也能单独更换文字翻译服务。[配置指南](Services.md)

本节截图来自 1.2.0 的独立测试环境，Windows 使用原生界面渲染，Android 使用模拟器。以下对话演示沿用 1.1.0，部分设置入口已变化。

## Mac

**AI 会议同传**可以用单栏按时间顺序读，双栏把英译中和中译英分开，双方的发言更容易对照。[看字幕逐句出现，再切到双栏](Media/mac-live.gif)

| 按发言顺序看 | 按翻译方向看 |
| --- | --- |
| ![Mac 深色主窗连续显示四句对话和译文](Media/mac-conversation.webp) | ![双栏左侧为英译中，右侧为中译英](Media/mac-parallel.webp) |

收到跟进邮件，用**划词翻译**选中索要快递单号的那一句，就能在旁边读到译文。[看完整划词过程](Media/mac-selection.gif)

| 选中文字后出现五项操作 | 点击翻译后原地显示结果 |
| --- | --- |
| ![划词工具条有翻译、总结、解释、复制和朗读](Media/mac-select-toolbar.webp) | ![示例邮件旁显示中文译文，可复制和继续追问](Media/mac-select-result.webp) |

打开**会议记录与总结**，核对交货时间和数量。[看如何搜索 tracking](Media/mac-history.gif)

| 双语记录 | 会后总结示例 |
| --- | --- |
| ![Mac 按时间显示四句发言和译文](Media/mac-record.webp) | ![发货时间和后续安排的示例总结显示在原始发言上方](Media/mac-summary.webp) |

## Windows

说话时能看到正在识别的文字，定稿后译文紧跟着出现。只想看中文或英文译文时，可以隐藏原文。

![Windows 同传逐句显示原话和翻译，随后切换到仅显示译文](Media/windows-live.gif)

| 浅色主窗 | 深色主窗 |
| --- | --- |
| ![Windows 浅色主题同传对话](Media/windows-main.webp) | ![Windows 深色主题下的同一段对话](Media/windows-main-dark.webp) |

看课程时，用**视频即时翻译**把字幕悬在画面上。

| 悬浮窗 | 极简模式 |
| --- | --- |
| ![浅色悬浮字幕带有字号和透明度控制](Media/windows-light.webp) | ![深色极简悬浮窗显示发货后补单号的承诺](Media/windows-minimal.webp) |

[看悬浮窗切换效果](Media/windows-overlay.gif) · [Windows 设置与使用](../Windows/README.md)

## Android

用**面对面翻译**时选麦克风。看视频时可以切到内部声音，前提是播放应用允许采集。左图是应用内置的离线示例，用来熟悉操作，不收音。另两张展示发货对话。

| 离线示例 | 逐句对照 | 深色主题 |
| --- | --- | --- |
| ![Android 内置的测试与续航对话，点击下一句可继续预览](Media/android-sample.webp) | ![手机上四句双语发言和输入音量指示](Media/android-conversation.webp) | ![夜间使用的深色对话页面](Media/android-dark.webp) |

<p align="center">
  <a href="Media/android-live.gif"><img src="Media/android-live.gif" width="40%" alt="中英文逐词识别，逐句定稿"></a>
  &nbsp;&nbsp;
  <a href="Media/android-split.webp"><img src="Media/android-split.webp" width="40%" alt="分屏模式下，上方连续展示原文，下方展示译文"></a>
</p>

## 费用估算

**Mac** 上按相同的 60 分钟用量试算。勾选「本地识别」后，识别费变为 0 元，文字翻译费不变。实际使用请到「AI 同传」里[选择本地识别](macOS.md#用-whisper-在本机识别)。

![Mac 试算从云端识别切换至本地识别，合计由约 1.22 元变成 0.03 元](Media/mac-cost.gif)

**Windows 和 Android** 上可以把十分钟电话改成四小时培训，看看两笔费用分别是多少。三端试算都不发起付费请求，也不会修改同传设置。[查看单价和三款同传软件的费用对比](Pricing.md)

![Windows 费用估算器改变收音时长，识别和翻译费用跟着变化](Media/windows-cost.gif)

[Windows 一小时费用明细](Media/windows-cost.webp) · [Android 一小时费用明细](Media/android-cost.webp)

<p align="center">
  <a href="Media/android-cost.gif"><img src="Media/android-cost.gif" width="40%" alt="在 Android 费用估算页拖动时长滑块或选择预设时长"></a>
</p>

## 素材是怎么拍的

- 原有演示画面来自 FastTranslate 1.1.0 在 macOS、Windows 11 和 Android 模拟器上运行的客户端界面。首图把三端截图排在一起，各设备独立运行，不会跨端同步会议。
- 为保护隐私，演示使用预设的双语对话、示例总结和模拟音量，直接交给客户端界面显示。划词背景是示例邮件。素材不含真实客户信息、密钥或私人会议内容。
- Android 离线示例截图和费用录屏来自公开测试版。Mac 费用动图截取了原生估算器在勾选前后的两个状态。其他动图由客户端在不同状态下的截图按顺序合成，节奏为方便阅读做过调整。演示不能用来判断识别准确率、实际延迟或真实账单。

[下载体验](Install.md) · [返回首页](../README.md)
