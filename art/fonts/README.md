# 织轨字体

游戏使用本地字库，运行与导出时无需另装字体。网页入口使用单独生成的 WOFF2 子集。标志和品牌字标仍由原有矢量图绘制。

| 文件 | 用途 | 来源 |
| --- | --- | --- |
| `RailweftLatin.ttf`、`web/RailweftLatin.woff2` | 英文、数字和通用符号 | [Inter 4.001](https://github.com/google/fonts/tree/main/ofl/inter)，光学尺寸固定为 14，保留比例数字和等宽数字 |
| `RailweftHan.ttf`、`web/RailweftHan.woff2` | 内置中文与全角标点 | [Noto Sans SC 2.004](https://github.com/google/fonts/tree/main/ofl/notosanssc) |
| `NotoSansSC-Regular.otf` | 玩家输入、导入作品中的其他中文字符 | [Noto Sans SC Regular 2.002](https://github.com/notofonts/noto-cjk)，原文件未改动 |

两套子集已更名，保留 400 至 700 的可变字重。三个字族的版权信息和 SIL Open Font License 1.1 全文随游戏一起分发，见[第三方许可](../THIRD_PARTY_NOTICES.txt)。在游戏内可打开「乘车指南 → 许可 → Noto Sans SC + Inter」。

## 排版约定

- [UiFonts](../../ui/ui_fonts.gd) 按字重、数字样式、字距和行距缓存字形。正文 400，次级标签 500，按钮和常用数据 600，城市名称及主标题 700。中文大标题稍放宽，较大的英文标题收紧字距。
- 时钟、站号、价格和库存使用 Inter 的 `tnum`，英文说明仍使用比例字宽。普通段落按实际字高换行。多行文字先收回额外行距，再缩小字号。
- [界面绘制](../../ui/transit_panel.gd) 使用当前窗口和分栏的实际比例。新增按钮请复用现有组件。地名字号依据镜头缩放分档。地名与车站、轨道冲突，或超出可见地图边缘时会暂时隐藏。镜头移回后会恢复。选城页的线路按钮和图例单列在地图下方。
- 预览与 PNG 线路图使用内置字形。SVG 仍保留可编辑的文字、字重及字体名称，外部查看器会按本机可用字体渲染。

## 更新字库

工程里已包含生成好的 TTF 和 WOFF2 文件。修改内置文字时，从工程根目录运行覆盖检查。以下示例使用独立的 Python 3.13 环境。

```powershell
python -m pip install fonttools==4.69.1 brotli==1.2.1
python tools/build_type.py --check
```

如有缺字，准备上表链接中的 `Inter[opsz,wght].ttf` 和 `NotoSansSC[wght].ttf`。示例把两个原文件放在工程外的同级目录并分别改名为 `Inter.ttf` 和 `Noto.ttf`。脚本核对原文件的 SHA-256，随后生成游戏和网页各自使用的字符集。

```powershell
python tools/build_type.py --inter ../Inter.ttf --noto ../Noto.ttf
python tools/build_type.py --check
godot --headless --path . --import
godot --headless --path . --script res://tests/run_tests.gd
```

源字库版本的散列值保存在[生成脚本](../../tools/build_type.py)中。上游发布新版后，复核字形、授权与布局结果，再更新版本和散列值。新增运行时文字目录或动态生成的符号，也要更新该脚本的扫描范围。涉及界面布局的更改请继续运行[中英文与三档字号测试](../../docs/interface-validation.md)。
