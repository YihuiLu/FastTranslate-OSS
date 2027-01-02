**English** / [简体中文](README.md) · [Install](Docs/Install.en.md) · [Gallery](Docs/Gallery.en.md) · [Costs](Docs/Pricing.en.md) · [Release](https://github.com/YihuiLu/FastTranslate-OSS/releases/tag/v1.3.1-beta.1)

# FastTranslate · Free, open-source AI translation with live captions

Speak Japanese and let your colleague reply in French. Both of you see the original words and the translation. Follow a multilingual meeting in one language, add captions to a lecture or translate a sentence in an email on your computer.

**On Mac, Windows and Android.** Choose any pair from 26 spoken languages via Alibaba Cloud, with Cantonese listed separately for 27 speech options. Qwen-MT Flash offers 92 text options, including writing variants. [Check a pair (Chinese)](https://translate.maker3dtech.com/#languages) · [Language tiers and test limits](Docs/Languages.md)

**[Live meeting translation](#live-meeting-translation) · [Live video subtitles](#live-video-subtitles) · [Face-to-face translation](#face-to-face-translation) · [Translate selected text](#translate-selected-text)**

[15-second preview](https://translate.maker3dtech.com/fasttranslate-130-15s.mp4) · [40-second demo](https://translate.maker3dtech.com/fasttranslate-130-full.mp4) · [Three-minute guide](https://translate.maker3dtech.com/guide/) · [Website](https://translate.maker3dtech.com/)

Both videos have Mandarin narration. The app and website are in Chinese. For setup in English, see the [installation guide](Docs/Install.en.md).

**The app is free. You pay your provider directly for online services.** Connect with your own API key. FastTranslate charges no subscription or markup. In our [Beijing pricing example](Docs/Pricing.en.md), hybrid mode (local transcription and online translation) costs about **CNY 0.03/hour** on Mac and Windows. Cloud transcription and translation cost about **CNY 1.22/hour** on all three platforms. [Estimate your costs](https://translate.maker3dtech.com/#prices)

[Download the public beta](#download-the-public-beta) · [Compare platforms](#features-by-platform) · [Compare monthly costs](#what-would-eight-hours-of-meetings-cost)

![FastTranslate shows the same meeting in two languages on Mac, Android and Windows](Docs/Media/hero-en.webp)

## Download the public beta

| Supported devices · 1.3.1 | GitHub | [Gitee mirror for mainland China](https://gitee.com/yifeilu/FastTranslate-OSS) |
| --- | --- | --- |
| Mac · Apple silicon, macOS 13.3+ | [DMG](https://github.com/YihuiLu/FastTranslate-OSS/releases/download/v1.3.1-beta.1/FastTranslate-macOS-1.3.1-arm64.dmg) | [DMG](https://gitee.com/yifeilu/FastTranslate-OSS/releases/download/v1.3.1-beta.1/FastTranslate-macOS-1.3.1-arm64.dmg) |
| Windows 11 x64 | [EXE](https://github.com/YihuiLu/FastTranslate-OSS/releases/download/v1.3.1-beta.1/FastTranslate-Setup-1.3.1-x64.exe) | [EXE](https://gitee.com/yifeilu/FastTranslate-OSS/releases/download/v1.3.1-beta.1/FastTranslate-Setup-1.3.1-x64.exe) |
| Android 10+ | [APK](https://github.com/YihuiLu/FastTranslate-OSS/releases/download/v1.3.1-beta.1/FastTranslate-Android-1.3.1.apk) | [APK](https://gitee.com/yifeilu/FastTranslate-OSS/releases/download/v1.3.1-beta.1/FastTranslate-Android-1.3.1.apk) |
| Checksums | [SHA-256](https://github.com/YihuiLu/FastTranslate-OSS/releases/download/v1.3.1-beta.1/SHA256SUMS.txt) | [SHA-256](https://gitee.com/yifeilu/FastTranslate-OSS/releases/download/v1.3.1-beta.1/SHA256SUMS.txt) |

**Updating in 1.3.1.** Read the release notes, update now, ask for a reminder, or skip a release. Installation waits until interpreting ends. Desktop builds support rollback on installation failure. Android opens the system confirmation screen. Follow the previous installer instructions for the first upgrade from 1.3.0. [Turn off automatic checks and aggregate counts](PRIVACY.md).

The Mac app is ad hoc signed and unnotarized. The Windows installer is unsigned. Follow the [installation guide](Docs/Install.en.md) to verify the SHA-256 checksum before opening your download.

## Your first session

1. **Preview the captions.** Choose **Next line / 下一句** in the offline sample. It uses preset text and needs no microphone, network or key.
2. **Connect a provider.** The app includes no API key or credits. For an easy start, open **Settings / 设置 → Translation plan / 翻译方案** and follow the prompts to enter [your own Alibaba Cloud Model Studio key for Beijing](https://www.alibabacloud.com/help/en/model-studio/get-api-key). One key covers both speech recognition and translation. You can also connect a compatible Chat Completions endpoint for text.
3. **Try the microphone.** Open **Live translation / AI 同传**, choose the microphone and English–Chinese translation, then press **Start / 开始同传**. Say “The meeting has moved to 3 p.m.” and check the time in the translation. Press **End / 结束同传**, check that recording has stopped and save the [transcript](#meeting-transcripts-and-summaries) if you want to keep it.

Get consent before using FastTranslate in a meeting. Cloud speech recognition sends audio to your provider. On Mac and Windows, [local recognition with Whisper](#why-hybrid-mode-costs-less) keeps audio on your computer. Hybrid mode still sends text to your translation provider, including previews and context when enabled. [Privacy](PRIVACY.md) · [Setup and troubleshooting](Docs/Install.en.md)

## Live meeting translation

| What you need | Mode | Example |
| --- | --- | --- |
| Take turns speaking | Two-way conversation | Japanese ⇄ French, switching direction for each turn |
| Follow a single speaker | One-way translation | Spanish → Korean with a fixed input language |
| Follow several speakers | Multilingual meeting | Detect each utterance and translate into one chosen language |

![Windows translates Japanese and French both ways in a test with synthesized speech](Site/assets/language-pair.webp)

Two-way conversations require speech recognition on both sides. In the other modes, select a text target. Check names and numbers against the original, particularly with short or overlapping speech.

**On a video call**, meeting mode on Mac and Windows picks up your microphone and computer audio together. **In a meeting room**, choose just the microphone.

Check dates and quantities against the original words as you go. In this call the buyer asks about shipping on Friday and the supplier confirms that the first 100 units are ready. On Mac you can also give each translation direction its own column.

![Mac captions fill in as the buyer asks about Friday and the supplier confirms the first 100 units, then switch to two columns](Docs/Media/mac-live.gif)

*The clips show running apps with sample dialogue and translations. Timing has been edited for readability. Each device runs independently and keeps its own history.* [See the gallery and capture notes](Docs/Gallery.en.md)

## Live video subtitles

Watching a lecture without subtitles? Choose system audio on your computer and turn on floating captions. Drag them away from a chart or show just the translation to give the slides more room. Android can also capture audio from apps that allow it.

![Windows floating captions switch to a larger font and then a compact translation-only view](Docs/Media/windows-overlay.gif)

## Face-to-face translation

Asking for directions or talking to a customer at a trade show? Put an Android phone between you, choose your languages and turn on the microphone. Take turns speaking and follow the conversation in both languages. You can listen to the translations or split the screen into originals and translations.

<p align="center">
  <a href="Docs/Media/android-live.gif"><img src="Docs/Media/android-live.gif" width="40%" alt="The Android app adds each line of a Chinese and English conversation as it is spoken"></a>
  &nbsp;&nbsp;
  <a href="Docs/Media/android-split.webp"><img src="Docs/Media/android-split.webp" width="40%" alt="The same exchange with original sentences at the top and translations below"></a>
</p>

## Translate selected text

Select a sentence in an email or on a web page and click **Translate / 翻译**. The translation appears next to the original. Use the same toolbar to summarize a long email, explain a phrase, copy text or hear it read aloud. On Windows, enable the toolbar in the main window or system tray first.

![In a sample email, selecting a request for a tracking number opens the five-action Mac toolbar and an inline Chinese translation](Docs/Media/mac-selection.gif)

## Meeting transcripts and summaries

The next morning, you remember someone mentioned a tracking number. Search for `tracking` in the saved Mac transcript to find the promise in both languages. Export the conversation as Markdown or ask your configured chat service for a summary.

![A saved Mac meeting with a sample summary, then a search for tracking that returns the relevant sentence](Docs/Media/mac-history.gif)

## What would eight hours of meetings cost?

Two one-hour calls a week for four weeks come to about **CNY 0.25** in hybrid mode or **CNY 9.76** in the cloud. At 20 hours a month, the estimates rise to **CNY 0.64** and **CNY 24.40**, respectively.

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
| Speech modes via Alibaba Cloud | All three | All three | All three |
| Text options with Qwen-MT Flash | 92 | 92 | 92 |
| Local speech recognition | Whisper · Metal | Whisper · Vulkan or CPU | Unavailable |
| Hybrid mode | Yes | Yes | Unavailable |
| Transcribe locally and translate after the session | — | Yes | — |
| Translate, summarize, explain, copy or read a selection | Yes | Yes | Unavailable |
| Search and export transcripts | Yes | Yes | Yes |
| Text providers, sample comparisons and cost estimates | Yes | Yes | Yes |

**Local speech recognition on Windows.** Download Whisper Base to try local recognition with Vulkan GPU acceleration or CPU. Once downloaded, recognition needs no API credits. Translation still uses your provider.

We recommend Alibaba Cloud Model Studio in Beijing. One key covers both cloud speech and text translation. You can also use DeepSeek, SiliconFlow or a compatible Chat Completions endpoint for text. [See all three settings screens](Docs/Gallery.en.md#choose-a-translation-plan-in-120) · [Setup guide](Docs/Install.en.md#try-a-conversation)

## Help improve FastTranslate

[Report a problem](https://github.com/YihuiLu/FastTranslate-OSS/issues/new/choose) with your platform, app version and a short example you can safely share. Keep keys, recordings and private conversations out of public issues. [Report security issues privately](SECURITY.md).

Star the project, share a test report or send a friend the [feature poster](Site/assets/poster-features.jpg) or [cost comparison](Site/assets/poster-costs.jpg). Both posters are in Chinese. Donations are currently disabled.

[Build from source](Docs/Build.md) · [Contribute](CONTRIBUTING.md) · [Apache 2.0](LICENSE) · [NOTICE](NOTICE) · [Third-party components](THIRD_PARTY_NOTICES.md)
