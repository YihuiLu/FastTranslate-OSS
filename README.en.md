**English** / [简体中文](README.md) · [Install](Docs/Install.en.md) · [Gallery](Docs/Gallery.en.md) · [Costs](Docs/Pricing.en.md) · [Release](https://github.com/YihuiLu/FastTranslate-OSS/releases/tag/v1.2.0-beta.1)

# ![FastTranslate · Open-source live translation for macOS, Android and Windows](Docs/Media/hero-en.webp)

[Website](https://translate.maker3dtech.com/) · [30-second demo](https://translate.maker3dtech.com/fasttranslate-demo-2.mp4) · [Three-minute guide](https://translate.maker3dtech.com/guide/) · [Cost calculator](https://translate.maker3dtech.com/#prices) (in Chinese)

**FastTranslate is a free, open-source translation app.** Follow [meetings](#live-meeting-translation) and [videos](#live-video-subtitles) with bilingual captions, [talk face to face](#face-to-face-translation), [translate selected text](#translate-selected-text) and [look up what you agreed to](#meeting-transcripts-and-summaries).

**Local speech recognition is free on Mac and Windows.** In hybrid mode you pay only for online text translation, about **CNY 0.03 per hour**. Cloud recognition and translation on Mac, Windows or Android cost about **CNY 1.22 per hour** in our [Beijing example](Docs/Pricing.en.md). Connect directly with an API key from your provider and pay them for what you use. FastTranslate charges no subscription or markup.

**Get the 1.2.0 public beta**　[Mac · Apple silicon](https://github.com/YihuiLu/FastTranslate-OSS/releases/download/v1.2.0-beta.1/FastTranslate-macOS-1.2.0-arm64.dmg) · [Windows · x64](https://github.com/YihuiLu/FastTranslate-OSS/releases/download/v1.2.0-beta.1/FastTranslate-Setup-1.2.0-x64.exe) · [Android · APK](https://github.com/YihuiLu/FastTranslate-OSS/releases/download/v1.2.0-beta.1/FastTranslate-Android-1.2.0.apk)

**[Gitee mirror](https://gitee.com/yifeilu/FastTranslate-OSS) for mainland China**　[Mac · Apple silicon](https://gitee.com/yifeilu/FastTranslate-OSS/releases/download/v1.2.0-beta.1/FastTranslate-macOS-1.2.0-arm64.dmg) · [Windows · x64](https://gitee.com/yifeilu/FastTranslate-OSS/releases/download/v1.2.0-beta.1/FastTranslate-Setup-1.2.0-x64.exe) · [Android · APK](https://gitee.com/yifeilu/FastTranslate-OSS/releases/download/v1.2.0-beta.1/FastTranslate-Android-1.2.0.apk) · [SHA-256](https://gitee.com/yifeilu/FastTranslate-OSS/releases/download/v1.2.0-beta.1/SHA256SUMS.txt)

The interface is in Chinese. The Mac app is ad hoc signed and unnotarized. The Windows installer is unsigned. Check the [installation guide](Docs/Install.en.md) and [SHA-256 checksums](https://github.com/YihuiLu/FastTranslate-OSS/releases/download/v1.2.0-beta.1/SHA256SUMS.txt) before opening a download.

## What would eight hours of meetings cost?

Two one-hour calls a week for four weeks come to about **CNY 0.25** in hybrid mode or **CNY 9.76** in the cloud. If you have calls most workdays, see the 20-hour column.

![Monthly cost in CNY for 8 and 20 hours of bilingual captions. FastTranslate hybrid 0.25 and 0.64, cloud 9.76 and 24.40, Transync AI 39 and 75, Transpilot 59 and 139, XB Live Interpreter 69.80 and 119.70](Docs/Media/compare-en.svg)

These examples cover one month of English–Chinese captions for an individual in mainland China. We compare estimated API charges with monthly plans and top-ups that cover the same hours. We exclude trials, annual discounts and existing credits. Some plans include extras like voice interpretation and meeting notes. Features, latency and translation quality vary.

[Check the math and plans](Docs/Pricing.en.md) · [Transync AI](https://www.transyncai.com/zh/pricing/) · [Transpilot](https://transpilot.io/zh-cn/pricing) · [XB Live Interpreter](https://apps.apple.com/cn/app/%E5%B0%8F%E7%99%BD%E5%90%8C%E5%A3%B0%E4%BC%A0%E8%AF%91/id6807602149)

## Why hybrid mode costs less

Live captions take two steps. One model turns speech into text. A second translates it. In this example, transcription alone costs CNY 1.188 per hour in the cloud. Once you download Whisper on Mac or Windows and select **Local recognition / 本地识别**, the audio stays on your computer. **You only pay for text translation.**

![One hour of captions. Local transcription is free and cloud transcription costs CNY 1.188. Add CNY 0.0318 for text translation for estimated totals of 0.03 and 1.22](Docs/Media/price-en.svg)

Both examples use 12,000 input and 12,000 output tokens of [Qwen-MT Flash](https://help.aliyun.com/zh/model-studio/qwen-mt-flash) per hour. Cloud mode adds 3,600 seconds of [Qwen3-ASR Flash Realtime](https://help.aliyun.com/zh/model-studio/qwen3-asr-flash-realtime). Speech density, previews, context and retries affect usage. Estimates exclude hardware and summaries.

[Windows local speech and GPU](Docs/Install.en.md#use-whisper-on-windows) · [Set up Whisper on Mac](Docs/Install.en.md#use-whisper-on-mac) · [Watch the calculators](Docs/Gallery.en.md#pricing) · [Try the offline sample](#your-first-session)

## Features by platform

| Feature | Mac | Windows | Android |
| --- | --- | --- | --- |
| Live meetings | Mic and system audio together | Mic and system audio together | Mic or internal audio |
| Live video and floating captions | Yes | Yes | When the player permits capture |
| Face-to-face and typed translation | Yes | Yes | Yes |
| Local speech recognition | Whisper · Metal | Whisper · Vulkan or CPU | Unavailable |
| Hybrid mode | Yes | Yes | Unavailable |
| Transcribe locally and translate after the session | — | Yes | — |
| Translate, summarize, explain, copy or read a selection | Yes | Yes | Unavailable |
| Search and export transcripts | Yes | Yes | Yes |
| Text providers, sample comparisons and cost estimates | Yes | Yes | Yes |

**New in 1.2.0 on Windows.** Download Whisper Base to try local recognition with Vulkan GPU acceleration or CPU. Once downloaded, recognition needs no API credits. Translation still uses your provider.

We recommend Alibaba Cloud Model Studio in Beijing. One key covers both cloud speech and text translation. You can also use DeepSeek, SiliconFlow or a compatible Chat Completions endpoint for text. [See all three settings screens](Docs/Gallery.en.md#choose-a-translation-plan-in-120) · [Setup guide](Docs/Install.en.md#try-a-conversation)

## Live meeting translation

**Shipping Friday or arriving Friday?** The one word you missed on a call can shift a delivery date by days. Check the original next to the translation. On Mac and Windows, meeting mode picks up your microphone and computer audio together. On Mac, you can also give each translation direction its own column.

![Mac captions fill in as the buyer asks about Friday and the supplier confirms the first 100 units, then switch to two columns](Docs/Media/mac-live.gif)

*The clips show running apps with sample dialogue and translations. Timing has been edited for readability. Each device runs independently and keeps its own history.* [See the gallery and capture notes](Docs/Gallery.en.md)

## Live video subtitles

Watching a talk without subtitles? Choose system audio on your computer and turn on floating captions. Move the text away from a chart or hide the original to give the slides more room. Android can also capture audio from apps that allow it.

![Windows floating captions switch to a larger font and then a compact translation-only view](Docs/Media/windows-overlay.gif)

## Face-to-face translation

Put an Android phone between you, choose your languages and turn on the microphone. Take turns speaking and follow both sides of the conversation. You can listen to the translations or split the screen into originals and translations.

<p align="center">
  <a href="Docs/Media/android-live.gif"><img src="Docs/Media/android-live.gif" width="40%" alt="The Android app adds each line of a Chinese and English conversation as it is spoken"></a>
  &nbsp;&nbsp;
  <a href="Docs/Media/android-split.webp"><img src="Docs/Media/android-split.webp" width="40%" alt="The same exchange with original sentences at the top and translations below"></a>
</p>

## Translate selected text

Select a sentence in an email and click **Translate / 翻译** to see the translation next to it. The toolbar can also summarize, explain, copy or read text aloud. It works on Mac and Windows. On Windows, enable the toolbar in the main window or system tray first.

![In a sample email, selecting a request for a tracking number opens the five-action Mac toolbar and an inline Chinese translation](Docs/Media/mac-selection.gif)

## Meeting transcripts and summaries

The next morning, you remember someone mentioned a tracking number. Search for `tracking` in the saved Mac transcript to find the promise in both languages. Export the conversation as Markdown or ask your configured chat service for a summary.

![A saved Mac meeting with a sample summary, then a search for tracking that returns the relevant sentence](Docs/Media/mac-history.gif)

## Your first session

1. **Preview the captions.** Choose **Next line / 下一句** in the offline sample. It uses preset text and needs no microphone, network or key.
2. **Connect your account.** The app includes no API key or credits. Enter [your own Model Studio key for Beijing](https://www.alibabacloud.com/help/en/model-studio/get-api-key) under **Settings / 设置 → Translation plan / 翻译方案**. A compatible Chat Completions API also works for text translation.
3. **Choose an audio source.** On Mac or Windows, download Whisper, enable local recognition and choose Qwen-MT Flash for translation. All three platforms support cloud recognition. Check where your data will go, press **Start / 开始同传**, then **End / 结束同传** and save the transcript if you want to keep it.

Cloud speech recognition sends audio to your speech provider. Hybrid mode still needs an internet connection for translation. Your translation provider receives text, including previews and context when enabled. Get consent before you start. [Privacy](PRIVACY.md) · [Setup and troubleshooting](Docs/Install.en.md)

## Help improve FastTranslate

[Report a problem](https://github.com/YihuiLu/FastTranslate-OSS/issues/new/choose) with your platform, app version and a short example you can safely share. Keep keys, recordings and private conversations out of public issues. [Report security issues privately](SECURITY.md).

You can support development with a star, a test report or a contribution. Donations are currently disabled.

[Build from source](Docs/Build.md) · [Contribute](CONTRIBUTING.md) · [Apache 2.0](LICENSE) · [NOTICE](NOTICE) · [Third-party components](THIRD_PARTY_NOTICES.md)
