# 织轨账号服务

玩家操作和数据范围见[账号与隐私](../docs/account.md)。运行游戏无需在本机搭建服务。开发、测试和分发自己的变体时，请使用独立的测试环境和自己管理的服务地址。

[调度公告与运营后台](liveops/README.md)有独立的进程、数据目录与发布入口。下文只介绍账号服务。

## 组成

- [客户端](../cloud/rail_account.gd)只在玩家操作账号时联网。[纪录合并](../cloud/account_records.gd)与[服务端规则](progress.py)共同限定可同步内容。
- [账号服务](accounts.py)使用一个 Python 进程、Waitress 和本机 SQLite，监听 `127.0.0.1:17481`。HTTP 入口由反向代理提供 TLS。验证码与并发控制在同一进程内，重启后未使用的验证码失效。
- [发信适配器](delivery.py)通过 SMTP over TLS 提交中英文邮件。systemd 只注入发信配置。账号服务有自己的运行身份、密钥、会话、限流和数据目录，其他应用的账号与存档不在接口或数据模型中。
- 原生版本直接校验服务端证书。网页版通过[专用 HTTPS 网关](supabase/functions/railweft-account/index.ts)转发，网关只允许固定的上游、请求方法和操作名。[配额表](supabase/migrations/20261231051733_railweft_web_quota.sql)按分钟记录三类请求总数，不接收账号字段。公开版仍关闭[可选的排行榜和创作社区](../cloud/SUPABASE.md)。

## 本地验证

在工程根目录使用带 SQLite 和 scrypt 的 Python 3.11 或更高版本。测试使用临时目录、保留的 `.invalid` 邮箱与本地收件函数，不需要 SMTP 配置、Supabase 或生产账号。游戏测试使用 Godot 4.7.2 编辑器的控制台程序。

```powershell
$godot = 'godot'
& $godot --headless --path . --import
py -3.13 -B -m unittest discover -s server -p test_accounts.py -v
py -3.13 -B tests/account_flow.py $godot
& .\tests\verify_release.ps1 -Godot $godot -Extended -InterfaceMatrix
```

[服务测试](test_accounts.py)覆盖验证码重发、用途隔离、过期、失败投递、并发确认、重置和多账号合并。[场景测试](../tests/run_account.gd)由 [Python 驱动](../tests/account_flow.py)启动本机回环服务，操作大厅、设置和中英文表单，并用两个临时设备档案核对成绩。失败投递用例会故意模拟一次 `OSError`。

## 独立部署

1. 在支持 systemd 的 Linux 主机上准备 Python 3.11+、SQLite、Nginx 及 HTTPS 证书。用 `python3 -m pip download --only-binary=:all: --no-deps --require-hashes -r requirements.txt -d ./vendor` 获取锁定的 Waitress wheel。
2. 将 `accounts.py`、`delivery.py`、`progress.py` 以及下载的 wheel 放在独立的只读发布目录，使 `/opt/railweft/current` 指向它。[服务单元](railweft.service)中的 `PYTHONPATH` 对应当前 wheel 文件名。
3. 在项目和网站目录外创建仅管理员可读的 `/etc/railweft/mail.json`，字段为 `address` 和 `password`。后者使用邮件提供商的 SMTP 授权码。示例适配器使用 163 邮箱。其他提供商请调整主机和端口，保留证书校验。不要把邮件配置、账号密钥或数据库放进版本库、导出包、日志或客户端。
4. 安装服务单元，执行 `systemctl daemon-reload` 和 `systemctl enable --now railweft`。首次启动时自动生成自己的 `account.key` 与 `accounts.db`。备份时同时保护密钥和一致的数据库快照，缺失密钥时不要重新初始化已有数据库。
5. 在 Nginx 的 `http` 部分引入 [railweft.conf](railweft.conf)，在已配置证书的目标 HTTPS 虚拟主机内引入 [route.inc](route.inc)。先执行 `nginx -t`，通过后重新加载。仅对外提供 HTTPS。反向代理覆盖来源头并关闭账号路径的访问日志。避免记录请求体、上游响应和授权信息。
6. 将自己的原生 API 地址及信任的公开证书写入 `cloud/rail_account.gd` 的 `NATIVE` 和 `CERTIFICATE`。更换证书或域名前同步检查客户端和网关的信任链与主机名，并预留客户端升级时间。

### Web 网关

在 `server/` 下把 Supabase CLI 链接到自己管理的项目，核对远端迁移记录，仅应用此处的配额迁移。检查 RLS 已启用、匿名和普通登录身份均无表或 RPC 访问权。修改函数里的站点来源、上游和公开证书，执行 `supabase functions deploy railweft-account`，再设置游戏客户端的 `WEB` 地址。

浏览器只允许配置的正式站点及通过 HTTP 运行的本机预览。请求使用 JSON 和 `X-Railweft-Client: 1`。网关使用托管环境注入的服务端密钥调用固定配额 RPC。密钥不进入客户端。此服务使用自己的会话协议，`verify_jwt = false` 让首次注册和登录到达入口。每个受保护操作均由账号服务核验随机会话票据。CORS 和请求标记不能代替身份验证。免费托管项目若因不活跃被暂停，网页版账号请求会暂时不可用，原生直连和本机游戏仍可使用。

## 运行维护

| 操作 | 行为 |
| --- | --- |
| `GET /railweft/v1/status` 或直接 GET 网关地址 | 校验连通性，返回服务名和协议版本，不触发发信 |
| `POST /railweft/v1/account` | 请求体最多 24 KiB。不接受查询字符串。所有响应标记 `no-store` |
| `send` | 目的为 `bind` 或 `reset`。响应不披露邮箱是否注册或是否已投递。每个地址至少间隔一分钟。一次性验证码最长 5 分钟、最多 5 次尝试 |
| `bind`、`login`、`reset` | 绑定、登录、重置。绑定和重置需要对应邮件验证码。重置使全部旧会话失效 |
| `me`、`sync`、`logout`、`delete` | 已登录账号的状态、双向合并、退出和注销。退出可重复执行，注销还需当前游戏密码 |
| 重新部署 | 在新的只读版本目录先测试，再切换服务代码并仅重启此服务。回滚时保留同一数据目录，先核对数据兼容性。重启会使尚未使用的验证码失效 |

服务与网关代码均在 Godot 导出范围之外。所有发布前的收发、重置和注销流程都可在本机模拟。对正式环境进行连通性检查只需使用状态接口。
