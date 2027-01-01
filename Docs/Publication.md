# 源码与安装包发布核对

[公开仓库](https://github.com/YihuiLu/FastTranslate-OSS) 采用 [Apache-2.0](../LICENSE)，首次发布仅包含经审查的源码、构建工具、文档和资源。安装包按平台完成[签名及公证](Signing.md)、[第三方组件复核](../THIRD_PARTY_NOTICES.md)和[长会试用](Pilot.md)后另行评估。

## 发布前按次执行

- [ ] 核对贡献权属与图标使用范围，保留 LICENSE、NOTICE、作者和第三方声明。跟踪新增依赖和发生变化的许可。
- [ ] 审查拟公开分支、标签、历史作者信息、议题、合并请求、附件、工作流日志和构建产物。检查敏感信息时只记文件和类别，避免在报告中复制内容。
- [ ] 检查依赖锁定、模型来源和再分发许可，按实际打包内容附带许可及声明。保留私有签名资料、设备配置、原始测试录音和真实会议数据的隔离。
- [ ] 用无密钥的全新账户验证构建和首次体验。分别验证签名升级、密钥移除、录音结束、数据迁移、回滚和错误恢复。真实服务验收仅使用授权的测试账户和非敏感样例。
- [ ] 准备版本清单、逐平台签名状态、安装说明、校验值、已知限制和私密漏洞报告渠道。明确区分模拟器、桌面回环、物理麦克风和真实会议。
- [ ] 发布成本示例前重新核对计价地区、版本、单价与使用量，实测账单单独标注。公开截图使用固定样本，避免误导用户把设计稿当作真实运行结果。
- [ ] 公开后从未登录环境复核文档、源码、许可、隐私说明与实际下载入口。确认公开持续集成只做验证，未经审核的安装包不得通过工件或自动发布任务对外提供。

## 检查工具

在仓库根目录用 Python 3 运行。默认检查 Git 暂存区快照，历史模式检查本机可达引用的对象。先确认本地是否有完整历史、分支与标签。

```sh
git diff --cached --check
python3 Scripts/check_public_source.py
python3 Scripts/check_public_source.py --history
```

首次建立独立源码仓库时，另在干净工作树运行 `python3 Scripts/check_public_source.py --initial-public`。它要求单一根提交、无标签、作者与提交者均用 GitHub 隐私地址、许可文件齐全、工作区干净且未使用浅克隆。后续日常提交保留实际贡献者和完整公开历史，不重复创建根提交。

内置规则发现常见提供方令牌、私钥标记、本机路径及部分敏感文件名时会返回非零值。不能覆盖所有密钥格式、图片中的文字、其他引用、远程附件或已导出的安装包。另行复核 Git 元数据、截图和二进制内容，出现泄露时优先撤销或轮换凭据，再决定如何处理历史。

## 依赖与资产核对入口

| 范围 | 入口 | 发布前需要确认 |
| --- | --- | --- |
| macOS | [Swift 依赖](../Package.swift)、[运行时版本](../Runtime/Qwen/requirements.txt)、[随包许可](../Resources/ThirdParty) | 分开核对 whisper.cpp、模型权重、Python、MLX 和打包库的授权及声明 |
| Windows | [桌面工程](../Windows/SelectionProbe/SelectionProbe.csproj)、[NAudio 声明](../Windows/SelectionProbe/NAudio-LICENSE.txt) | 发布目录含依赖文件、声明与运行环境要求 |
| Android | [构建文件](../Android/app/build.gradle)、[包装器](../Android/gradle/wrapper/gradle-wrapper.properties) | 核对 OkHttp、传递依赖、构建工具及 APK 内实际内容 |
| 品牌 | [母图](../Resources/FastTranslate.png)、[图标打包](../Scripts/make_icon.swift) | 图标为生成式设计，公开前复核名称与标识。macOS 执行 `swift Scripts/make_icon.swift --all` 可重新产生三端资源 |
| 模型服务 | [配置与价格](Services.md) | 核对实际开通的服务、数据范围和费用，禁止随包分发开发者密钥 |
