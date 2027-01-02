# Language options and testing in 1.3.0 / 1.3.0 语种与实测范围

[Check a pair / 查询你的语言组合](https://translate.maker3dtech.com/#languages) · [Catalog / 语种目录](../Quality/languages.json)

**Choose by task.** For a conversation, pick any two speech options and take turns. For a lecture, fix one speech input and one text target. For a multilingual meeting, let recognition detect each utterance and set one target. Pick two text options for a fixed direction, or use automatic source detection.

**按场景选择。** 两个人轮流说，选「双向对话」。听外语课，选「单向翻译」，固定发言语种和译文。多人说不同语言时用「多语会议」，自动判断每段发言，统一译向一个目标。文字翻译可以固定两种语言，也可以自动检测原文。

| Mode / 模式 | Options / 选项 | Example / 示例 |
| --- | --- | --- |
| Two-way / 双向对话 | 27 × 26 = 702 directions / 351 对、702 个方向 | Japanese ↔ French / 日语 ↔ 法语 |
| One-way / 单向翻译 | 27 speech inputs, 92 text targets / 27 个语音选项、92 个文字目标 | Spanish → Korean / 西班牙语 → 韩语 |
| Meeting / 多语会议 | Auto → 92 / 自动识别后统一译向一个目标 | German → Spanish / 德语 → 西班牙语 |
| Text / 文字 | 92 × 91 = 8,372 directions / 8,372 个不同的有向组合 | French → Japanese / 法语 → 日语 |

Counts use [Qwen ASR](https://help.aliyun.com/zh/model-studio/qwen-asr-realtime-client-events) and [Qwen-MT](https://help.aliyun.com/zh/model-studio/machine-translation/). The 26 spoken languages include Chinese, with Cantonese selectable separately. Text options include writing variants. Speech recognition, translation and reading aloud have different coverage. Other providers and local models may support fewer options. Voices depend on the device.

以上按百炼线上方案计算。26 种语音语言里中文含粤语，界面将粤语单列。文字选项含简繁体等变体。同语种无需重复翻译。可以选作文字目标的语言未必能作为语音输入。朗读取决于设备音色。其他服务和本地模型覆盖范围会不同。

![Japanese and French on Windows / Windows 日法双向同传实测](../Site/assets/language-pair.webp)

## How to read quality tiers / 质量分级怎么看

These labels indicate validation depth and known risk. Use the less tested tier of the two languages when judging a pair. No score or guarantee applies across all accents, speakers or subject areas.

两种语言搭配时，建议按验证较少的一方判断。等级反映验证深度与已知风险，不能换算成准确率。口音、多人抢话、短句和行业术语都可能改变实际表现。

| Tier / 等级 | Scope / 范围 | Advice / 建议 |
| --- | --- | --- |
| Core / 核心 | 2 · Chinese, English / 简体中文、英语 | Primary regression cases / 优先回归，重要信息仍需核对 |
| Extended / 扩展 | 22 · Direct speech and text mapping / 语音和文字直接对应 | Try a sample with names and numbers first / 先用人名、数字试一轮 |
| Experimental / 实验 | 68 · 65 text-only and 3 special mappings / 65 个仅文字选项，另有粤语、挪威书面语、他加禄语 | Check the original, especially dates, quantities and negation / 逐句核对日期、数量和否定词 |

The local Mac Qwen3-ASR build does not accept Ukrainian, Icelandic or Norwegian Bokmål as speech inputs. Use cloud recognition or a compatible Whisper model. Whisper may conflate Mandarin and Cantonese. Choose a suitable recognizer before relying on that pair.

Mac 本地 Qwen3-ASR 不支持乌克兰语、冰岛语和挪威书面语作为发言语种，可切换到线上识别或兼容的 Whisper 模型。Whisper 可能混淆普通话和粤语。如果只需要听懂一种语言，优先固定输入方向。

## What was tested / 实测与局限

- **Text.** Each of the 92 Qwen-MT Flash targets returned a translation and a back-translation for one sentence about a train leaving platform 42 at noon. English was the source except for the English target, which used French. All retained 42 after digit normalization. Some rate-limited requests required retries. Back-translation changed noon to midnight for Occitan and Venetian. An error can occur on either leg.
- **文字。** 用“列车正午从 42 号站台出发”逐项往返测试。英语目标从法语出发，其余从英语出发。百炼 Qwen-MT Flash 的 92 个选项均有返回，部分限流后重试。把本地数字字符统一后都保留了 42。奥克语和威尼斯语回译为午夜。往返测试无法确定具体哪一程出了错。
- **Speech.** The three clients' recognition and translation paths handled synthesized Japanese and French in both directions through live cloud services. The Mac also exercised Chinese ↔ English, German → Spanish and Spanish → Korean. Android cloud tests ran on a JVM, with separate emulator checks. In a French → Hebrew trial the meeting time shifted from 3 pm to 5 pm twice.
- **语音。** 用合成样音连接百炼，三端代码均跑通日法双向。Mac 另测了中英双向、德语转西语、西语转韩语。Android 在线链路在 JVM 运行，界面和升级在模拟器另测。法语转希伯来语两次把下午 3 点译成了 5 点。
- **Limits.** Exhaustive combination checks cover routing and request construction. The live sample set cannot establish translation accuracy for every direction or performance with room noise.
- **范围。** 全组合自动化检查覆盖方向选择和请求构造。线上只抽测部分方向，没有逐对评测语义质量，也没有用这些样本验证嘈杂会议室。

## Full catalog / 完整目录

A dash means there is no dedicated speech input. / 横线表示没有独立语音入口。

| Language / 语言 | Text / 文字 | Speech / 语音 | Tier / 分级 |
| --- | --- | --- | --- |
| Chinese / 简体中文 | `zh` | `zh` | Core / 核心 |
| English / 英语 | `en` | `en` | Core / 核心 |
| Japanese / 日语 | `ja` | `ja` | Extended / 扩展 |
| Korean / 韩语 | `ko` | `ko` | Extended / 扩展 |
| Spanish / 西班牙语 | `es` | `es` | Extended / 扩展 |
| French / 法语 | `fr` | `fr` | Extended / 扩展 |
| German / 德语 | `de` | `de` | Extended / 扩展 |
| Russian / 俄语 | `ru` | `ru` | Extended / 扩展 |
| Thai / 泰语 | `th` | `th` | Extended / 扩展 |
| Vietnamese / 越南语 | `vi` | `vi` | Extended / 扩展 |
| Indonesian / 印尼语 | `id` | `id` | Extended / 扩展 |
| Malay / 马来语 | `ms` | `ms` | Extended / 扩展 |
| Portuguese / 葡萄牙语 | `pt` | `pt` | Extended / 扩展 |
| Italian / 意大利语 | `it` | `it` | Extended / 扩展 |
| Arabic / 阿拉伯语 | `ar` | `ar` | Extended / 扩展 |
| Hindi / 印地语 | `hi` | `hi` | Extended / 扩展 |
| Cantonese / 粤语 | `yue` | `yue` | Experimental / 实验 |
| Polish / 波兰语 | `pl` | `pl` | Extended / 扩展 |
| Turkish / 土耳其语 | `tr` | `tr` | Extended / 扩展 |
| Czech / 捷克语 | `cs` | `cs` | Extended / 扩展 |
| Swedish / 瑞典语 | `sv` | `sv` | Extended / 扩展 |
| Danish / 丹麦语 | `da` | `da` | Extended / 扩展 |
| Finnish / 芬兰语 | `fi` | `fi` | Extended / 扩展 |
| Ukrainian / 乌克兰语 | `uk` | `uk` | Extended / 扩展 |
| Icelandic / 冰岛语 | `is` | `is` | Extended / 扩展 |
| Norwegian Bokmål / 挪威语（书面语） | `nb` | `no` | Experimental / 实验 |
| Tagalog / 他加禄语（菲律宾语） | `tl` | `fil` | Experimental / 实验 |
| Traditional Chinese / 繁体中文 | `zh_tw` | — | Experimental / 实验 |
| Hebrew / 希伯来语 | `he` | — | Experimental / 实验 |
| Burmese / 缅甸语 | `my` | — | Experimental / 实验 |
| Tamil / 泰米尔语 | `ta` | — | Experimental / 实验 |
| Urdu / 乌尔都语 | `ur` | — | Experimental / 实验 |
| Bengali / 孟加拉语 | `bn` | — | Experimental / 实验 |
| Dutch / 荷兰语 | `nl` | — | Experimental / 实验 |
| Romanian / 罗马尼亚语 | `ro` | — | Experimental / 实验 |
| Khmer / 高棉语 | `km` | — | Experimental / 实验 |
| Lao / 老挝语 | `lo` | — | Experimental / 实验 |
| Greek / 希腊语 | `el` | — | Experimental / 实验 |
| Hungarian / 匈牙利语 | `hu` | — | Experimental / 实验 |
| Bulgarian / 保加利亚语 | `bg` | — | Experimental / 实验 |
| Serbian / 塞尔维亚语 | `sr` | — | Experimental / 实验 |
| Telugu / 泰卢固语 | `te` | — | Experimental / 实验 |
| Afrikaans / 南非荷兰语 | `af` | — | Experimental / 实验 |
| Armenian / 亚美尼亚语 | `hy` | — | Experimental / 实验 |
| Assamese / 阿萨姆语 | `as` | — | Experimental / 实验 |
| Asturian / 阿斯图里亚斯语 | `ast` | — | Experimental / 实验 |
| Basque / 巴斯克语 | `eu` | — | Experimental / 实验 |
| Belarusian / 白俄罗斯语 | `be` | — | Experimental / 实验 |
| Bosnian / 波斯尼亚语 | `bs` | — | Experimental / 实验 |
| Catalan / 加泰罗尼亚语 | `ca` | — | Experimental / 实验 |
| Cebuano / 宿务语 | `ceb` | — | Experimental / 实验 |
| Croatian / 克罗地亚语 | `hr` | — | Experimental / 实验 |
| Egyptian Arabic / 埃及阿拉伯语 | `arz` | — | Experimental / 实验 |
| Estonian / 爱沙尼亚语 | `et` | — | Experimental / 实验 |
| Galician / 加利西亚语 | `gl` | — | Experimental / 实验 |
| Georgian / 格鲁吉亚语 | `ka` | — | Experimental / 实验 |
| Gujarati / 古吉拉特语 | `gu` | — | Experimental / 实验 |
| Javanese / 爪哇语 | `jv` | — | Experimental / 实验 |
| Kannada / 卡纳达语 | `kn` | — | Experimental / 实验 |
| Kazakh / 哈萨克语 | `kk` | — | Experimental / 实验 |
| Latvian / 拉脱维亚语 | `lv` | — | Experimental / 实验 |
| Lithuanian / 立陶宛语 | `lt` | — | Experimental / 实验 |
| Luxembourgish / 卢森堡语 | `lb` | — | Experimental / 实验 |
| Macedonian / 马其顿语 | `mk` | — | Experimental / 实验 |
| Maithili / 迈蒂利语 | `mai` | — | Experimental / 实验 |
| Maltese / 马耳他语 | `mt` | — | Experimental / 实验 |
| Marathi / 马拉地语 | `mr` | — | Experimental / 实验 |
| Mesopotamian Arabic / 美索不达米亚阿拉伯语 | `acm` | — | Experimental / 实验 |
| Moroccan Arabic / 摩洛哥阿拉伯语 | `ary` | — | Experimental / 实验 |
| Najdi Arabic / 内志阿拉伯语 | `ars` | — | Experimental / 实验 |
| Nepali / 尼泊尔语 | `ne` | — | Experimental / 实验 |
| North Azerbaijani / 北阿塞拜疆语 | `az` | — | Experimental / 实验 |
| North Levantine Arabic / 北黎凡特阿拉伯语 | `apc` | — | Experimental / 实验 |
| Northern Uzbek / 北乌兹别克语 | `uz` | — | Experimental / 实验 |
| Norwegian Nynorsk / 新挪威语 | `nn` | — | Experimental / 实验 |
| Occitan / 奥克语 | `oc` | — | Experimental / 实验 |
| Odia / 奥里亚语 | `or` | — | Experimental / 实验 |
| Pangasinan / 邦阿西楠语 | `pag` | — | Experimental / 实验 |
| Sicilian / 西西里语 | `scn` | — | Experimental / 实验 |
| Sindhi / 信德语 | `sd` | — | Experimental / 实验 |
| Sinhala / 僧伽罗语 | `si` | — | Experimental / 实验 |
| Slovak / 斯洛伐克语 | `sk` | — | Experimental / 实验 |
| Slovenian / 斯洛文尼亚语 | `sl` | — | Experimental / 实验 |
| South Levantine Arabic / 南黎凡特阿拉伯语 | `ajp` | — | Experimental / 实验 |
| Swahili / 斯瓦希里语 | `sw` | — | Experimental / 实验 |
| Ta’izzi-Adeni Arabic / 塔伊兹-亚丁阿拉伯语 | `acq` | — | Experimental / 实验 |
| Tosk Albanian / 托斯克阿尔巴尼亚语 | `sq` | — | Experimental / 实验 |
| Tunisian Arabic / 突尼斯阿拉伯语 | `aeb` | — | Experimental / 实验 |
| Venetian / 威尼斯语 | `vec` | — | Experimental / 实验 |
| Waray / 瓦莱语 | `war` | — | Experimental / 实验 |
| Welsh / 威尔士语 | `cy` | — | Experimental / 实验 |
| Western Persian / 西波斯语 | `fa` | — | Experimental / 实验 |
