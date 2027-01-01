# Railweft 运营服务

[操作指南](../../docs/liveops.md) · [游戏端读取](../../cloud/dispatch_feed.gd) · [投放与成绩](../../data/live_dispatch.gd) · [网页版网关](../supabase/functions/railweft-dispatch/index.ts)

服务端和启动器源码可公开。不要把部署密钥、账号或运营数据库、临时登录码、票据和运行配置放入版本库。开发环境使用独立地址、数据库与凭据。

## 接口边界

| 入口 | 用途 | 能访问的数据 |
| --- | --- | --- |
| `127.0.0.1:17482` | 私有调度台。只能通过服务器回环或获授权的 SSH 本地转发访问。没有公网反代 | 未登录只能访问静态资源和一次性登录入口。需要授权的请求在每次调用时检查会话和同源请求头 |
| `127.0.0.1:17483` | 独立的玩家 WSGI 入口，经 Nginx 对外提供唯一的 `GET /railweft/v1/dispatch` | 当前时间、协议版本和生效范围内的公开内容。无草稿、未来排期、发布说明、统计、写入或私有路由 |
| `/run/railweft-ops/operator.sock` | 本机 UNIX 套接字，权限 0600，检查对端 UID。授权 SSH 助手用它获取短时登录码和提供汇总 | 只接收预定义统计请求。账号库只读查询由独立的 [connect.py](connect.py) 执行，前端无法指定查询、路径或账号 |
| `/var/lib/railweft-ops/dispatch.db` | SQLite 单文件状态与历史。服务以自己的动态用户运行 | 草稿、版本号、修改时间、历史内容、操作说明与回滚来源。账号、会话和邮件配置由另一服务管理 |

一次性登录码 120 秒有效，成功交换后立即失效。浏览器会话保存在 JavaScript 内存，最长两小时。退出、通道关闭或服务重启都会结束对应授权。登录码不写入 URL 或命令行。客户端只接收白名单中的纯文本和内置枚举。分组在本机判断，不是数据保密措施。

统计读取使用 SQLite 只读连接和固定查询。每个账号只消费创建时间、最后同步时间和已合并的纪录。汇总包含会话和请求的计数，不含地址、账号标识、票据或个人纪录。统计连接失败时页面提示错误，不伪造零值。运营进程不需要邮件配置、账号密钥、账号库写权限或数据库通用查询接口。

## 本地测试

在项目根目录运行以下命令，使用 Python 3.11 以上与 Godot 4.7.2 标准版。测试创建临时数据库和隔离用户目录，不需要登录正式后台。

```powershell
$godot = 'godot'
& $godot --headless --path . --import
py -3.13 -B -m unittest discover -s server/liveops -p "test_console.py" -v
py -3.13 -B tests/dispatch_flow.py $godot
```

[服务测试](test_console.py)检查公开路由隔离、同源校验、单次登录、断开、过期、并发保存、时间边界、撤回、回滚和统计。[客户端测试](../../tests/test_live_dispatch.gd)也由常规模型测试执行。活动开局只使用内置城市，不接受远程地图、脚本或下载地址。

## 独立部署

1. 为自己的 Linux 主机准备 systemd、Python 3.12、Nginx 与已验证的 HTTPS 地址。按[账号服务说明](../README.md)部署相同结构的账号库。若只需要发布功能，可保持统计不可用。
2. 在 `/opt/railweft/ops/releases/<版本>/` 下保留仓库目录结构，复制 `server/liveops/`、`art/railweft.svg`、`web/day.webp`、`web/night.webp`、`web/RailweftLatin.woff2`。在该版本根目录放入[指定版本](../requirements.txt)的 Waitress wheel。代码由部署用户拥有，运行用户只读。切勿允许 Web 进程修改 SSH 助手或其 Python 导入路径。
3. 将 `/opt/railweft/ops/current` 指向新版本。安装 [railweft-ops.service](railweft-ops.service)，执行 `systemctl daemon-reload` 和 `systemctl enable --now railweft-ops`。状态目录与套接字目录由 systemd 创建。首次启动建立 R0 空白版本，升级时使用原状态目录。
4. 在 Nginx 的 HTTP 块和指定 HTTPS 虚拟主机中分别引入 [railweft.conf](../railweft.conf) 与 [route.inc](../route.inc)。已配置账号服务时，仅更新已有的路由片段。检查 `nginx -t` 通过后再重新加载。只转发公开读取端口 17483，禁止将 17482 或套接字暴露到公网。
5. 在 [PowerShell 启动器](../../tools/liveops/Open-Console.ps1) 设置自己的已验证 SSH 目标、密钥文件和主机指纹文件。当前配置使用已有服务器运维身份执行固定的 `connect.py` 命令。不要把部署密钥发给普通运营人员。为其他操作员另行配置最小权限的受限 SSH 命令、指定端口转发和相应的套接字身份校验。
6. 原生客户端使用 [账号模块](../../cloud/rail_account.gd) 中的公开证书校验固定服务器。网页版另行部署 `railweft-dispatch`，使用 [config.toml](../supabase/config.toml) 中的函数配置，核对证书、站点源、固定读取地址及游戏内目标。读标记与客户端一致，它是公开协议的一部分，不授予后台或 Supabase 数据库权限。此函数没有数据库迁移或发信操作。
7. 用启动器的 `-SelfTest` 验证本机转发、登录和只读接口。新部署的玩家接口应返回协议 1，`notice` 与 `event` 均为空。切勿在正式服发布测试消息。

## 升级与回滚

- 变更前先使用 SQLite 在线备份或在停止运营服务后备份完整状态，限制备份访问。不要将账号数据库混入运营目录。
- 状态兼容时切换版本软链接并只重启 `railweft-ops`。若检查失败，恢复先前代码、与其匹配的 Nginx 配置与服务单元。不要重置玩家数据。管理会话需要重新建立。
- 内容回滚直接用「发布历史」。写操作携带当前编辑序号，事务内校验并生成单调递增的版本号。冲突返回 409。撤回或回滚后仍须重新核对保留的草稿。
- 无人打开公告时，游戏无需访问排期接口。正式版未启用遥测或活动成绩上传。客户端不依赖运营服务维持正在运行的游戏。
