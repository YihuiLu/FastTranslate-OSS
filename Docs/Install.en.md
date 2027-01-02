# FastTranslate 1.3.1 public beta

Start with English and Chinese. Pick two speech options for a conversation, fix the source and target for a single speaker, or set one target for a multilingual meeting. [Language tiers and tests](https://github.com/YihuiLu/FastTranslate-OSS/blob/v1.3.1-beta.1/Docs/Languages.md)

[Overview](../README.en.md) · [Installation guide in Chinese / 中文安装指南](Install.md)

The interface is in Chinese. Look for the labels in bold below.

Starting with 1.3.0, the app checks for updates automatically at most once a day. A successful automatic check can send the platform, version and first launch, upgrade or return category. Turn off automatic checks in Settings to stop reporting. Manual checks do not count. After you approve a download, the app checks the signed manifest and the file before you install it. Desktop signing warnings still apply. [Privacy](../PRIVACY.md)

**Upgrading from 1.3.0?** Use the existing installation steps one more time. Replace the Mac application, exit the Windows tray app before running setup, or open the Android APK in Downloads. Keep the original signer and runtime for custom Mac builds.

**Starting with 1.3.1**, you can read the release notes, defer a reminder or skip a release. Check manually to see it again. Save your work and end interpreting first. Desktop builds can restart and roll back if installation fails. Android asks for system confirmation. Grant permission to the chosen source only as needed, or use a file manager. Respect system security warnings.

## Download and verify

Choose one installer from the [official release](https://github.com/YihuiLu/FastTranslate-OSS/releases/tag/v1.3.1-beta.1) and download [SHA256SUMS.txt](https://github.com/YihuiLu/FastTranslate-OSS/releases/download/v1.3.1-beta.1/SHA256SUMS.txt) · [Gitee mirror](https://gitee.com/yifeilu/FastTranslate-OSS/releases/download/v1.3.1-beta.1/SHA256SUMS.txt). Before upgrading, end any live session, save your notes and drafts, and quit the app.

| Device | Download |
| --- | --- |
| Apple silicon Mac, macOS 13.3 or later | [DMG](https://github.com/YihuiLu/FastTranslate-OSS/releases/download/v1.3.1-beta.1/FastTranslate-macOS-1.3.1-arm64.dmg) · [Gitee mirror](https://gitee.com/yifeilu/FastTranslate-OSS/releases/download/v1.3.1-beta.1/FastTranslate-macOS-1.3.1-arm64.dmg) |
| Windows 11 x64 | [EXE](https://github.com/YihuiLu/FastTranslate-OSS/releases/download/v1.3.1-beta.1/FastTranslate-Setup-1.3.1-x64.exe) · [Gitee mirror](https://gitee.com/yifeilu/FastTranslate-OSS/releases/download/v1.3.1-beta.1/FastTranslate-Setup-1.3.1-x64.exe) |
| Android 10 or later | [APK](https://github.com/YihuiLu/FastTranslate-OSS/releases/download/v1.3.1-beta.1/FastTranslate-Android-1.3.1.apk) · [Gitee mirror](https://gitee.com/yifeilu/FastTranslate-OSS/releases/download/v1.3.1-beta.1/FastTranslate-Android-1.3.1.apk) |

Run the command in your download folder. For Android, substitute `FastTranslate-Android-1.3.1.apk` before transferring the verified file to your phone.

**Mac Terminal**

```sh
shasum -a 256 FastTranslate-macOS-1.3.1-arm64.dmg
```

**Windows PowerShell**

```powershell
Get-FileHash -Algorithm SHA256 .\FastTranslate-Setup-1.3.1-x64.exe | Format-List
```

Compare all 64 hexadecimal digits with the matching filename's entry. A checksum cannot establish publisher identity. Stop on a mismatch, an untrusted source, a malware warning or a policy block. Keep security protections enabled.

## Install

**Mac.** Drag FastTranslate from the DMG to Applications, eject the image and launch from Applications. This build has an ad hoc signature and no Apple notarization. If macOS cannot verify the developer, review [Apple's guidance](https://support.apple.com/en-us/102445). Grant Accessibility access for text selection tools as needed.

**Windows.** This unsigned installer includes .NET and may trigger a [SmartScreen warning](https://learn.microsoft.com/en-us/windows/apps/package-and-deploy/smartscreen-reputation). If you trust the download and accept the [Windows SDK component terms](https://aka.ms/WinSDKLicenseURL), run the EXE. It installs for your account without administrator rights.

**Android.** Open the project-signed APK. If prompted, allow installation from your file manager temporarily. Choose Update for an existing installation. On a [signature conflict](https://developer.android.com/studio/publish/app-signing), stop and check the source. Uninstalling or clearing data could erase your records.

## Try a conversation

1. In the welcome screen's offline sample, select **Next line / 下一句** to preview captions without a key, microphone or internet connection.
2. For live captions, open **Settings / 设置 → Translation plan / 翻译方案**. Save your own [Alibaba Cloud Model Studio API key](https://www.alibabacloud.com/help/en/model-studio/get-api-key) for the **Beijing** region on each device. Test speech recognition and translation separately. Tests may incur charges.
3. Open **Live captions / AI 同传** on desktop or use the Android home screen. Choose your microphone, select **Start / 开始同传** and say “Can we ship on Friday?” Try **Floating captions / 悬浮字幕**, then select **End / 结束同传** to stop listening.

For text, choose Model Studio, DeepSeek, SiliconFlow or a compatible Chat Completions service in **Services and keys / 服务与密钥** on desktop or **Translation plan / 翻译方案** on Android. Use a separate key for each provider. Cloud speech still needs a speech provider key.

## Use Whisper on Windows

1. In **Settings / 设置 → Translation plan / 翻译方案**, turn on **Local recognition / 在这台电脑上识别语音**.
2. Open **Live captions / AI 同传**, download Whisper Base and start with the automatic GPU option. The initial Vulkan setup may take several seconds. You can switch to CPU if your driver lacks support.
3. For original text alone choose **Transcribe only / 仅转写**. For bilingual captions, turn that option off and check the translation provider. Speech stays on your computer in both cases.

## Use Whisper on Mac

Hybrid mode combines local recognition and online text translation. Start with the hybrid plan, then check both services before recording.

1. Under **Settings / 设置 → Services and keys / 服务与密钥**, enter your own Beijing key under **Alibaba Cloud Model Studio / 阿里云百炼**. Choose **Save to Keychain / 保存到钥匙串**. Under **Services by task / 按任务分配**, choose Qwen-MT Flash for translation.
2. Open **Settings / 设置 → Local models / 本地模型**. Select Whisper Base and click **Download and select / 下载并选择**. The first download needs access to Hugging Face and is about 142 MB.
3. Click **Enable hybrid mode / 启用混合模式**, press ⌘2 and choose your audio source. Check the **Audio stays on this Mac / 声音仅在本机识别** notice and the translation provider before starting. Online translation still needs a connection and sends text, including previews and context if enabled.

The **Local recognition / 本地识别** control in the cost calculator only changes the estimate. [Watch it change](Gallery.en.md#pricing) · [Compare monthly costs](Pricing.en.md)

## Common questions

**Why do I see the original without a translation?** Check translation model access and account balance. A compatible Chat Completions endpoint handles text only. Speech recognition needs separate configuration.

**What does an hour cost?** In the Beijing region, 3,600 seconds of [Qwen3-ASR Flash Realtime](https://help.aliyun.com/zh/model-studio/qwen3-asr-flash-realtime) plus 12,000 input and 12,000 output tokens of [Qwen-MT Flash](https://help.aliyun.com/zh/model-studio/qwen-mt-flash) cost an estimated **CNY 1.22**. With local recognition on Mac or Windows, only the **CNY 0.03** estimated translation charge remains. Your provider bills you directly. FastTranslate adds no markup. [Usage and pricing assumptions](Pricing.en.md)

**What leaves my device?** Online recognition sends audio to your speech provider. Online translation sends text to your translation provider, even when you download and use Whisper locally on Mac or Windows. [Privacy details](../PRIVACY.md)
