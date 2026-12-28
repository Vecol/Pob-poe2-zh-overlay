-- Path of Building's own interface, English -> Simplified Chinese.
--
-- The game files do not hold these strings, so they are translated here, while everything that
-- comes from the game keeps its official text from build/zh (stat descriptions, names).
--
-- Pure data: this table only, one ["English"] = "中文" per line, grouped by where the text shows
-- up. Keys are the text exactly as src/ passes it to DrawString, without its colour codes:
-- LaunchZh.lua looks text up as a whole in DrawString, DrawStringWidth and WrapString and puts the
-- codes (^7, ^xRRGGBB) back around the translation, so ["Folder:"] also covers "^7Folder:".
-- Text put together at run time ("Life: " .. value) is not matched.
--
-- python -I tools/ui_strings.py lists what src/ draws and what this table misses, and rejects
-- keys that src/ no longer contains. New characters are baked into the glyph atlases by
-- translate\rebuild.cmd --no-extract, which has to run once after a change here.

return {
	-- Main bar, build list
	["Options"] = "选项",
	["About"] = "关于",
	["Dismiss"] = "关闭提示",
	["New"] = "新建",
	["New Folder"] = "新建文件夹",
	["Open"] = "打开",
	["Copy"] = "复制",
	["Rename"] = "重命名",
	["Delete"] = "删除",
	["Unnamed build"] = "未命名构筑",

	-- Side bar of a build
	["Import/Export Build"] = "导入/导出",
	["Notes"] = "备注",
	["Configuration"] = "配置",
	["Tree"] = "天赋树",
	["Skills"] = "技能",
	["Items"] = "物品",
	["Calcs"] = "计算",
	["Party"] = "队伍",
	["Compare"] = "对比",
	["Main Skill:"] = "主技能：",
	["Stages:"] = "阶段：",
	["Active Mines:"] = "激活的地雷：",
	["Loadouts:"] = "配装：",
	["Sync"] = "同步",
	["Help >>"] = "帮助 >>",
	["Manage"] = "管理",

	-- Buttons and prompts shared by the popups
	["Save"] = "保存",
	["Cancel"] = "取消",
	["Close"] = "关闭",
	["Ok"] = "确定",
	["Create"] = "创建",
	["Update"] = "更新",
	["Help (web)"] = "帮助（网页）",
	["Enter new build name:"] = "输入新的构筑名称：",
	["Enter folder name:"] = "输入文件夹名称：",
	["Folder:"] = "文件夹：",
	["Version history:"] = "版本历史：",
	["Help:"] = "帮助：",

	-- Minion stats popup
	["Minion Stats"] = "召唤生物属性",
	["Gem Level:"] = "宝石等级：",
	["LIFE"] = "生命",
	["ENERGY SHIELD"] = "能量护盾",
	["ARMOUR"] = "护甲",
	["EVASION"] = "闪避",
	["BLOCK"] = "格挡",
	["RESISTS"] = "抗性",
	["MOVEMENT SPEED"] = "移动速度",
}
