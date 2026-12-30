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

```
fetchpob.cmd    下载钉死版本的 PoB 发行版到 pob\（大小与 SHA-256 校验通过才解包）
checkenv.cmd    检查以上每一项是否就绪，缺什么告诉你怎么补
rebuild.cmd     从本机游戏安装生成 build\（汉化数据、字形图集；约需几分钟）
LaunchZh.cmd    启动汉化版 PoB
```

头一次跑完这四步，以后每次启动只需 `LaunchZh.cmd`。游戏更新后重跑 `rebuild.cmd --no-extract` 可以省去重新导出游戏数据。

## 环境变量

| 变量 | 作用 |
| --- | --- |
| `POB_ZH_APP` | 把 PoB 发行版放到别处（默认在仓库的 `pob\`） |
| `POB_ZH_GAME` | 指定游戏安装目录（多个 WeGame 库时需要） |
| `POB_ZH_OODLE` | 指定 Oodle 解码 DLL（默认自动下载到 `build\ooz\`） |

## 目录结构

```
LaunchZh.lua    覆盖层本体：引导原版程序并接管文本的绘制、换行、光标与输入
LaunchZh.cmd    启动器；--selftest 启动、截图、自检并退出
zh.lua          界面文字的手工词条（生成文件的词条在 build\zh\Data\）
font.lua        宽字符的字形图集绘制
build\          生成产物（不入库），rebuild.cmd 重建
pob\            PoB 发行版（不入库），fetchpob.cmd 下载
tools\          从游戏数据生成汉化数据的工具；checkenv.cmd / fetchpob.cmd 的本体
selftest\       自检的探针与运行产物；spike\ 是字体方案的早期验证
```

各个文件开头都有详细的英文注释，讲它具体怎么做、为什么这么做。

## 自检

```
LaunchZh.cmd --selftest
```

程序启动一次，往 `selftest\` 里写十二张截图和一份 `selftest.txt` 报告后自行退出。改动 `LaunchZh.lua`、`zh.lua` 或换了 PoB 版本之后跑一遍，报告末尾应当全为 OK。

## 升级 PoB 版本

依赖的发行版钉在 `tools\fetch_pob.py` 顶部：tag、压缩包大小、SHA-256 三个常量。上游发新版后改这三处再跑 `fetchpob.cmd`；覆盖层的钩子对 PoB 的代码敏感，升级后请跑一遍自检。
