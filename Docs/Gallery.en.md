**English** / [简体中文](Gallery.md) · [FastTranslate](../README.en.md) · [Compare costs](Pricing.en.md) · [Get the public beta](Install.en.md)

# One conversation, three screens

A buyer wants the first shipment on Friday. The supplier confirms 100 units and promises to send a tracking number. Here’s how each app handles that exchange. Click a still to see the full image.

## Pair your languages in 1.3.0

A separate example shows Japanese and French. Pick two speech inputs for a conversation or one target for a multilingual meeting. [Check the limits](Languages.md).

| Mac · Multilingual meeting | Windows · Japanese and French |
| --- | --- |
| ![Mac language settings in an isolated profile](../Site/assets/mac-meeting.webp) | ![Windows speech input selection](../Site/assets/language-setup.webp) |

<p align="center"><img src="../Site/assets/android-pair.webp" width="32%" alt="Android emulator with Japanese and French selected"></p>

## Choose a translation plan in 1.2.0

| Mac · Hybrid mode | Windows · Local speech |
| --- | --- |
| [![Whisper Base and Qwen-MT Flash selected on Mac](Media/mac-hybrid.webp)](Media/mac-hybrid.webp) | [![Local speech on Windows with GPU preference, model download and import](Media/windows-local.webp)](Media/windows-local.webp) |

<p align="center"><a href="Media/android-plan.webp"><img src="Media/android-plan.webp" width="34%" alt="Android text providers include Model Studio, DeepSeek, SiliconFlow and a custom endpoint"></a></p>

Desktop users can keep audio on their computers. Android uses cloud speech recognition and lets you choose the text provider separately. [Setup](Install.en.md#try-a-conversation)

The images above show 1.2.0 in isolated test environments, including a native Windows view and an Android emulator. Earlier conversation demos below show 1.1.0. Some settings have moved.

## Mac

With **live meeting translation**, follow the conversation in order or give each translation direction its own column. [Watch the layout change](Media/mac-live.gif)

| Conversation | Two columns |
| --- | --- |
| ![Mac dark theme with four original sentences and translations](Media/mac-conversation.webp) | ![English to Chinese on the left and Chinese to English on the right](Media/mac-parallel.webp) |

Use **Translate selected text** to read the request for a tracking number in a follow-up email. [Watch the selection demo](Media/mac-selection.gif)

| Five actions on the selection | Translation beside the original |
| --- | --- |
| ![Toolbar with translate, summarize, explain, copy and read aloud](Media/mac-select-toolbar.webp) | ![Chinese translation of a sentence from the sample email](Media/mac-select-result.webp) |

**Meeting transcripts and summaries** make it easier to check what you agreed to. [Watch a search for “tracking”](Media/mac-history.gif)

| Saved conversation | Sample meeting summary |
| --- | --- |
| ![Four saved statements with timestamps](Media/mac-record.webp) | ![Sample summary above the original transcript](Media/mac-summary.webp) |

## Windows

The live view follows new sentences as they arrive. Hide the originals when you only need the translation.

![Windows displays interim text, translated captions, and the translation-only view](Media/windows-live.gif)

| Light | Dark |
| --- | --- |
| ![Windows captions in the light theme](Media/windows-main.webp) | ![Windows captions in the dark theme](Media/windows-main-dark.webp) |

Watch a talk with **live video subtitles** floating over the video.

| Floating captions | Compact mode |
| --- | --- |
| ![Floating Windows panel with font size and opacity controls](Media/windows-light.webp) | ![The final promise in the compact dark panel](Media/windows-minimal.webp) |

[See the floating window in action](Media/windows-overlay.gif) · [Set up Windows](../Windows/README.md)

## Android

Choose the microphone for **face-to-face translation** or internal audio for media that allows capture. The first screen shows a separate, built-in sample that needs no microphone. The other two show the shipping discussion.

| Offline sample | Conversation | Dark theme |
| --- | --- | --- |
| ![A preset conversation about testing and battery life with a Next line button](Media/android-sample.webp) | ![Four bilingual lines and the input level indicator](Media/android-conversation.webp) | ![The same conversation in the dark theme](Media/android-dark.webp) |

<p align="center">
  <a href="Media/android-live.gif"><img src="Media/android-live.gif" width="40%" alt="An Android conversation builds up one phrase at a time"></a>
  &nbsp;&nbsp;
  <a href="Media/android-split.webp"><img src="Media/android-split.webp" width="40%" alt="Split view separates the originals and translations"></a>
</p>

## Pricing

On **Mac**, keep the duration at 60 minutes and check **Local recognition / 本地识别**. The speech charge drops to zero while the text charge stays the same. To use it in a meeting, [enable local recognition separately](Install.en.md#use-whisper-on-mac).

![The Mac calculator shows CNY 1.22 for cloud captions and CNY 0.03 for hybrid captions](Media/mac-cost.gif)

On **Windows and Android**, try changing a ten-minute call into a four-hour workshop. All three calculators work without a paid request and leave your live settings alone. [Compare rates and monthly plans](Pricing.en.md)

![The Windows calculator changes the duration and updates both components of the estimate](Media/windows-cost.gif)

[Full Windows example for one hour](Media/windows-cost.webp) · [Android estimate](Media/android-cost.webp)

<p align="center">
  <a href="Media/android-cost.gif"><img src="Media/android-cost.gif" width="40%" alt="Changing the duration in the Android cost calculator"></a>
</p>

## How these previews were made

- Settings and estimates changed in 1.2.0. See [Setup](Install.en.md#try-a-conversation) for the current steps.
- The original examples are FastTranslate 1.1.0 app views running on macOS, Windows 11 and an Android emulator. The cover combines separate captures. The app does not synchronize live sessions between devices.
- The demos feed sample text, translations, a prepared summary and simulated audio levels into the app views. The selection demo uses a sample email. No private meetings, API credentials or customer messages appear here.
- The Android offline sample and calculator were captured in the public beta. The Mac calculator clip shows the native view before and after clicking the checkbox. The other animations use a sequence of captured app states. Timing was edited for readability. These clips don't measure recognition accuracy, network latency or actual charges.

[Download and try it](Install.en.md) · [Back to the overview](../README.en.md)
