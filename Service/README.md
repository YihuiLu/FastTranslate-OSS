# Updates and aggregate counters / 更新与汇总计数

服务与翻译链路分离。客户端直接请求模型服务商，官网保留静态下载直链。计数服务停机不会阻止翻译、安装和手动下载。关闭客户端自动检查时也停止使用计数。详见[隐私说明](../PRIVACY.md)。

## 看数据

在服务器本机或通过 SSH 执行。没有对外的统计查询、上传错误日志或管理员接口。

```sh
python3 -I -B /opt/fasttranslate/metrics.py report
systemctl status fasttranslate-count.service fasttranslate-maintain.timer
journalctl -u fasttranslate-maintain.service -n 15
```

- 按北京时间统计今天、最近 7 天、30 天、365 天的累计值。浏览器从官网点击安装包会记录 `github` 或 `gitee`，跳转到托管平台下载。其他页面的直链不计入点击数。另可查询 [GitHub 发行附件的 download_count](https://docs.github.com/en/rest/releases/assets)，其中包含自动化验证和重复下载。Gitee 未返回此字段时留空。
- `first` 为这一份本地配置首次报告，`upgrade` 为已记录过的客户端版本发生变化，`active` 为同版再次使用。三者互斥。按天相加近似活跃客户端数，多天相加是活跃天次。启动检查有 24 小时间隔，长时间常驻、断网、关闭检查或重装会影响结果。没有全局标识，无法精确去重或统计只安装未打开的人。
- 公网计数允许匿名提交，用于观察趋势，不能用于结算。只接收平台、允许的版本和事件类别。请求体上限 256 字节，Nginx 分来源和全站限流。统计数据按天合并，滚动保留 365 天，备份只留 7 份。服务端错误仅记时间与 5xx 状态码。不采集应用崩溃日志、语音、翻译文本或密钥。

## 部署

在启用 HTTPS、Python 3.10+、SQLite、OpenSSL、curl 和 systemd 的 Linux 主机上使用。静态站点与此服务可以分开部署，只有官方域名的网页会上报下载点击。自行分发请更改三端服务地址和固定公钥，或关闭对应功能。

1. 将本目录的 Python 文件、`feed-public.txt` 和两个 `.nginx` 片段放在 root 管理的 `/opt/fasttranslate`。服务用户不得写此目录。将 service、timer 安装到 `/etc/systemd/system/`，将 `fasttranslate.logrotate` 安装到 `/etc/logrotate.d/fasttranslate`。在 `/etc/fasttranslate-versions` 写入 `FT_VERSIONS="1.3.0"`，新版本用空格追加，保留仍在使用的旧版。修改后重启计数服务。
2. 在 Nginx 的 http 内引用一次 `limits.nginx`，只在官网 HTTPS server 内引用 `count.nginx`，确认没有同名配置。执行实际服务的配置测试再平滑重载。公网只有 `POST /api/v1/count` 和静态 `GET /updates/v1.json`。计数进程只监听本机 18759 端口。运行 `systemctl daemon-reload` 和 `systemctl enable --now fasttranslate-count.service`。可通过本机 `curl -i http://127.0.0.1:18759/health` 确认返回 204。
3. 按[发布说明](../Docs/Publication.md)部署签名清单。首次启用 `systemctl enable --now fasttranslate-maintain.timer` 并运行 `systemctl start fasttranslate-maintain.service`。任务先备份数据库，再验证本机 HTTPS 证书、清单签名及计数服务。证书不足 14 天或核对失败会使任务报错，记录在系统日志。证书续期使用主机现有机制，独立验证续期及重载。此任务不向外发送通知。
4. 还原计数前暂停定时器及写入，先另存故障库。按日期核对 `/var/lib/fasttranslate/backup-日期.sqlite`，确认 `PRAGMA quick_check` 为 ok。保留状态目录的权限，以备份替换 `counts.sqlite` 后再启动并检查。备份在同一台主机，整机丢失时不可恢复。

## 更新信任链

客户端固定公钥，先验证 RSA/SHA-256 签名，再读取清单。1.3.0 只比较三段数字，因此首次发布 1.3.1 需递增补丁版本。1.3.1 起三端还比较同一版本的测试序号，正式版优先于同号测试版。Android 每次发行仍需递增 versionCode，Mac 需要递增构建号。旧客户端可忽略签名清单的可选 notes 字段。

下载地址由客户端按已知仓库、标签及文件名生成。按签名清单中的字节数和 SHA-256 核对下载。保留安装前确认和手动下载入口。定制 Mac 包使用独立的本机暂存目录和同一签名证书，不能直接用公开 DMG 覆盖。

更新清单签名不提供 Apple 公证或 Windows 发行签名。私钥只在离线可控的签发端使用，需要另作受保护备份。更换签名密钥前应先用旧密钥发布包含新公钥的客户端。旧密钥丢失或泄露时，停用清单并通过可信发布渠道通知用户手动升级。
