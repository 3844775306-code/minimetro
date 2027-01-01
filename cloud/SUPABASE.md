# 可选社区服务部署与审核

**本页面只介绍社区和排行榜。** 织轨 1.2.0 的邮箱账号使用[独立服务](../server/README.md)，与这里的匿名身份、登录状态、数据库配置和权限分开。账号功能无需开启社区。 本机作品库、分享码、示例和回放都能离线使用。玩家操作见[创意工坊](../docs/community.md)。

正式版导出脚本会在临时工程中关闭预置社区配置。Android 为邮箱和[调度公告](../docs/liveops.md)声明 Internet 权限。需要连接自有社区服务时，请在副本中配置地址与公开密钥，用 Godot 直接导出，并使用独立包名与签名。

## 选择运行方式

[云端客户端](cloud_service.gd)按顺序读取 `user://cloud_config.json`、`res://cloud/supabase_config.json`。两者均不存在时保持离线。无窗口测试始终不联网。

| 方式 | 配置及行为 |
| --- | --- |
| 纯离线 | 将 `{"enabled":false}` 写入用户配置。关闭社区云端读写，只使用本机成绩、缓存和示例 |
| 兼容旧服务 | 填入已部署的旧服务地址和公开密钥，省略 `community_v2` 或设为 `false`。保留旧版榜单和地图大厅接口，不创建新版社区会话 |
| 新版社区 | 部署下方脚本，在同一份配置中填写目标项目地址、公开密钥和 `"community_v2":true`。使用新榜单、审核和登录接口 |

```json
{
  "enabled": true,
  "url": "https://YOUR_PROJECT.supabase.co",
  "key": "sb_publishable_REPLACE_ME",
  "community_v2": true
}
```

只可填写目标项目的 publishable key 或旧版公开 anon key。**禁止把数据库密码、service_role、secret key 或审核者凭证放入工程、客户端或版本库。** 建议把自用配置放在用户目录，避免意外提交到仓库。正式服、测试服分开使用独立配置和用户数据目录。

## 先在隔离项目验证

1. 备份现有数据库与客户端配置。先在独立 Supabase 项目或数据库副本上执行完整的 [supabase_schema.sql](supabase_schema.sql)。脚本使用事务，兼容原项目的三张旧表，可以重复执行。分榜视图使用 PostgreSQL 15 及以上的 `security_invoker` 选项，详见 [Supabase 行级安全与视图](https://supabase.com/docs/guides/database/postgres/row-level-security)。
2. 保持 `metro_private` 不在 Data API 对外暴露的 schema 列表中。公开接口位于 `public`，写入主体来自 `auth.uid()`。审核、举报明细、封禁和原始提交记录均不允许普通客户端直接读取。按部署环境检查已有角色、策略与自定义函数的授权，参见 [保护 Data API](https://supabase.com/docs/guides/api/securing-your-api) 和 [数据库函数权限](https://supabase.com/docs/guides/database/functions)。
3. 开启 Supabase Auth 的匿名登录。客户端只在首次写入时注册或刷新匿名会话，浏览公开作品无需登录。上线前在目标项目验证匿名注册限制与防滥用设置。客户端目前没有验证码交互，启用强制验证码需要配套开发。[Supabase 匿名登录指南](https://supabase.com/docs/guides/auth/auth-anonymous)
4. 用独立的用户目录打开新版客户端。先浏览目录，再提交小型作品，以另一个客户端确认待审内容无法下载。通过审核后检查下载、复算、评价、举报、作者撤下、成绩提交和离线恢复。
5. **安排客户端和数据库同时切换。** 新脚本撤销旧版提交每日成绩、分图最高分、上传地图三个 RPC 的执行权，并限制读取账号列。旧客户端会失去部分榜单和写入能力。原有成绩保留在表内，默认 `checked=false`，不进入公开榜。已有地图沿用可见状态，建议正式切换前先检查存量作品。新建或更新的地图均进入待审状态。回退须同时恢复数据库和对应客户端配置。

[会话代码](community_service.gd)将刷新令牌单独保存在 `user://metro_session_<服务标识>.json`，访问令牌仅驻留内存。并发写入共用一次登录。无效的登录响应不会覆盖原有刷新令牌，也不会降级到旧版匿名接口。服务器拒绝已有身份时不会自动改用新账号。匿名身份绑定本机数据，清除浏览器站点数据、卸载应用或丢失令牌可能失去原身份和撤下权限。该文件含敏感数据，请勿打包或公开。详情见 [Supabase Auth 会话](https://supabase.com/docs/guides/auth/sessions)。

## 审核关卡与回放

正式运营需要安排有权限的审核人员。以下查询仅供数据库管理员在受信环境内执行。示例中的 `$1`、`$2`、`$3` 是参数化查询的绑定参数。请用数据库驱动传值，避免拼接玩家提交的文本。

```sql
select c.id, c.status, c.meta, c.created_at,
       (select count(*) from metro_private.flags f
        where f.item_id = c.id and not f.resolved) as open_flags
from metro_private.creations c
where c.status in ('pending', 'held')
order by c.created_at;

select payload from metro_private.creations where id = $1;
```

把查询返回的 `payload` 原文单独保存为 UTF-8 文本文件。切勿用下载来的脚本替换审核工具。使用与发布版本匹配的 Godot 工程离线验证。可以先用内置样例演练。

```powershell
$godot = "godot"
& $godot --headless --path . --import
$sample = (Resolve-Path -LiteralPath "data/samples/wuhan.mt12").Path
& $godot --headless --path . --script res://tools/review_creation.gd -- $sample
```

只有退出码为 0 且输出 `METRO_CHECK_OK` 才是通过。其后的 JSON 是独立计算出的完整元数据。退出码 1 表示无效作品，2 表示调用方式错误。工具会复算关卡中的建设操作、实际用时、送达数和星级。回放核对结构与几何数据，不代表运营成绩。工具不会连接数据库，也不会自行批准。

人工再检查标题、作者显示名、地形文字和实际内容。通过时绑定作品 ID、**工具输出的 JSON** 和审核说明。不要用提交者提供的元数据代替核验结果。

```sql
select metro_private.review($1, true, $2::jsonb, $3);
```

拒绝时只需作品 ID 和原因。

```sql
select metro_private.review($1, false, null, $2);
```

须核对返回值为 `true`。元数据不符或作品已撤下时无法批准。审核决定记录在 `metro_private.reviews`。同一身份对同一作品的重复举报不重复计数，累计三个不同身份的未处理举报会暂停展示。再次审核会结清该作品的未处理举报。撤下只阻止新下载，已经导入的本机副本仍可使用。

## 接口与限制

| 入口 | 行为 |
| --- | --- |
| `metro_catalog`、`metro_item` | 仅返回公开作品，目录按标题、作者和城市过滤。每批 20 件，额外一行判断下一页 |
| `metro_publish`、`metro_unlist` | 提交后为 `pending`，只有作者可以撤下自己待审或公开的作品。每个身份 24 小时最多提交 12 件 |
| `metro_react`、`metro_flag` | 一人一条评分和收藏记录，禁止给自己的作品打分或举报自己。举报类型为广告、不当内容和损坏 |
| `metro_map` | 旧式地图大厅使用单独的审核流程。核实地图名称、地形和资源后，管理员按 ID 更新 `public.metro_maps.visible`。非作者不能改写地图 |
| `metro_result` | 仅接受官方十二城的常规八种组合和每日挑战。检查模式、票款、送达和乘客总数、模拟步数及每日日期、种子和城市。每个身份每分钟最多接受 12 条记录 |
| `metro_daily_top`、`metro_best_top` | 只显示已核验成绩，每天或每个城市和模式组合分别保留前十名。选择公开列，不返回认证账号标识 |

每日挑战按玩家所在日期选城，服务端接收 UTC 当前日期前后各一天内的有效成绩。同一身份同一日期只接受一次。常规榜保留最高分。玩家可以在「设置 → 偏好与帮助」关闭成绩上传。

**校验边界**　客户端和数据库都检查成绩是否自洽，但数据库不会重跑整场常规对局。匿名身份也无法保证每位自然人只有一个账号。需要高可信竞赛成绩时，应在受控服务上独立验证游戏过程。作品审核的离线复算只证明这份关卡可用所附方案通关。

## 本地回归

常规 Godot 测试不需要 Node。可选的数据库测试用 PGlite 在内存中创建角色、模拟身份，重复安装脚本，验证权限、审核、分榜、封禁和归属。以下命令在工程根目录运行，将 Node 依赖放在独立临时目录。先导入 Godot 工程，`METRO_GODOT` 指向有控制台输出的可执行文件。

```powershell
$test = Join-Path $env:TEMP ("metro-db-" + [guid]::NewGuid().ToString("N"))
New-Item -ItemType Directory -Path $test | Out-Null
Copy-Item -LiteralPath "tests/community_db.mjs" -Destination $test
npm install --prefix $test --no-save --ignore-scripts '@electric-sql/pglite@0.6.4'
$env:METRO_GODOT = "godot"
node (Join-Path $test "community_db.mjs") --examples
```

成功时输出 `COMMUNITY DB PASSED`。省略 `--examples` 可只测数据库。若要复现从上一版升级，在工作目录提供上一版完整的 `legacy.sql` 并加 `--legacy`。测试不会连接托管项目。
