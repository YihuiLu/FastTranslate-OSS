# 源码与安装包发布核对

[公开仓库](https://github.com/YihuiLu/FastTranslate-OSS) 采用 [Apache-2.0](../LICENSE)。[1.3.1 公开测试版](Install.md) 单独标为预发布。桌面测试包未取得正式发行签名，Mac 未公证。[签名及公证](Signing.md)、[第三方组件复核](../THIRD_PARTY_NOTICES.md)和[长会试用](Pilot.md)仍需在正式发行前核对。

## 发布自动化

发布在有本地签名能力的 Mac 上执行。GitHub Actions 做构建与公开附件复核，工作流不接触发布私钥。准备好下节的构建工具，以及已授权的 Git、GitHub CLI、Gitee SSH 或已登录的 Gitee 网站，以及官网 SSH。下列指令操作本项目的公开仓库与站点。其他部署者应先改为自己的仓库、域名、服务和公钥。

1. 三端分别设置同一版本与发行标签。递增 Android versionCode 和 Mac 构建号。更新 `Docs/UpdateNotes.txt` 中应用内展示的纯文本摘要、`Docs/Release.md` 中的双语发行说明、安装教程和下载链接。先构建三个安装包，放入空的 `build/distribution`。本地定制包放在别处。
2. 在短期分支运行 `python3 Scripts/publish_beta.py prepare build/distribution`。自动核对版本、清单、安装包与 APK 签名，生成安装指南副本、校验文件并更新官网的三个摘要。若安装包变化，用新空目录重新准备。用这些安装包做跨版本验收，核对实测包摘要，确认旧版可恢复，检查公开差异，再将变更合并到主线。
3. 在干净的主线运行 `python3 Scripts/publish_beta.py publish build/distribution`。脚本检查远端主线与标签，快进同步源码与标签，在 GitHub 创建草稿、上传、回读五个文件，再作为预发布公开。中断后可继续补传缺少的文件，不替换既有附件。
4. 如采用 Gitee 网页同步，在 publish、audit 和 activate 命令中都追加 `--mirror-web`。此时只推送 GitHub，再由已登录用户在 Gitee 仓库同步 GitHub 的主线及标签。切换前会通过公开 API 核查镜像两个引用。使用 Gitee SSH 时无需此选项。
5. 在 Gitee 用已推送的同一标签创建预发布，使用相同的双语说明和五个附件。SSH 只同步源码与标签，发行附件需另行上传。可运行 `python3 Scripts/publish_beta.py audit build/distribution` 单独验证两个下载站。
6. 在公开附件就绪后运行以下命令。脚本重新匿名下载两边的全部文件，核对通过才在本机签发更新清单。仅上传公开站点和签名后的清单。服务端锁定发布任务，保留原视频和旧版计数，按需重启计数服务，原子切换页面和清单。源站自检失败会恢复原入口。公网回读失败需先核对实际状态，避免误判已回滚。

```sh
python3 Scripts/publish_beta.py activate build/distribution \
  --key "$FT_UPDATE_KEY" --ssh "$FT_PUBLISH_HOST" --identity "$FT_SSH_IDENTITY"
```

## Mac 本机定制通道

已有定制用户从 1.3.0 首次升级需要按原构建方式手动更新。此后，每次在原签发机运行 `bash Scripts/bundle.sh` 并将生成的 ZIP 解到独立目录，再运行 `python3 Scripts/stage_mac_update.py /path/to/FastTranslate.app`。脚本验证已安装包与候选包、证书一致性、运行时、版本及构建号，在当前用户的应用支持目录按发行标签暂存。此包只供这台 Mac 使用。官网发布对应签名清单后，在应用里确认并更新。签名不一致或本机包缺失时保留原版本。不要上传定制包、签名材料和本机配置。

## 公开测试版构建和校验

公开仓库的主分支和合并请求会运行源码检查、Mac 安装盘构建与挂载、Android 发布构建与检查。Windows 工作流按路径触发，也可手动运行，检查自包含安装包。自动构建不持有签名私钥，不自动发布未经复核的安装包。

1. 从同一份已验证的源码分别执行 `bash Scripts/package_macos.sh --public-beta`、[Windows 自包含构建](../Windows/README.md)和 [Android 本地签名构建](../Android/README.md)。发布包只取精简 DMG、自包含 EXE 和同签名 APK。核对依赖、权限、签名材料隔离与真实安装结果，记录每个平台的测试范围。
2. 把三个文件与原样复制的 `Docs/Install.md` 放进空目录。核对安装教程和发行说明中的标签、文件名、平台和限制。准备 Python 3.9+、JDK 17 和 Android SDK Build Tools 36.0.0，设置 `JAVA_HOME` 和 `ANDROID_HOME`。
3. 在仓库根目录运行下列命令，目录名以 `build/distribution` 为例。脚本检查三端版本、文件集合、格式、APK 证书指纹、声明与安装教程，并生成清单。文件变化时须重新审查和构建，勿复用旧清单。

```sh
python3 Scripts/beta.py prepare build/distribution --tag v1.3.1-beta.1
python3 Scripts/beta.py verify build/distribution --tag v1.3.1-beta.1
```

4. 在 GitHub Releases 将标签指向公开源码提交，草稿只附上这五份文件。逐项比对远端摘要，再以预发布形式发布。发布后工作流会重新下载并验证全部附件。另从未登录环境抽查下载入口，核对清单和安装结果。已发布的标签和附件不覆盖，修订时使用新版本。

## 签名更新清单

五个发布文件核对后，在掌握更新签名私钥的发布机上运行以下命令。私钥保存在仓库外，权限仅限持有人，签名脚本同时检查 [客户端公钥](../Service/feed-public.txt)。清单单独部署到官网，不放进五个发行附件中。

```sh
python3 Scripts/sign_feed.py build/distribution --tag v1.3.1-beta.1 --key "$FT_UPDATE_KEY" --output build/v1.json
```

核对 GitHub 和 Gitee 原始附件后，将清单以只读权限原子替换到官网服务的 `/opt/fasttranslate/v1.json`，更新版本白名单，运行[检查与维护](../Service/README.md)。公开下载回读校验失败时保留上一版清单。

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
| Windows | [桌面工程](../Windows/SelectionProbe/SelectionProbe.csproj)、[本地语音组件声明](../Windows/SelectionProbe/Whisper-NOTICE.txt)、[NAudio 声明](../Windows/SelectionProbe/NAudio-LICENSE.txt) | 发布目录含依赖文件、声明与运行环境要求 |
| Android | [构建文件](../Android/app/build.gradle)、[包装器](../Android/gradle/wrapper/gradle-wrapper.properties) | 核对 OkHttp、传递依赖、构建工具及 APK 内实际内容 |
| 品牌 | [母图](../Resources/FastTranslate.png)、[图标打包](../Scripts/make_icon.swift) | 图标为生成式设计，公开前复核名称与标识。macOS 执行 `swift Scripts/make_icon.swift --all` 可重新产生三端资源 |
| 模型服务 | [配置与价格](Services.md) | 核对实际开通的服务、数据范围和费用，禁止随包分发开发者密钥 |
