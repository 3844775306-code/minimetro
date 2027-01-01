[![织轨 Railweft — 穿山越江，送每个人回家](docs/press/cover.png)](https://3844775306-code.github.io/minimetro/)

# 织轨 Railweft

[**在线游玩**](https://3844775306-code.github.io/minimetro/play.html)　·　[Windows x64](https://github.com/3844775306-code/minimetro/releases/download/v1.2.0/Railweft-1.2.0-windows-x64.exe)　·　[Android APK](https://github.com/3844775306-code/minimetro/releases/download/v1.2.0/Railweft-1.2.0-android.apk)　·　[72 秒预告片](https://3844775306-code.github.io/minimetro/trailer.mp4)　·　[English](#railweft-in-english)

六座车站，一条河，只够造一座桥。**你会把哪两站连起来？**

《织轨》是一款单人地铁规划游戏。按住车站画出线路，列车就会出发。河流、山脊和禁建区决定路线能从哪里经过。新站不断出现，早高峰的换乘站慢慢挤满了人。这时，你可以延长现有线路，也可以让一辆车只跑最忙的那几站。

[![重庆的列车穿过中梁山与铜锣山，沿两江接驳](docs/press/network.png)](docs/press/network.png)

## 从哪里开始

**1.2.0 新增调度公告。** 在大厅点「调度公告」或按 **B**，可以查看公告和限时城市挑战。活动开放时，每个人从同一座城市、同一组开局条件出发。目标是在时间用完或车站过载前送达指定人数。活动成绩只存在本机，不占每日挑战机会。[操作指南](docs/play.md#调度公告和限时挑战) · [版本说明](docs/release.md)

**换设备时，想保留自己的纪录？** 在大厅点「绑定邮箱」，用邮件里的 6 位验证码设置游戏密码。先在旧设备点「合并进度」，再在新设备登录同一账号，也点一次「合并进度」。不用账号也能玩。

[![织轨的邮箱绑定入口，支持登录已有账号和找回密码](docs/press/account.png)](docs/account.md)

[账号、存档与隐私](docs/account.md)　·　[部署独立账号服务](server/README.md)

| 你想玩什么 | 在主菜单选择 |
| --- | --- |
| 从第一条线学起 | 点「开始旅程」或按 T。已有存档时，可在「更多玩法」里重温教程 |
| 只用一座桥连通两岸 | 「调度解谜」第 1 关。1 星限时 105 秒，3 星只给 85 秒 |
| 把同一张路网经营到 2035 年 | 「城市战役」。12 座城市各有 3 期，已有的线路和车队会留到下一期 |
| 自己排班、试跑 | 选「新开一局 → 发展」，开局后点已接线的车站，再点「查看调度方案」比较两套排班 |
| 做一道题给朋友 | 在「线路工坊」布站并亲自通关，用「创意工坊」交换分享码 |

| [武汉夜班车](docs/press/night.png) | [香港跨港线](docs/press/harbour.png) |
| --- | --- |
| ![夜间武汉、长江和东湖禁建区](docs/press/night.png) | ![香港维港两岸的换乘线路](docs/press/harbour.png) |
| [限时调度解谜](docs/press/puzzle.png) | [自制关卡](docs/press/workshop.png) |
| ![逆向通勤的 3 批定向乘客](docs/press/puzzle.png) | ![江上灯火编辑界面](docs/press/workshop.png) |

## 要为节省两条隧道多绕 1.4 秒吗

[![武汉路网蓝图，对比桥隧、耗时与返还款](docs/guide/ui-compare.webp)](docs/press/compare.png)

图里的武汉线路要跨过两处水面。选最短走向，全程约 13.5 秒，用两座桥、两条隧道。选「节省工程」，约 14.9 秒，不用隧道，还能收回 5 金。按 **P** 可以在施工前比较三种方案，看看桥隧能不能留给下一条线。

## 下载与存档

- **网页版**支持 WebGL 2。[在浏览器启动](https://3844775306-code.github.io/minimetro/play.html)，首次加载后进度保存在当前浏览器。清除站点数据会影响存档。
- **Windows** 直接运行 [单文件 EXE](https://github.com/3844775306-code/minimetro/releases/download/v1.2.0/Railweft-1.2.0-windows-x64.exe)，无需另装 Godot。文件未做 Windows 代码签名，系统可能提示未知发布者。
- **Android 7.0+** 安装[已签名 APK](https://github.com/3844775306-code/minimetro/releases/download/v1.2.0/Railweft-1.2.0-android.apk)，支持横竖屏。单指布线，双指缩放和平移。可覆盖安装 1.0.0 和 1.1.0 正式版，Preview 体验版使用独立存档。
- [1.2.0 正式发布页](https://github.com/3844775306-code/minimetro/releases/tag/v1.2.0)提供离线网页部署包、校验值和[媒体包](https://github.com/3844775306-code/minimetro/releases/download/v1.2.0/Railweft-1.2.0-press-kit.zip)。只在你点「合并进度」时同步常规成绩、成就、解谜与战役通关纪录。未完对局、每日挑战、设置和工坊作品留在本机。关卡和回放可以通过 `MT12.` 分享码交换。

## 玩法指南

[第一次发车与操作表](docs/play.md) · [十二城地形](docs/terrain.md) · [城市战役](docs/campaigns.md) · [三星成就与解谜](docs/mastery.md)

[运营和存档](docs/operations.md) · [布线与城市经营](docs/planning.md) · [蓝图与调度室](docs/dispatch.md) · [线路工坊](docs/workshop.md) · [分享与回放](docs/community.md)

## 从源码运行

使用 **Godot 4.7.2** 导入 `project.godot`，按 **F5**。在 Windows 上也可以用 PowerShell 7 运行以下命令。将 `$godot` 换成本机 Godot 控制台程序的路径。

```powershell
$godot = 'godot'
& $godot --headless --path . --import
& $godot --path .
```

- [1.2.0 构建与测试](docs/release.md) · [界面测试记录](docs/interface-validation.md) · [验证脚本](tests/verify_release.ps1) · [三端导出脚本](tools/export_release.ps1)
- [运营调度台](docs/liveops.md) · [发布服务与隔离验证](server/liveops/README.md) · [中英文字体](art/fonts/README.md)
- [账号服务与隔离测试](server/README.md) · [可选社区服务](cloud/SUPABASE.md) · [第三方许可](art/THIRD_PARTY_NOTICES.txt) · [宣传资料与截图说明](docs/press/README.md)

## Railweft in English

[Play in English](https://3844775306-code.github.io/minimetro/play.html?lang=en) · [Watch the trailer](https://3844775306-code.github.io/minimetro/trailer.mp4) · [Get the desktop or Android build](https://github.com/3844775306-code/minimetro/releases/tag/v1.2.0)

Six stops. One bridge. Which two stops would you connect? Plan a metro through mountains, rivers and growing neighborhoods. Keep a network running across three eras, solve 12 timed dispatch puzzles, or design a challenge and share it with a friend. English is available in Settings.

**New in 1.2.0** — Open **Dispatch** in the lobby or press **B** to check for news and limited-time challenges. Each challenge has a fixed city, seed, timer and delivery target. Event scores stay on your device. You can play offline when there is no event.

**Changing devices?** Choose **Link email** on your original device. Verify the code, set a game password and select **Merge records**. Sign in on your next device and merge again. This keeps the higher scores, best times, medals and cleared campaign stages. Runs, creations, daily challenges and settings stay on each device. You can play offline without an account. [Account and privacy guide](docs/account.md#account-and-privacy)

[![跨江列车与客流热图](docs/press/heat.png)](https://3844775306-code.github.io/minimetro/?lang=en)
