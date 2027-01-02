**English** / [简体中文](Pricing.md) · [Overview](../README.en.md) · [Set up Whisper on Mac](Install.en.md#use-whisper-on-mac) · [Download](Install.en.md)

# How much do live captions cost?

**For 20 hours of meetings on Mac or Windows, running speech recognition locally saves an estimated CNY 23.76 in API charges.** With the same amount of text to translate, the cloud estimate is CNY 24.40 and the hybrid estimate is CNY 0.64. FastTranslate is free and open source. You get an API key from your provider and pay them directly.

## What would you buy for a month?

Imagine eight or twenty one-hour English–Chinese meetings in a month, with live bilingual captions only. We checked public prices in mainland China on **2 January 2027**. All amounts are in CNY for one person. We assume whole-minute sessions, no prior balance, no trial credits, no annual discounts and no promotions.

![API estimates and three monthly plans for 8 and 20 hours of live captions. Exact figures are in the table below](Media/compare-en.svg)

| Example plan | 8 hours | 20 hours |
| --- | ---: | ---: |
| FastTranslate · Hybrid | ¥0.25 | ¥0.64 |
| FastTranslate · Cloud | ¥9.76 | ¥24.40 |
| [Transync AI](https://www.transyncai.com/zh/pricing/) | ¥39 | ¥75 |
| [Transpilot](https://transpilot.io/zh-cn/pricing) | ¥59 | ¥139 |
| [XB Live Interpreter](https://apps.apple.com/cn/app/%E5%B0%8F%E7%99%BD%E5%90%8C%E5%A3%B0%E4%BC%A0%E8%AF%91/id6807602149) | ¥69.80 | ¥119.70 |

The first two rows estimate API charges. The other three show one way to buy enough time for the same meetings. Some subscriptions also include voice interpretation, AI meeting notes or other services. This comparison covers spending only. It does not measure translation quality, latency or overall value.

- **[Transync AI](https://www.transyncai.com/zh/pricing/)** includes 10 hours in its CNY 39 individual Premium plan. At eight hours, two hours expire at the monthly reset. For 20 hours, add a CNY 36 ten-hour card for a total of CNY 75. Card balances stay valid but require an active membership to use. Standard one-way and two-way modes each consume one hour per hour.
- **[Transpilot](https://transpilot.io/zh-cn/pricing)** charges one credit per minute for captions. Eight hours use the Starter plan's 480 credits and 20 hours use Pro's 1,200 credits. Voice modes use two credits per minute. We used the RMB monthly passes.
- **[XB Live Interpreter](https://xbinterpreter.com/zh-cn/)** includes 400 caption minutes per month for CNY 49.90 on the [China App Store](https://apps.apple.com/cn/app/%E5%B0%8F%E7%99%BD%E5%90%8C%E5%A3%B0%E4%BC%A0%E8%AF%91/id6807602149). For 480 minutes, add 200 minutes for CNY 19.90, leaving 120 unused. For 1,200 minutes, buy the pass plus the 200- and 600-minute packs. The total is CNY 49.90 + 19.90 + 49.90 = 119.70. [Membership terms](https://xbinterpreter.com/zh-cn/subscription-terms/) require an active subscription and purchases between sessions. Extra minutes expire at the end of the billing cycle.

**Just taking a short call?** Transync AI offers new users 40 minutes, Transpilot gives 30 one-time credits and XB offers 30 trial minutes for captions. A trial may cover your call for free. Check the provider's checkout page for current terms and eligibility.

## What your API provider bills for

![One hour of captions with local speech recognition on Mac saves CNY 1.188 in speech charges. The estimated translation charge stays at CNY 0.0318](Media/price-en.svg)

The app's one-hour example uses Alibaba Cloud Model Studio rates for Beijing.

1. **Speech recognition.** Sending 3,600 seconds of audio to [Qwen3-ASR Flash Realtime](https://help.aliyun.com/zh/model-studio/qwen3-asr-flash-realtime) at CNY 0.00033 per second costs **CNY 1.1880**. Download Whisper and run it locally on Mac or Windows to bring this charge to **zero**.
2. **Text translation.** [Qwen-MT Flash](https://help.aliyun.com/zh/model-studio/qwen-mt-flash) costs CNY 0.70 per million input tokens and CNY 1.95 per million output tokens. At 200 tokens each way per minute, 12,000 input and 12,000 output tokens cost **CNY 0.0318** per hour.

We round monthly totals to two decimals after multiplying. For 20 hours, hybrid costs `20 × 0.0318 = 0.636` and cloud costs `20 × 1.2198 = 24.396`. The difference is `20 × 1.1880 = 23.76` CNY.

| Single session | Hybrid | Cloud |
| --- | ---: | ---: |
| 10-minute call | ≈ ¥0.01 | ≈ ¥0.20 |
| 1-hour meeting | ≈ ¥0.03 | ≈ ¥1.22 |
| 4-hour workshop | ≈ ¥0.13 | ≈ ¥4.88 |

The calculator rounds the ten-minute hybrid estimate from CNY 0.0053 to CNY 0.01 for display.

**What if you translate twice as much text?** At 24,000 input and 24,000 output tokens per hour, hybrid costs about CNY 0.06 and cloud about CNY 1.25. Audio sent, speech density, previews, context and retries affect usage. Estimates exclude hardware, electricity, summaries and text-to-speech. Other models, regions and third-party gateways have their own rates.

## Try the desktop calculator

Open **Cost estimate / 费用估算**, select 60 minutes and MT Flash, then select **Local recognition / 本地识别**. The text charge stays the same. Estimates work without a key, cost nothing and leave your live session settings alone.

![The Mac calculator switches from CNY 1.22 to CNY 0.03 when local speech recognition is selected](Media/mac-cost.gif)

[Windows local recognition](Install.en.md#use-whisper-on-windows) · [Mac local recognition](Install.en.md#use-whisper-on-mac) · [Windows and Android calculators](Gallery.en.md#pricing) · [Privacy](../PRIVACY.md)
