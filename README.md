# Path of Building Community（PoE2）简体中文汉化

一个非侵入式的 [Path of Building Community（PoE2）](https://github.com/PathOfBuildingCommunity/PathOfBuilding-PoE2)简体中文覆盖层。PoB 的文件一个都不改：启动时由 `LaunchZh.lua` 引导原版程序，把它画出的英文文本查表换成中文，查不到译法的行保持原样。

覆盖的范围：

- PoB 自己的界面文字（标签、提示、确认框……），手工维护在 `zh.lua`；
- 游戏命名的东西（物品底材、技能、天赋、职业、关键词弹窗……），从游戏自己的中文数据生成；
- 装备的词缀行、天赋节点行、技能描述、传奇装备的传奇措辞，按游戏 stat descriptions 的措辞重新成文，数字回填原位；
- 下拉框里以 `#` 占位的词条按骨架匹配成文；
- 中文等宽字符由 `font.lua` 从字形图集绘制（宿主的位图字体只有 128 个字形），并接回中文输入法的候选提交。

## 快速开始（Windows）

前置：Python 3.10 或更高、Pillow（`python -m pip install Pillow`），以及本机的 PoE2（WeGame 版）安装——只有重建汉化数据时需要，跑一次就够。

先一次性把 [PoB Community 的便携版](https://github.com/PathOfBuildingCommunity/PathOfBuilding-PoE2/releases)（Portable zip）解压到仓库的 `pob\`：之后 PoB 会自己保持更新，汉化不用管。

```
checkenv.cmd    检查环境是否就绪（Python、Pillow、pob\、游戏、解码器、字体），缺什么告诉你怎么补
rebuild.cmd     从本机游戏安装生成 build\（汉化数据、字形图集；约需几分钟）
LaunchZh.cmd    启动汉化版 PoB
```

头一次跑完，以后每次启动只需 `LaunchZh.cmd`。游戏更新后重跑 `rebuild.cmd --no-extract` 可以省去重新导出游戏数据。

不想敲命令的话，双击 `gui.pyw` 打开一个小窗口（pythonw 启动，没有黑色控制台框）：浏览选定游戏目录和字库文件（游戏目录照旧记到 `build\game.txt`），看到本地 pob 和游戏的补丁号（读客户端 exe 的文件版本；游戏更新过会提醒重新提取），一键启动汉化版，或点按钮完成提取游戏数据、完整重建、只重建字库——和上面几步是同一套工具，只是不用记参数。

## 环境变量

三个工具共用的查找路径，不想用默认位置时手动指定：

| 变量 | 默认 | 填什么 |
| --- | --- | --- |
| `POB_ZH_APP` | 仓库下的 `pob\`，或窗口里选的目录（记在 `build\app.txt`） | PoB 便携版解压的目录（`Launch.lua` 直接在里面） |
| `POB_ZH_GAME` | 上一次指定的（记在 `build\game.txt`） | 游戏安装目录或它的 `Bundles2\` 目录，里面要能找到 `_.index.bin`；没有指定过就报错 |
| `POB_ZH_OODLE` | `ooz\libooz.dll`，缺了自动从 zao/ooz 的 release 下载 | 已有的 libooz.dll 的路径，离线机器用 |

设置方法（以游戏目录为例，换变量名即可）：

```bat
rem 永久，对新开的窗口生效：
setx POB_ZH_GAME "D:\WeGameApps\rail_apps\<游戏目录>"
rem 只对当前 cmd 窗口（set 不带引号，引号会进到值里）：
set POB_ZH_GAME=D:\WeGameApps\rail_apps\<游戏目录>
```

```powershell
# PowerShell，当前窗口：
$env:POB_ZH_GAME = "D:\WeGameApps\rail_apps\<游戏目录>"
```

只重建一次的话也可以不设变量：`rebuild.cmd --game "D:\WeGameApps\rail_apps\<游戏目录>"`。`checkenv.cmd` 认同样的 `--game`。

## 目录结构

```
LaunchZh.lua    覆盖层本体：引导原版程序并接管文本的绘制、换行、光标与输入
LaunchZh.cmd    启动器；--selftest 启动、截图、自检并退出
gui.pyw         图形界面（双击即开，无控制台）：指定目录、检查版本、重建字库
zh.lua          界面文字的手工词条（生成文件的词条在 build\zh\Data\）
font.lua        宽字符的字形图集绘制
build\          生成产物（不入库），rebuild.cmd 重建
pob\            PoB 便携版（不入库），自己解压进去，程序自己保持更新
ooz\            Oodle 解码 DLL（不入库），首次使用时自动下载
tools\          从游戏数据生成汉化数据的工具；各 .cmd 的本体
selftest\       自检的探针与运行产物；spike\ 是跳过 font.lua、直接画图集的最底层字体探针，升级 PoB 后中文渲染出问题时用它分辨是宿主变了还是覆盖层变了
CHANGELOG.md    更新清单：每个版本针对哪个 PoB 发行版，以及版本级的大事
```

各个文件开头都有详细的英文注释，讲它具体怎么做、为什么这么做。

## 自检

```
LaunchZh.cmd --selftest
```

程序启动一次，往 `selftest\` 里写十二张截图和一份 `selftest.txt` 报告后自行退出。改动 `LaunchZh.lua`、`zh.lua` 或换了 PoB 版本之后跑一遍，报告末尾应当全为 OK。

## PoB 的更新与汉化

PoB 自己会更新：启动时的后台检查、菜单里的手动检查都是程序自带的功能，汉化不拦它们，更新落在 `pob\` 里，覆盖层在仓库里，互不相碰。汉化的钩子按当时验证的 PoB 版本编写，`tools\env.py` 的 `VERIFIED_POB` 记着这个版本；`checkenv.cmd` 在 pob\ 走得比它远时提醒。每次 PoB 更新后建议跑一遍自检；若界面出现没翻译或异常的行，回报即可。`tools\spec.lua` 是验证时那份 dat 表列说明的副本（发行版不带 Export\），重建读它——PoB 大版本更新后重建出错，先换它。

## 版本管理

版本号写死在根目录 **`version.txt`**（一行，如 `v0.1.0`）：发布时递增，把 `CHANGELOG.md` 的"未发布"写成该版本与日期，打 tag。每条目记下验证时针对的 PoB 版本（`tools\env.py` 的 `VERIFIED_POB`）。日常开发不分叉，全部落在 main 上。

给玩家的发行包：`pack.cmd`（或 `python -I tools\make_release.py`）在 `build\release\` 产出开箱即用的 zip——覆盖层 + `build\zh` 数据 + `安装.cmd`（玩家双击它即可下载 PoB，无需 Python 和游戏安装）。先跑 `rebuild.cmd` 再打包，包里带的是当时的汉化数据。
