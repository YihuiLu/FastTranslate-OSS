# 翻译与识别评测

固定输入和预期结果，分别验证客户端规则与模型表现。样本只包含虚构的技术交流、邮件、会议、出行和聊天内容。请将生成的音频、模型输出和报告放在项目的 build 目录，避免提交本机数据。

## 跨端离线回归

在仓库根目录执行。Android 的测试使用 JDK 17 与 Android SDK 36，评分工具使用 Python 3.10 或更高版本的标准库。

~~~sh
swift test --filter QualityCorpusTests
(cd Android && ./gradlew testReleaseUnitTest --tests com.fasttranslate.mobile.QualityCorpusTest)
python3 -B -m unittest discover -s Quality
~~~

两端使用 [v1/cases.json](v1/cases.json) 的同一组样例。108 对中英参考句分别按两个方向测试，共 216 条，另有 10 组纯表情和 4 类异常。文本样例标明目标语言、术语对、需原样保留的字符串、表情顺序和参考译文。新增测试应使用稳定且唯一的编号，改变已有预期时应更新样例版本。

- 两端校验语言方向、双向术语命中、数字与型号进入请求时的完整性、表情恢复和参考译文的语言。纯表情必须在本机处理。
- Mac 还校验应用的逐句评测规则、流式响应中断、取消、限流及离线后的重试边界。Android 测试在响应交付处注入失败，检查旧请求和不完整译文不能进入复制操作。Android 文字服务采用整条返回，未复用 Mac 的流式解析。
- 所有离线检查通过只说明规则满足当前样例。实际模型需另外运行并对语义、单位换算、否定、条件和主客体进行人工复核。

## 文字模型对比

在 Mac 0.9.5 的「设置 → 模型对比」选择服务，点「开始测试…」并核对费用与目的地址。应用提交标记为 smoke 的 12 条合成样例和各自的词表。点「导出本轮结果…」可保存本轮 JSONL。对其他服务重复同一流程。测试与表情恢复可能产生额外接口费用。

~~~sh
python3 Quality/score.py --scope smoke \
  --results build/flash.jsonl build/plus.jsonl \
  --output build/translation.json --markdown build/translation.md
~~~

每行对应一个样例。必填 id、model、latency_ms 和 output（失败时可用 error 代替）。first_ms 为首次可读输出的毫秒数，可省略。review 为应用的复核标识数组。使用同一模型多次运行时应分开评分，以免把同一轮中的重复响应误当成新样本。

- 默认只评价已提交的结果并报告覆盖率，适用于中止的测试。指定 --scope smoke 要求每个参与的文字模型都有 12 条结果。指定 --scope all 要求覆盖相应类型的完整样本。语音实测加 --manifest，指定任一完整范围时都要求覆盖清单内全部片段。
- 可用率按非空、无错误结果占提交条数计算。耗时只统计可用结果，报告中位数与按最近秩计算的第 95 百分位。缺少首次输出耗时时显示空项。
- 文字按方向统计字符组成、术语、原样保留词、数字及表情顺序。术语和原样保留词按条统计，其他按相关句子统计，均以可用结果为基础。数字比较保留正负号、小数精度与重复次数。额外插入的表情可由应用的 review 标记补充。字符组成属于启发式判断，参考译文只是一种可接受的表达。
- 费用请根据实际服务账单、请求次数和测试时长单独核对。评测器不推算价格，也不读取密钥或上传文件。

## 合成语音基线

[v1/speech.json](v1/speech.json) 含 15 条中文和 15 条英文朗读稿。macOS 用系统语音各生成一份原声和一份带模拟风扇底噪的语音，共 60 个单声道 16 kHz PCM16 文件。采用固定种子的滤波噪声和 100 Hz 嗡声，整段信噪比为 12 dB。默认使用 Tingting 和 Samantha，可用 --zh 与 --en 更换已安装的同语种声音。跨模型比较时复用同一批音频，避免系统声音版本变化。

以下命令使用已安装的 Mac 应用及本机已下载的 Qwen3-ASR 模型，直接将每段音频传入本地识别进程。可用 --app 与 --model 指定另一个安装包和对应模型目录。没有打开麦克风、播放声音或连接线上服务。

~~~sh
python3 Quality/speech.py --output build/quality/speech
python3 Quality/run_local_asr.py --manifest build/quality/speech/manifest.json \
  --results build/quality/speech.jsonl
python3 Quality/score.py --scope all --manifest build/quality/speech/manifest.json \
  --results build/quality/speech.jsonl --output build/quality/speech.json \
  --markdown build/quality/speech.md
~~~

可将同一批输入经过产品的麦克风处理器再次评测。denoised 同时启用室内降噪与自动增益，denoised-only 仅启用降噪。每段新建处理器，以 1365 帧为一块，近似 48 kHz 采集后转换为 16 kHz 的块长。请为重复运行选择新的输出目录，避免覆盖已有音频。

~~~sh
swiftc -O -parse-as-library Sources/FastTranslate/MicrophoneDenoiser.swift \
  Quality/FilterSpeech.swift -o build/quality/filter
for mode in denoised denoised-only; do
  dest="build/quality/$mode"
  build/quality/filter build/quality/speech/manifest.json "$dest" "$mode"
  python3 Quality/run_local_asr.py --manifest "$dest/manifest.json" --results "$dest/speech.jsonl"
  python3 Quality/score.py --scope all --manifest "$dest/manifest.json" \
    --results "$dest/speech.jsonl" --output "$dest/report.json" --markdown "$dest/report.md"
done
~~~

中文以字符为单位统计 CER，英文以词为单位统计 WER。忽略大小写和常规标点，按总编辑距离除以总参考单元数计算。空输出与失败按整句删除计。语音时延从发送整段数据到取得识别结果，排除进程启动、模型加载和前置音频处理。结果仅覆盖这些固定声音和模拟噪声，真实麦克风、多人重叠、端点检测及长会稳定性需单独验收。
