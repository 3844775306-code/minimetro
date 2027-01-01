# 织轨账号与隐私

[在线游玩](https://3844775306-code.github.io/minimetro/play.html) · [下载正式版](https://github.com/3844775306-code/minimetro/releases/tag/v1.2.0) · [English](#account-and-privacy)

**不注册也可以玩。** 绑定邮箱后，可以用同一账号在 Windows、Android 和浏览器之间手动合并游戏纪录。即使断网，仍可继续玩本机的对局。

## 第一次绑定

1. 在发车大厅点「绑定邮箱」。手机竖屏时入口在右上角，也可以从「设置 → 存档 → 邮箱账号」进入。
2. 填写邮箱地址，点「获取验证码」。在 5 分钟内填入邮件中的 6 位数字。不要把验证码转发给他人。
3. 设置专门用于《织轨》的游戏密码，至少 10 个字符，最多 128 个 UTF-8 字节。不要填写邮箱本身的密码。
4. 点「验证并绑定」。账号页会显示打码的邮箱和本机纪录。**第一次备份需要再点「合并进度」**。

![织轨绑定邮箱页面](press/account.png)

## 换一台设备继续积累纪录

先在原设备打开「我的账号」，点「合并进度」，等页面显示成功。然后在新设备点「绑定邮箱 → 登录」，用同一邮箱和游戏密码登录，再点一次「合并进度」。两台设备后来都玩过时，可以依次在两边合并，最后回到第一台再合并一次，就能让两边都拿到最新纪录。

| 项目 | 合并规则 |
| --- | --- |
| 常规玩法与内置城市的最高分 | 各模式、各城市分别保留高分 |
| 成就与城市挑战 | 每项保留历史最高进度 |
| 调度解谜 | 每关保留较高星级和较短通关时间，新旧版分别计算 |
| 城市战役 | 每城保留较高的已通关阶段 |
| 当前路网、战役中的列车与乘客、手动和自动存档、沙盒 | 留在本机。其他设备不会恢复运行中的对局 |
| 设置、玩家昵称、设备标识、每日挑战、工坊作品和回放 | 留在本机。作品与回放可用[分享码](community.md)转移 |

**这是双向合并。** 例如本机经典模式最高分 800、云端 600，解谜用时本机 75 秒、云端 68 秒。合并后两边保留 800 分和 68 秒。登录或退出不会切换本机档案。在共用设备上合并，会把这台设备已有的纪录并入当前账号。只在你自己的档案上操作。

## 收不到邮件或忘了密码

- 核对地址，检查垃圾邮件。两次请求至少间隔 60 秒。验证码只能使用一次，连续输错 5 次后需重新获取。重新申请请使用同一用途的最新邮件。
- 已绑定的邮箱直接选「登录」。只有尚未绑定的邮箱会收到绑定码，已绑定的邮箱才会收到重置码。其他游戏账号与《织轨》互相独立。
- 从「登录 → 忘记密码？」或「我的账号 → 修改密码」请求重置码，输入邮箱、重置码和新游戏密码。成功后所有设备都需要重新登录。
- 如果点「验证并绑定」后网络中断，先试着用刚设置的密码登录。服务器可能已经完成绑定。如果登录失败且不确定状态，可到「忘记密码？」请求重置码。
- 网络中断时请先保留原设备的数据。恢复连接后核对状态，再次合并不会重复累计成绩。清除浏览器数据、清除应用数据或卸载前，请另行保留作品分享码。

## 登录和注销

默认仅在本次运行中保留登录，有效期最长 12 小时。勾选「记住登录」后，本机保存会话票据和到期时间，最长 30 天。只在私人设备上选用，勿公开或分享游戏数据目录。一个账号最多保留 8 个会话。

「退出登录」清除本机登录，在线时还会撤销当前会话。离线退出无法确认服务器是否撤销。担心丢失的设备仍然有效，可重置密码使所有会话失效。

「我的账号 → 注销账号」需要再次输入游戏密码并点「永久注销」。成功后账号、云端纪录和全部会话会永久删除。本机进度与作品仍然保留。

## 数据如何使用

- 大厅「调度公告」使用独立的只读请求。打开、刷新或开始挑战时才获取排期。请求不带邮箱、账号会话、存档或分组。网络服务商仍会处理建立连接所需的网络信息。分组与活动最佳成绩留在本机，清除站点或应用数据可能移除它们。
- 私有调度台只展示汇总数据，包括现有账号的绑定日期分布、最近同步日期、会话和请求总数、已合并的城市与关卡纪录分布。调度台不显示单个账号的邮箱、票据或存档。没有全体玩家的实时在线人数或关卡尝试数据。
- 游戏启动和普通游玩无需联系账号服务。主动打开已记住登录的账号页时，游戏会核对会话。请求验证码、绑定、登录、重置、合并、退出和注销时会连接服务。
- 邮箱地址用于匹配账号、按需投递验证码。账号库保存带密钥的地址摘要、打码提示、带盐的密码校验值、会话摘要和时间信息。合并时仅传上述内置数字纪录。账号库不保存完整邮箱、明文密码或明文票据。验证码只在内存中按摘要校验。
- 账号服务通过加密连接接收请求。Windows 和 Android 直接连接账号服务，网页版通过 Supabase 的 HTTPS 网关转发。网关需要处理请求内容，限流表只保存各类请求的分钟计数。发信服务需要处理收件地址和邮件内容。
- 为防止滥发，账号服务对来源地址和收件地址使用带密钥的摘要限流。限流只统计最近一小时，后续受限操作会清理过期计数和过期会话。注销后短期限流仍然生效。邮件服务商与网络服务商可能保留自己的投递或访问记录。
- 账号与社区排行榜、作品分享码相互独立。游戏不会把邮箱放进排行榜、作品码或回放。请勿在作品名称、公开留言或问题报告中填写个人信息、密码、验证码或票据。

[账号服务源码和部署说明](../server/README.md) · [存档文件位置](release.md#存档和兼容性)

## Account and privacy

You can play offline without registering. Choose **Link email** in the lobby or **Settings → Saves → Email account**. Request a six-digit code, create a separate game password (at least 10 characters, up to 128 UTF-8 bytes) and select **Verify & link**. Never enter your mailbox password. Codes expire after five minutes or five wrong attempts. Wait at least 60 seconds before requesting another code.

Choose **Merge records** on the original device, then sign in on the other device and merge again. This combines official scores, medals, puzzle stars, faster completion times and cleared campaign stages. Each device keeps its own active runs, maps, creations, settings and daily attempts. Signing in and out leaves local data in place. Only merge a local profile that belongs to you.

If a connection drops while linking, try signing in with the password you just set. The account may already exist.

Sessions last up to 12 hours by default. Remembering a session stores a ticket and expiry locally for up to 30 days. Only do this on a private device. **Forgot password?** sends a reset code to a linked address and a successful reset revokes all sessions. **Sign out** removes the local ticket. Offline sign-out cannot confirm remote revocation. **Delete** requires the game password and permanently removes the account, its cloud records and sessions. Local progress remains.

Dispatch is a separate read-only feed. Opening, refreshing or joining requests the current schedule without an email, account session, saved game or group identifier. Providers still process the network connection. Challenge records and the rollout group stay local. The private console shows aggregate counts and distributions of merged records. It has no individual account view.

Account requests use HTTPS. Native clients contact the account service directly. The web version uses a Supabase gateway to forward requests. Its quota table holds aggregate minute counts. The mail provider handles the recipient address and message. The account database keeps a keyed address digest, masked hint, salted password verifier, session digests, timestamps and any records you choose to merge. Codes are verified in memory. Rate limits use keyed digests for a rolling hour and expired entries are cleaned up on later requests. Provider logs can follow separate retention policies. Never share tickets, passwords or codes.
