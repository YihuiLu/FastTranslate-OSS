# FastTranslate 官网

[官网](https://translate.maker3dtech.com/) · [三分钟上手](https://translate.maker3dtech.com/guide/) · [30 秒演示](https://translate.maker3dtech.com/fasttranslate-demo-2.mp4)

页面使用原生 HTML、CSS 和 JavaScript。运行 `python3 -m http.server 8080 --bind 127.0.0.1 --directory Site` 后打开 `http://127.0.0.1:8080/`。教程可用 `guide/?device=mac`、`guide/?device=win` 或 `guide/?device=android` 直接定位，选定设备后可打印或导出为 PDF。

## 发布清单

- 发布 `index.html`、`style.css`、`main.js`、`guide/index.html` 和 `assets/`。保留目录结构，启用 HTTPS、目录首页和视频范围请求。页面不收集密钥，不请求麦克风，不调用模型，也没有第三方统计脚本。
- 演示视频单独托管在官网根目录。取用上方 MP4 时核对 SHA-256 `9161541f6efe1fcf2489c3eda9b885fa66c8ccbfaccb5ba5b46000be93513d21`。本地预览点击播放会访问官网。视频使用项目界面、示例对话、内嵌字幕和原创配乐。网课和问路镜头为示意，未测量识别延迟。更新剪辑后请同步首页场景按钮的起止时间和封面。湖面与云朵为生成式插画，截图中的对话用于演示。
- 更新公开测试版时，一起检查设备要求、签名状态、下载链接和 Releases 中的 SHA256SUMS.txt。价格示例与 [费用说明](../Docs/Pricing.md) 同步，按分钟计算，最后统一取整。运行 `python3 -m unittest discover -s Scripts`。
- 若更换域名或路径，更新页面元数据、二维码、视频片尾及链接和两份项目自述文件。发布后验证手机与电脑布局、播放和拖动进度条、三个设备的教程、下载地址与校验值。

## 国内备用下载

[国内公开镜像](https://gitee.com/yifeilu/FastTranslate-OSS) 从 GitHub 公开库导入。安装包直接由用户所选的 GitHub 或 Gitee 提供，官网不代理。同步 Git 分支与标签不会同步发行附件。

每个版本先比对两边的标签提交，再把 GitHub 同一发布版本的原始安装包、Install.md 和 SHA256SUMS.txt 上传到 Gitee 发行版。检查[平台附件限额](https://help.gitee.com/repository/release/create)。如果某个文件超过限额，不要展示不可用的备用下载。

使用不带登录信息的网络请求下载所有附件，与 GitHub 逐个比对 SHA-256。确认无误后才添加对应版本的直链，并测试首页、教程和中英文文档。不要保存带临时签名的重定向地址。同步前确认镜像上没有独立提交，保留分支、标签和 Wiki。
