# 织轨 Railweft 1.2.0

[在线游玩](https://3844775306-code.github.io/minimetro/play.html)　·　[下载与校验](https://github.com/3844775306-code/minimetro/releases/tag/v1.2.0)　·　[第一次发车](play.md)　·　[预告片](https://3844775306-code.github.io/minimetro/trailer.mp4)

**三个平台都可以从大厅进入「调度公告」。** 按 B 或点击旗帜，查看排期内的公告与限时挑战。没有排期时显示空白状态。离线游玩无需注册。[账号与隐私](account.md) · [图解操作](interface.md) · [早期界面实测](interface-validation.md)

## 版本内容

- **限时挑战。** 可在 12 座内置城市中安排 3、5 或 8 分钟的挑战，指定开局种子、补给与送达目标。以游戏内时间为准，倒计时结束或车站过载时结算。活动有独立的本机最佳成绩，提前离开不计分。
- **调度公告。** 支持中英文、长文分页、触控和键盘。打开、刷新和开始挑战时才会读取排期。开始时复核活动，已开局时可继续完成。
- **私有运营调度台。** [维护指南](liveops.md)介绍统计口径、保存草稿、定时生效、分组投放、核对与回滚。默认没有任何公告或活动。旧客户端不读取排期。

- **邮箱账号。** 可以验证邮箱、登录、找回密码、选择记住登录或注销账号。手动合并常规成绩、成就、解谜和战役通关纪录。当前对局和工坊作品留在本机。
- **界面与调度。** 发车大厅、新旧存档预览、蓝图走向比选、调度撤销、分享预览、三档字号和等宽数字。
- **12 座城市，36 个战役阶段。** 主菜单可直接进入「城市战役」。从 1990 年一路经营到 2035 年，保留上一期的线路、车辆与乘客。
- **桥梁、隧道和禁建区。** 线路自动避开禁建区，桥隧不足时寻找可行绕路。可以在蓝图中比较走向、工程费和时间。
- **调度和解谜。** 12 道关卡分别设定三星时限，后八关含定向乘客。成就与城市挑战共 24 项，最高 72 星。
- **编辑和分享。** 创建地形、设计关卡、导出建设回放，使用 `MT12.` 分享码和朋友交换。
- **横竖屏操作。** 单指布线时放大吸附范围并显示反馈，双指平移缩放。旋转屏幕、触摸取消或 Android 返回键会中止未提交的编辑。调度室编号避让站点与车辆。

## 安装与兼容

| 文件 | 使用方法 |
| --- | --- |
| [Windows x64](https://github.com/3844775306-code/minimetro/releases/download/v1.2.0/Railweft-1.2.0-windows-x64.exe) | 直接运行，资源已嵌入。没有 Windows 代码签名。若显卡驱动不支持默认渲染方式，可在启动参数中指定 `--rendering-method gl_compatibility` |
| [Android APK](https://github.com/3844775306-code/minimetro/releases/download/v1.2.0/Railweft-1.2.0-android.apk) | Android 7.0 及以上，ARM64、ARMv7 和 x86-64。应用 ID 为 `io.github.u3844775306.railweft`，版本码 10200 |
| [Web ZIP](https://github.com/3844775306-code/minimetro/releases/download/v1.2.0/Railweft-1.2.0-web.zip) | 解压后用 HTTP 服务打开 `index.html`。直接玩可进入 `play.html`，需要 WebGL 2。服务器应将 `.wasm` 作为 `application/wasm` 提供 |
| [媒体资料](https://github.com/3844775306-code/minimetro/releases/download/v1.2.0/Railweft-1.2.0-press-kit.zip) | 图标、字标、封面、海报与 14 张游戏截图 |
| [预告片 MP4](https://github.com/3844775306-code/minimetro/releases/download/v1.2.0/Railweft-1.2.0-trailer.mp4) | 1920 × 1080，60 fps，H.264 + AAC，72 秒。沿用 1.1 候选版预告片，部分菜单和字体与正式版有区别 |

校验文件与下载包在同一版本的 [SHA256SUMS.txt](https://github.com/3844775306-code/minimetro/releases/download/v1.2.0/SHA256SUMS.txt) 中。Windows 可在下载目录打开 PowerShell，运行 `Get-FileHash -Algorithm SHA256 .\Railweft-1.2.0-android.apk` 比对。APK 的签名证书 SHA-256 指纹如下。

```text
0fa75f4742e3d9b381fd349046e42d2002bcbb387faa415f8b3a8793e8151db7
```

## 存档和兼容性

正式版默认在设备上保存成绩和作品。每日记录支持未署名玩家。Android 为邮箱和调度公告声明网络访问权限。邮箱账号与[可选的联网社区](../cloud/SUPABASE.md)彼此独立。公开包的社区联网功能仍然关闭。

- Windows 沿用旧档案目录 `%APPDATA%\Godot\app_userdata\MiniMetro`，无需把存档放到 EXE 旁。
- Android 可从 1.0.0 或 1.1.0 正式版原地升级。Android Preview 和 Windows 候选包的私有存档与正式版分开。若测试版已有作品，请先导出分享码。
- Web 的存储由浏览器管理。隐私模式、清理站点数据和切换浏览器都可能影响进度。网页账号和公告网关仅支持官方站点和本机 HTTP 预览。自行托管其他域名时需配置[自己的网关](../server/README.md#web-网关)。

升级前可在 Godot 编辑器的项目菜单中打开用户数据文件夹，关闭游戏后备份本机档案与作品。请勿分享账号票据或整个 `user://`。升级后不建议用早期版本继续写入同一目录。

| 内容 | 文件与兼容策略 |
| --- | --- |
| 玩家档案 | `profile.json` 采用格式 2。首次升级格式 1 时保留 `profile.json.pre13`，无版本字段的档案升级时保留 `profile.json.pre12`。常规备份为 `profile.json.bak`。主档损坏时尝试读取备份。识别到未来格式时限制写入 |
| 历史纪录 | 保留玩家标识、设置、每日机会、分图纪录和解谜进度。旧版解谜另存星级和时间，选关页可切换。成就按每关跨版本最高星级继承。旧键 `classic_manager`、`classic_endless` 迁移至 `manager`、`endless`，若有冲突取高分 |
| 对局续存 | 当前格式为 5，可读 1–4。旧发展局保留原模拟规则，新开发展局启用特殊地标和站区演变。普通自动、手动槽各自保留两代，沙盒单独保存。读取时跳过损坏副本，写入会保护较新版本的副本 |
| 战役 | 每城的当前进度为 `metro_campaign_<城市>_live_{a,b}.bin`。用 0、1、2 替代 `live` 分别对应三期开局，互不占用常规存档 |
| 自制内容 | 自制地图在 `custom_maps.json`，六个设计槽以 `metro_design_` 开头。作品目录为 `metro_gallery.json`，作品正文和作者参考记录分别以 `metro_item_`、`metro_win_` 开头。仅复制目录无法恢复正文 |
| 限时活动 | `dispatch-v1.json` 保存本机投放分组与最多 64 项活动最佳成绩，无账号标识。活动没有续存槽，不参与普通成绩、每日挑战或邮箱合并 |
| 邮箱登录 | 选择「记住登录」后在 `railweft_login.json` 存放会话票据和到期时间。不要复制给他人或加入反馈日志。注销和退出不会清除游戏档案 |
| 可选社区 | 本机缓存为 `cloud_sim.json`。启用新版社区后，刷新令牌在独立的 `metro_session_*.json` 中，不能随作品或日志公开。清除浏览器站点数据可能同时清除本机进度与匿名身份 |

## 从源码构建

用 Godot 4.7.2 标准版和匹配的导出模板。导入 `project.godot` 后按 **F5**。以下命令在工程根目录使用 PowerShell 7，`$godot` 可改为本机控制台程序的完整路径。生成网页宣传图还需要 FFmpeg（含 libwebp）。

```powershell
$godot = 'godot'
& .\tools\export_release.ps1 -Godot $godot -Platforms Windows,Web,Press
```

构建脚本将运行所需源码复制到临时目录，关闭预置社区配置，保留用户主动使用的邮箱和调度公告入口，再分别导入并使用发布模板导出。服务端代码和发信配置不随游戏分发。在 1.2.0 源码中，默认输出位于 `build/1.2.0/`，文件不会进入 Git。若需完全自包含的网页版，可在上面的命令中追加 `-Trailer .\Railweft-1.2.0-trailer.mp4`。无本机视频时，源码构建的首页会在点开预告片时使用正式站点视频。

Android 需要 JDK 17、Android SDK 及 Godot 中已配置的 Android 导出路径。在本地签名环境中设置以下三个进程环境变量，私钥和口令均由构建者自行保管。

- `GODOT_ANDROID_KEYSTORE_RELEASE_PATH`
- `GODOT_ANDROID_KEYSTORE_RELEASE_USER`
- `GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD`

```powershell
& .\tools\export_release.ps1 -Godot $godot -Platforms Android
```

自行签名的 APK 无法覆盖官方签名版本。分发自己的变体前请修改应用 ID。发布脚本只负责本机构建，不执行上传。

## 如何复测

```powershell
& .\tests\verify_release.ps1 -Godot $godot -Extended -PuzzleBalance -InterfaceMatrix -DesktopWindow
py -3.13 -B -m unittest discover -s server -p test_accounts.py -v
py -3.13 -B tests/account_flow.py $godot
py -3.13 -B -m unittest discover -s server/liveops -p test_console.py -v
py -3.13 -B tests/dispatch_flow.py $godot
```

验证脚本使用隔离的用户目录。默认覆盖资源导入、启动、模型、场景交互、两个分享码示例及损坏样本拒收。附加开关检查以下项目。

| 项目 | 测试内容 |
| --- | --- |
| 运营 | [后台测试](../server/liveops/test_console.py)验证时间边界、版本冲突和会话隔离。[场景验证](../tests/dispatch_flow.py)只连接临时回环服务，覆盖空排期、翻页、横竖屏、报名时撤下和恢复、倒计时与成绩隔离 |
| 邮箱 | [隔离账号测试](../server/README.md#本地验证)使用临时数据库和模拟邮箱，覆盖重发、过期、跨设备合并、重置、注销以及表单触控 |
| 界面 | 中英文与三档字号，包含多种窗口和屏幕方向。桌面窗口模式另查关闭与音频释放 |
| 解谜 | 种子 2026，每关 96 套自动方案。各关至少有一个解，且通过数逐关下降。[逐关结果](mastery.md) |
| 地形 | 12 城各 300 组，覆盖自动绕行、翻转和不可建造情况 |
| 调度 | 60 站、80 列车、12,000 名乘客，两次各运行 7,200 步并核对结果 |
| 长局 | 遍历 12 城，每城经营 6 周，检查联通、清客和过程快照 |

发布时对 Windows 独立程序、Edge 的触摸输入和 Android 15 x86-64 模拟器做了运行检查。未经实体 ARM 手机或所有浏览器验证。
