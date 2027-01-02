**English** / [简体中文](README.md) · [Gallery](Docs/Gallery.en.md) · [Install](Docs/Install.en.md) · [Release](https://github.com/YihuiLu/FastTranslate-OSS/releases/tag/v1.1.0-beta.1)

# ![FastTranslate — open-source AI translation and live bilingual captions on macOS, Android and Windows](Docs/Media/hero-en.webp)

**An hour of bilingual captions for about CNY 1.22** in our [Beijing pricing example](#what-does-an-hour-cost). FastTranslate is a free, open-source app for live AI translation. Bring your own API key, connect directly to your provider and pay for what you use. We add no markup and charge no subscription.

**Get the 1.1.0 public beta**　[Mac · Apple silicon](https://github.com/YihuiLu/FastTranslate-OSS/releases/download/v1.1.0-beta.1/FastTranslate-macOS-1.1.0-arm64.dmg) · [Windows · x64](https://github.com/YihuiLu/FastTranslate-OSS/releases/download/v1.1.0-beta.1/FastTranslate-Setup-1.1.0-x64.exe) · [Android · APK](https://github.com/YihuiLu/FastTranslate-OSS/releases/download/v1.1.0-beta.1/FastTranslate-Android-1.1.0.apk)

The interface is in Chinese. The Mac app is ad hoc signed and unnotarized. The Windows installer is unsigned. Check the [installation guide](Docs/Install.en.md) and [SHA-256 checksums](https://github.com/YihuiLu/FastTranslate-OSS/releases/download/v1.1.0-beta.1/SHA256SUMS.txt) before opening a download.

## Shipping Friday or arriving Friday?

Sometimes the only word you miss on a call is the one that matters. FastTranslate keeps the original sentence next to the translation so you can check what was actually said. On Mac, switch to two columns to follow each side of the conversation.

![Mac captions fill in as the buyer asks about Friday and the supplier confirms the first 100 units, then switch to two columns](Docs/Media/mac-live.gif)

*The app screens use a scripted conversation and sample translations. The clips are timed for reading. Each device runs independently.* [See the stills and how we captured them](Docs/Gallery.en.md)

## Leave the captions on top

Watching a talk without subtitles? Select system audio on your computer and switch to floating captions. Make the type larger or hide the original when the slide gets crowded.

![Windows floating captions switch to a larger font and then a compact translation-only view](Docs/Media/windows-overlay.gif)

## Pass the phone across the table

On Android, choose the microphone and let each person speak in their own language. The split view keeps the two languages in separate sections. You can also listen to translations through your phone or capture audio from apps that allow it.

<p align="center">
  <a href="Docs/Media/android-live.gif"><img src="Docs/Media/android-live.gif" width="40%" alt="The Android app adds each line of a Chinese and English conversation as it is spoken"></a>
  &nbsp;&nbsp;
  <a href="Docs/Media/android-split.webp"><img src="Docs/Media/android-split.webp" width="40%" alt="The same exchange with original sentences at the top and translations below"></a>
</p>

## Reply without leaving the email

Select a sentence on Mac or Windows and choose **Translate**. The result appears next to the text. You can also summarize, explain, copy or read the selection aloud. On Windows, enable the toolbar from the main window or system tray first.

![In a sample email, selecting a request for a tracking number opens the five-action Mac toolbar and an inline Chinese translation](Docs/Media/mac-selection.gif)

## Find the promise you made

The next morning, you remember a tracking number came up. Open the saved meeting on Mac and search for `tracking` in the original or translation. You can also generate a summary or export the conversation as Markdown.

![A saved Mac meeting with a sample summary, then a search for tracking that returns the relevant sentence](Docs/Media/mac-history.gif)

## What does an hour cost?

If you only need captions for one ten-minute call, a monthly plan is a hard sell. With FastTranslate you pay the provider for that call and can leave it at that. The built-in calculator works before you enter a key.

![One hour in Beijing costs an estimated CNY 1.1880 for speech recognition plus 0.0318 for translation, with zero markup, or about CNY 1.22](Docs/Media/price-en.svg)

This example uses 3,600 seconds of [Qwen3-ASR Flash Realtime](https://help.aliyun.com/zh/model-studio/qwen3-asr-flash-realtime) and 12,000 input plus 12,000 output tokens of [Qwen-MT Flash](https://help.aliyun.com/zh/model-studio/qwen-mt-flash) in Alibaba Cloud Model Studio's Beijing region. At the same pace, a 10-minute call is about **CNY 0.20** and a four-hour workshop about **CNY 4.88**. Region, model, previews, retries and actual usage affect your bill. Third-party gateways set their own rates.

[Watch the calculator](Docs/Gallery.en.md#pricing) · [Rates and assumptions](Docs/Services.md#费用估算)

## Try it without a key

1. Open the offline example and choose **Next line / 下一句**. It uses preset text, leaves the microphone off and sends nothing.
2. For a live session, add your [Beijing-region Model Studio key](https://www.alibabacloud.com/help/en/model-studio/get-api-key) under **Settings / 设置 → Services and models / 服务与模型**. Test recognition and translation separately. You can also choose a compatible text API.
3. Choose an audio source, press **Start / 开始同传**, then **End / 结束同传** when you're done. Save the transcript if you want to revisit it.

Online recognition sends audio to your speech provider. Online translation sends text to your translation provider. On Mac, you can download Whisper to transcribe audio locally. Translation can still use an online service. [Privacy](PRIVACY.md) · [Setup and troubleshooting](Docs/Install.en.md)

## Help improve FastTranslate

[Report a problem](https://github.com/YihuiLu/FastTranslate-OSS/issues/new/choose) with your platform, app version and a short example you can safely share. Keep keys, recordings and private conversations out of public issues. [Report a security issue privately](SECURITY.md).

[Build from source](Docs/Build.md) · [Contribute](CONTRIBUTING.md) · [Apache 2.0](LICENSE) · [NOTICE](NOTICE) · [Third-party components](THIRD_PARTY_NOTICES.md)
