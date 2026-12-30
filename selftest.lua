-- Self-test companion for LaunchZh.lua, loaded only with --selftest.
--
-- Starts the unmodified program once, checks that it resolves everything against src/, puts items
-- and gem groups into a build, asks for twelve screenshots (the items tab with the tooltips of an
-- armour and a flask, the skills tab with the tooltips of a gem and of the meta gem that triggers
-- the spell socketed with it, the calcs tab with the breakdown of that spell's trigger rate, the
-- configuration tab, the passive tree with a node's tooltip and the popup of one of its keywords;
-- then the compare tab, with this very build loaded as the one to compare against, the armour
-- taken off the build itself and a gem added to one of its groups: each of its six views; and the
-- items tab's anoint popup over an amulet that carries an anoint) and
-- closes. Results go to selftest\selftest.txt
-- next to this file, the screenshots as items.png, skills.png, calcs.png, config.png, tree.png,
-- compare_<view>.png and anoint.png beside it.
--
-- Nothing in here may raise: the host shows a Lua error as a dialog and then waits for a click.
-- Every check runs under pcall, a failure is a line in the report, and the program is closed at
-- the end whatever happened.

local M = { }

-- Posts one WM_CHAR to the render window with the code point, the way an input method's commit
-- arrives; the host turns it into OnChar("?") and the overlay's window shim answers with the
-- character. Needs the ffi library; returns whether it posted.
local function postChar(codepoint)
	local ok, hwnd = pcall(function()
		local ffi = require("ffi")
		ffi.cdef[[
			void* FindWindowW(const uint16_t* cls, const uint16_t* title);
			int GetWindowThreadProcessId(void* hwnd, uint32_t* pid);
			uint32_t GetCurrentProcessId(void);
			int PostMessageW(void* hwnd, unsigned int msg, unsigned long long wp, long long lp);
		]]
		local cls = ffi.new("uint16_t[7]")
		for i = 1, 6 do
			cls[i - 1] = ("GLFW30"):byte(i)
		end
		local win = ffi.C.FindWindowW(cls, nil)
		if not win then
			return nil
		end
		local pid = ffi.new("uint32_t[1]")
		ffi.C.GetWindowThreadProcessId(win, pid)
		if pid[0] ~= ffi.C.GetCurrentProcessId() then
			return nil
		end
		ffi.C.PostMessageW(win, 0x0102, codepoint, 0)  -- WM_CHAR
		return win
	end)
	return ok and hwnd ~= nil, hwnd
end

-- Moves the real pointer into the middle of the control (or, with no control, to the top-left of
-- the window), so that a control's IsMouseOver() is what the screenshots need.
local function setCursor(control)
	return pcall(function()
		local ffi = require("ffi")
		ffi.cdef[[
			void* FindWindowW(const uint16_t* cls, const uint16_t* title);
			int GetWindowThreadProcessId(void* hwnd, uint32_t* pid);
			uint32_t GetCurrentProcessId(void);
			typedef struct { int x; int y; } point_t;
			int ClientToScreen(void* hwnd, point_t* p);
			int SetCursorPos(int x, int y);
		]]
		local cls = ffi.new("uint16_t[7]")
		for i = 1, 6 do
			cls[i - 1] = ("GLFW30"):byte(i)
		end
		local win = ffi.C.FindWindowW(cls, nil)
		if not win then
			error("the render window was not found")
		end
		local pid = ffi.new("uint32_t[1]")
		ffi.C.GetWindowThreadProcessId(win, pid)
		if pid[0] ~= ffi.C.GetCurrentProcessId() then
			error("the window belongs to another process")
		end
		local pt = ffi.new("point_t")
		if control then
			local x, y = control:GetPos()
			local width, height = control:GetSize()
			pt.x, pt.y = math.floor(x + width / 2), math.floor(y + height / 2)
		else
			pt.x, pt.y = 3, 3
		end
		ffi.C.ClientToScreen(win, pt)
		ffi.C.SetCursorPos(pt.x, pt.y)
	end)
end

-- The frame each view is switched to, three frames after the screenshot before it was taken and
-- moved away: a screenshot asked for at frame N runs at the start of N+1 and is taken at the end
-- of it, so switching in between would capture the next view instead.
local VIEWS = { [93] = "items", [123] = "skills", [153] = "calcs", [183] = "config", [213] = "tree" }
local SHOTS = { [120] = "items", [150] = "skills", [180] = "calcs", [210] = "config", [240] = "tree",
	[270] = "compare_summary", [300] = "compare_skills", [330] = "compare_items",
	[360] = "compare_calcs", [390] = "compare_config", [420] = "compare_tree", [426] = "anoint",
	[434] = "search_caret", [438] = "search_sel", [442] = "search_midsel", [446] = "search_unfocused",
	[456] = "itemdb_sort", [461] = "itemdb_sort2", [468] = "itemdb_type", [466] = "craft" }
-- The compare tab is not one of the build's tabs' views but a view mode of its own; its views are
-- switched in the same rhythm, once the tree's screenshot has been taken. The anoint popup opens
-- over the items tab once the compare tree's screenshot has been moved away. Then the tree search
-- is shown with two characters in it in four states, and the item database's sort drop-down is
-- opened over the items tab, to see what its entries still keep in English.
local COMPARE_VIEWS = { [243] = "SUMMARY", [273] = "SKILLS", [303] = "ITEMS", [333] = "CALCS", [363] = "CONFIG", [393] = "TREE" }
local EXIT_FRAME = 490

local report
local selftestDir

local function check(label, ok, extra)
	report:write(string.format("%-50s %s%s\n", label, ok and "OK" or "FAIL", extra ~= nil and ("   " .. tostring(extra)) or ""))
	return ok
end

-- The host names a screenshot by the second, so two within one second would overwrite each other:
-- each one is moved under selftest\ as soon as it is written. Returns true, or nil and a reason.
local function keepShot(name)
	local runtime = GetRuntimePath():gsub("[/\\]*$", "")
	local folder = runtime .. "/SimpleGraphic/Screenshots"
	local search = NewFileSearch(folder .. "/*.png")
	if not search then
		return nil, "no screenshot in " .. folder
	end
	-- The search stands on the first file when it is made; NextFile() moves past the last one.
	local newest, newestTime
	repeat
		local file, modified = search:GetFileName(), search:GetFileModifiedTime()
		if not newestTime or modified > newestTime then
			newest, newestTime = file, modified
		end
	until not search:NextFile()
	-- rename() does not replace a file that exists, as a previous run's screenshot does.
	local target = selftestDir .. "/" .. name .. ".png"
	os.remove(target)
	local ok, err = os.rename(folder .. "/" .. newest, target)
	return ok, ok and newest or err
end

local function exists(path)
	local f = io.open(path, "r")
	if f then
		f:close()
		return true
	end
	return false
end

local function errorPrompt()
	local msg = launch.promptMsg
	if not msg then
		return nil
	end
	return (msg:gsub("%^%d", ""):gsub("%^x%x%x%x%x%x%x", ""))
end

-- The popup of a keyword, built the way the tree view builds it for an underlined keyword under the
-- cursor (PassiveTreeView.lua, newKeywordTooltip): its name, its text, the words linked to other
-- popups underlined. Returns nil for a keyword the data does not hold.
local function popupTooltip(id)
	local popup = type(data.keywordPopups) == "table" and data.keywordPopups[id] or nil
	if not popup then
		return nil
	end
	local tip = new("Tooltip"):Tooltip()
	tip.maxWidth = 500
	tip:AddLine(16, (colorCodes and colorCodes.MAGIC or "^x8888FF") .. popup.name)
	tip:AddSeparator(10)
	tip.keywords = { }
	for other, display in popup.description:gmatch("%[([^|%]]+)|?([^%]]*)%]") do
		if other ~= id then
			tip.keywords[display ~= "" and display or other] = other
		end
	end
	tip:AddLine(14, "^xA0A080" .. escapeGGGString(popup.description):gsub("\r", ""))
	return tip
end

-- The stat exists in PoB's data and in the game's; the game translates it.
local STAT = "attack_speed_+%"
local PARAGRAPH = "本地化层只在显示时替换文本：技能与宝石说明来自国服客户端自带的简体中文数据，计算与分享码始终保持英文。DPS 123,456，攻击速度 1.5 次/秒。"

-- A codepoint as UTF-8, for naming a character the report says is missing.
local function utf8char(cp)
	if cp < 0x800 then
		return string.char(192 + math.floor(cp / 64), 128 + cp % 64)
	end
	if cp < 0x10000 then
		return string.char(224 + math.floor(cp / 4096), 128 + math.floor(cp / 64) % 64, 128 + cp % 64)
	end
	return string.char(240 + math.floor(cp / 262144), 128 + math.floor(cp / 4096) % 64, 128 + math.floor(cp / 64) % 64, 128 + cp % 64)
end

local function init(srcDir, font, zh, names, translateTree, templateTime, templateError)
	check("cwd: Modules/Main.lua opens by relative name", exists("Modules/Main.lua"))
	-- Launch.lua tries both names from the working directory; in a repository checkout only the second exists.
	check("cwd: manifest.xml opens by relative name", exists("manifest.xml") or exists("../manifest.xml"))
	check("GetScriptPath() points at src", GetScriptPath() == srcDir, GetScriptPath())
	-- Both with forward slashes: the host answers with them whatever the script path was given like.
	local work, src = GetWorkDir():gsub("\\", "/"), srcDir:gsub("\\", "/")
	check("GetWorkDir() points at src", work == src, GetWorkDir())
	local handle = NewImageHandle()
	handle:Load("Assets/ring.png", "CLAMP")
	local w, h = handle:ImageSize()
	check("image Assets/ring.png loads by relative name", w > 0 and h > 0, w .. "x" .. h)
	check("launcher.main was created", launch.main ~= nil)
	check("main.userPath is set", type(main and main.userPath) == "string", main and main.userPath)
	-- The release's manifest names a branch and a platform, so the program runs installed: dev
	-- mode is off, and Launch.lua would have started its background update check, which the
	-- overlay's flag must have stopped at the door: the flag stands and no update sub-script runs.
	local updateScripts = 0
	for _, script in pairs(launch.subScripts or { }) do
		updateScripts = updateScripts + (script.type == "UPDATE" and 1 or 0)
	end
	check("release mode (installed manifest)", launch.devMode == false, tostring(launch.devMode))
	check("the update check was stopped", launch.updateCheckRunning == true and updateScripts == 0,
		tostring(launch.updateCheckRunning) .. ", " .. updateScripts .. " update sub-scripts")
	check("no error prompt after Init", errorPrompt() == nil, errorPrompt())
	check("glyph atlases for CJK text are loaded", font.atlasCount > 0, font.atlasCount)
	-- The atlases are baked from the characters of zh.lua. A character that a new key brings draws
	-- as "?" until translate\rebuild.cmd has run again, and nothing on the screen says so.
	local absent, offenders, values = { }, { }, 0
	for english, chinese in pairs(zh) do
		values = values + 1
		local missing = font.missing(chinese)
		if missing then
			for cp in pairs(missing) do
				absent[cp] = true
				offenders[#offenders + 1] = utf8char(cp) .. " in \"" .. english .. "\""
			end
		end
	end
	local listed = table.concat(offenders, "; ")
	check("every character of zh.lua is in the glyph atlases", next(absent) == nil and values > 0,
		next(absent) and (#offenders .. " missing, run translate\\rebuild.cmd: " .. listed:sub(1, 160)) or values .. " values")
	local scope = LoadModule("Data/StatDescriptions/stat_descriptions")
	local first = scope and scope[STAT] and scope[scope[STAT]][1][1]
	check("stat descriptions come from the Simplified Chinese data", first and font.hasWide(first.text) == true, first and first.text)
	M.lines = data.describeStats({ [STAT] = 20 }, "stat_descriptions")
	check("describeStats() renders Chinese", font.hasWide(M.lines[1] or "") == true, M.lines[1])
	M.wrapped = main:WrapString(PARAGRAPH, 16, 360)
	check("WrapString breaks Chinese lines", #M.wrapped >= 3, #M.wrapped)
	-- zh.lua, pure data, is looked up as a whole text in all three drawing functions.
	check("zh.lua is loaded as a table", type(zh) == "table" and type(zh["Items"]) == "string", type(zh))
	local widthEn, widthZh = DrawStringWidth(16, "VAR", "Items"), DrawStringWidth(16, "VAR", zh["Items"])
	check("DrawStringWidth measures the translation", widthEn == widthZh and widthEn > 0, widthEn .. " / " .. widthZh)
	-- The host breaks a text with line breaks into lines, one per height, and measures the widest.
	local two, one = DrawStringWidth(16, "VAR", zh["Items"] .. "\nx"), DrawStringWidth(16, "VAR", zh["Items"])
	check("a text with line breaks is measured by its widest line", two == one and one > DrawStringWidth(16, "VAR", "x"), two .. " / " .. one)
	local translated = main:WrapString("New Folder", 16, 300)
	check("WrapString translates a whole text", translated[1] == zh["New Folder"], translated[1])
	M.coded = main:WrapString("^7Main Skill:", 16, 300)[1]
	check("colour codes around translated text are kept", M.coded == "^7" .. zh["Main Skill:"], M.coded)
	M.inside = main:WrapString("^xFF8080Items ^7and ^9Calcs", 16, 300)[1]
	check("colour codes inside a text split it into parts", M.inside == "^xFF8080" .. zh["Items"] .. " ^7and ^9" .. zh["Calcs"], M.inside)
	check("text without a translation is left as it is", main:WrapString("No such text", 16, 300)[1] == "No such text")
	-- zh_names.lua, what the game names things; PoB shows a unique item as "title, base" and a gem
	-- with its level and quality.
	check("zh_names.lua is loaded", type(names) == "table" and next(names) ~= nil, type(names))
	local title, base = names["Temporalis"] or "Temporalis", names["Silk Robe"] or "Silk Robe"
	M.unique = title .. "，" .. base
	check("a unique item's title and base come from the game's tables", font.hasWide(M.unique) == true and main:WrapString("Temporalis, Silk Robe", 16, 600)[1] == M.unique, M.unique)
	-- The name of a magic or a rare item: the affixes, each a name of the game's tables, go before
	-- the base, as the game words them; a part the tables lack leaves the name English.
	M.magic = main:WrapString("Dense Grand Life Flask of the Chemist", 16, 2000)[1]
	check("a magic item's name is put together from its affixes and its base", M.magic == "浓稠的药学之优质生命药剂", M.magic)
	M.rare = main:WrapString("Hypnotic Silk Robe", 16, 2000)[1]
	check("a rare item's name keeps its adjective before the base", M.rare == "迷途丝质之袍", M.rare)
	check("a name with a part the tables lack stays English", main:WrapString("Zqvx Silk Robe", 16, 2000)[1] == "Zqvx Silk Robe", main:WrapString("Zqvx Silk Robe", 16, 2000)[1])
	M.gem = main:WrapString("^x8888FFGround Slam ^720/0", 16, 600)[1]
	check("a gem keeps its level and quality around a translated name", M.gem == "^x8888FF" .. (names["Ground Slam"] or "Ground Slam") .. " ^720/0", M.gem)
	M.both = main:WrapString("Temporalis, Silk Robe\nGround Slam 20/0", 16, 600)
	check("every line of a multi-line text is looked up", #M.both == 2 and M.both[1] == M.unique and M.both[2] == (names["Ground Slam"] or "Ground Slam") .. " 20/0", table.concat(M.both, " | "))
	-- What PoB puts together for its side panels: "label: value", and a stat label with the
	-- abbreviations the panels add in parentheses.
	M.caption = main:WrapString("Main Skill: Both", 16, 600)[1]
	check("a caption keeps what follows its label", M.caption == zh["Main Skill:"] .. zh["Both"], M.caption)
	M.bare = main:WrapString("^7Average Damage:", 16, 600)[1]
	check("a label on its own gets its colon", M.bare == "^7" .. zh["Average Damage"] .. "：", M.bare)
	M.paired = main:WrapString("Fire Resistance: -69%", 16, 600)[1]
	check("a label zh.lua holds without a colon keeps its value", M.paired == zh["Fire Resistance"] .. "：-69%", M.paired)
	-- a label the game's tables word with a narrow colon ("Price: ") ends in the wide one like the others;
	-- the value behind it is translated as far as the tables go (the name of the currency)
	M.price = main:WrapString("Price: 5 Chaos Orb", 16, 4000)[1]
	check("a label of the game's tables ends in the wide colon", M.price == "价格：5 混沌石", M.price)
	-- The calcs tab draws a row label as "colour, label, colour, colon" and a section label as
	-- "colour, label, colon"; the colon becomes the wide one in both.
	M.row = main:WrapString("^7Player modifiers^7:", 16, 600)[1]
	check("a colon behind the colour code of a translated label", M.row == "^7" .. zh["Player modifiers"] .. "^7：", M.row)
	M.section = main:WrapString("^7Player modifiers:", 16, 600)[1]
	check("a section label gets its colon", M.section == "^7" .. zh["Player modifiers"] .. "：", M.section)
	M.lone = main:WrapString("^7: x", 16, 600)[1]
	check("a colon that follows no translation is left", M.lone == "^7: x", M.lone)
	-- Lists of skill names are joined with commas; each name comes from the game's tables.
	local a, b, c = names["Hatred"] or "Hatred", names["Determination"] or "Determination", names["Wrath"] or "Wrath"
	M.list = main:WrapString("Hatred, Determination, Wrath", 16, 600)[1]
	check("every name of a comma-separated list is looked up", font.hasWide(M.list) == true and M.list == a .. "，" .. b .. "，" .. c, M.list)
	check("a comma-separated text without translations is left", main:WrapString("No such, text", 16, 600)[1] == "No such, text")
	-- A label of the configuration tab has its colour code inside it; it is translated as a whole
	-- and the code goes back onto the word it coloured.
	M.inner = main:WrapString("Effect of ^x3F6DB3Chill:", 16, 600)[1]
	check("a code inside a label goes back onto its word", M.inner == "^x3F6DB3" .. zh["Effect of Chill:"], M.inner)
	-- The longer configuration tooltips are indented with a tab on every line but the first.
	M.indented = main:WrapString("\tMinimum: does not include burst regen", 16, 600)[1]
	check("an indented line of a configuration tooltip", M.indented == "\t" .. zh["Minimum: does not include burst regen"], M.indented)
	-- Such a line with a word coloured inside it is looked up as a whole too, the code going back onto its word.
	M.indentedCode = main:WrapString("\t20% increased ^xB97123Fire ^7Damage taken", 16, 600)[1]
	check("an indented line with a code inside it", M.indentedCode == "\t受到的^xB97123火焰^7伤害提高 20%", M.indentedCode)
	-- A column of the calcs tab frames its number PoB's own way: a multiplier, a range, a value with its
	-- over-cap in brackets.
	M.cell = main:WrapString("^7x 1.234", 16, 600)[1] .. " | " .. main:WrapString("^71,234 to 5,678", 16, 600)[1] .. " | " .. main:WrapString("^775% (+20%)", 16, 600)[1] .. " | " .. main:WrapString("^7170 ms", 16, 600)[1]
	check("a number in the frame of a column of the calcs tab", M.cell == "^7×1.234 | ^71,234 - 5,678 | ^775%（+20%） | ^7170 毫秒", M.cell)
	-- A line of a breakdown puts its reason in grey brackets; the tables hold the reason without them.
	M.reason = main:WrapString("x 1.50 ^8(increased/reduced)", 16, 600)[1]
	check("the reason of a breakdown line", M.reason == "×1.50 ^8（提高/降低）", M.reason)
	M.reasonNumber = main:WrapString("0.1500 ^8(level 82 enemy leech resistance: 15.2%)", 16, 600)[1]
	check("a reason with numbers put into it", M.reasonNumber == "0.1500 ^8（82 级敌人的偷取抗性：15.2%）", M.reasonNumber)
	-- PoB glues a word of its own into some reasons ("a Melee hit"), which are keyed finished; and it
	-- mishandles the bracket of some: left unclosed, or closing an inner one instead of the outer one.
	M.reasonWord = main:WrapString("= 80% ^8(chance to be hit by a Melee hit)", 16, 600)[1]
	check("a reason PoB glues a word into", M.reasonWord == "= 80% ^8（被近战击中命中的几率）", M.reasonWord)
	M.reasonOpen = main:WrapString("Enemy level: 82 ^8(overridden from the Configuration tab", 16, 600)[1]
	check("a reason whose bracket PoB left unclosed", M.reasonOpen == "敌人等级：82 ^8（已在配置页覆盖）", M.reasonOpen)
	M.reasonInner = main:WrapString("/ 4.00 ^8(total time of the recoup (survival time + 4 seconds)", 16, 600)[1]
	check("a reason whose last bracket closes an inner one", M.reasonInner == "/ 4.00 ^8（吸纳的总时间（生存时间 + 4 秒））", M.reasonInner)
	M.closed = main:WrapString("Current ^x7070FFMana^7 %:", 16, 600)[1]
	check("a code that closed a colour closes it again", M.closed == "当前^x7070FF魔力^7百分比：", M.closed)
	-- The game keeps the English in brackets in some of its strings, "力量(Strength,Str):" for
	-- "Strength:"; the names table holds them without, the way its panels show them.
	M.stat = main:WrapString("^xE05030Strength:", 16, 600)[1]
	check("a stat label comes without the English the game keeps in brackets", M.stat == "^xE05030" .. names["Strength:"] and not names["Strength:"]:find("(", 1, true), M.stat)
	-- The passive tree: PoB's tree data holds the lines of its nodes in English only and keeps
	-- them, since it parses the modifiers from them. They are paired with Chinese ones, worded by
	-- PoB's describeStats() from the game's stats of the node, when the tree is loaded; Init did
	-- that. Once more here over the same nodes, timed, which also reports why it failed if it did.
	local tree = main.tree[latestTreeVersion]
	local ok, err = true, nil
	M.treeTime = 0
	if tree then
		local started = GetTime()
		ok, err = pcall(translateTree, { nodes = tree.nodes })
		M.treeTime = GetTime() - started
	end
	check("pairing the passive tree's lines with Chinese ones is quick", ok and M.treeTime < 500, M.treeTime .. " ms" .. (ok and "" or "; error: " .. tostring(err)))
	local total, translated, left = 0, 0, { }
	for _, node in pairs(tree and tree.nodes or { }) do
		if node.stats and #node.stats > 0 then
			total = total + 1
			local every = true
			for _, line in ipairs(node.stats) do
				if main:WrapString(line, 16, 4000)[1] == line then
					every = false
				end
			end
			if every then
				translated = translated + 1
			elseif #left < 6 then
				left[#left + 1] = node.id .. " " .. tostring(node.dn) .. ": " .. table.concat(node.stats, " / ")
			end
		end
	end
	check("the lines of the passive tree's nodes are Chinese", ok and translated >= total * 0.95,
		string.format("%d of %d nodes", translated, total) .. (ok and "" or "; error: " .. tostring(err)) .. (#left > 0 and "; left: " .. table.concat(left, "; ") or ""))
	-- Node 4 of the tree is "Shock Chance", "15% increased chance to Shock" from shock_chance_+%;
	-- the options of an attribute node are passive skills of their own ("+5 to Strength").
	M.node = main:WrapString("15% increased chance to Shock", 16, 4000)[1]
	local expected = data.describeStats({ ["shock_chance_+%"] = 15 }, "passive_skill_stat_descriptions")[1]
	check("a node's line comes out as describeStats() words its stat", M.node == expected and font.hasWide(M.node) == true, M.node)
	M.attribute = main:WrapString("+5 to Strength", 16, 4000)[1]
	expected = data.describeStats({ ["base_strength"] = 5 }, "passive_skill_stat_descriptions")[1]
	check("the lines of a node's options are Chinese too", M.attribute == expected, M.attribute .. " / " .. tostring(expected))
	-- A description the game breaks into two lines is one entry per line in PoB's tree data (the
	-- keystone "Oasis"), and so is one the game's English data cuts in the middle of a sentence
	-- ("Infusion Chance"); the Chinese is cut at its own break to match.
	local pieces = { }
	for piece in data.describeStats({ ["keystone_oasis"] = 1 }, "passive_skill_stat_descriptions")[1]:gmatch("[^\n]+") do
		pieces[#pieces + 1] = piece
	end
	M.oasis = main:WrapString("Cannot use Charms", 16, 4000)[1] .. " | " .. main:WrapString("30% more Recovery from Flasks", 16, 4000)[1]
	check("a description the game breaks into lines matches its entries", #pieces == 2 and M.oasis == table.concat(pieces, " | "), M.oasis)
	M.split = main:WrapString("5% chance when collecting an Elemental Infusion to gain an", 16, 4000)[1]
	for piece in data.describeStats({ ["additional_infusion_gain_chance_%"] = 5 }, "passive_skill_stat_descriptions")[1]:gmatch("[^\n]+") do
		expected = piece
		break
	end
	check("a sentence PoB's tree data cuts in two is translated", M.split == expected, M.split)
	M.grants = main:WrapString("Grants Skill: Demon Form", 16, 4000)[1]
	check("\"Grants Skill: <name>\" is put together from its label and the name", M.grants == "获得技能：" .. (names["Demon Form"] or "?"), M.grants)
	-- Where the English data cuts a sentence in two entries and the Chinese is one line, the first
	-- entry shows the sentence and the tooltip leaves the second one out. A tooltip keeps its lines
	-- in English and has them translated when it draws them.
	M.cut = main:WrapString("Gain 4% of Damage as Extra Fire Damage for", 16, 4000)[1]
	M.cutTip = new("Tooltip"):Tooltip()
	M.cutTip:AddLine(14, "^7Gain 4% of Damage as Extra Fire Damage for")
	M.cutTip:AddLine(14, "^7every different Grenade fired in the past 8 seconds")
	local shown = #M.cutTip.lines == 1 and main:WrapString(M.cutTip.lines[1].text, 14, 4000)[1]
	check("a sentence cut in two entries shows once, in Chinese", font.hasWide(M.cut) == true and shown == "^7" .. M.cut, shown .. " (" .. #M.cutTip.lines .. " lines)")
	-- The passives a Timeless Jewel brings (PoB's LegionPassives.lua) hold their stats as ranges.
	local expected = data.describeStats({ ["fire_damage_+%"] = { min = 7, max = 12 } }, "passive_skill_stat_descriptions")[1]
	M.legion = main:WrapString("(7-12)% increased Fire Damage", 16, 4000)[1]
	check("the lines of a Timeless Jewel's passives are Chinese", M.legion == expected, M.legion)
	-- The keywords of a node are underlined where their Chinese word stands in the Chinese of the row
	-- as it is drawn, and open the game's Chinese popup. "Shock" stands at the start of the Chinese.
	local popup = type(data.keywordPopups) == "table" and data.keywordPopups.Physical or nil
	check("the keyword popups come from the Simplified Chinese data", popup ~= nil and popup.name == "物理伤害" and font.hasWide(popup.description) == true, popup and popup.name)
	if popup then
		M.keywordTip = new("Tooltip"):Tooltip()
		M.keywordTip.maxWidth = 300
		M.keywordTip.keywords = { Shock = "Shock" }
		M.keywordTip:AddLine(16, "15% increased chance to Shock")
		local spans = M.keywordTip.lines[1] and M.keywordTip.lines[1].keywords or { }
		check("a node's keyword is found in the Chinese of its line", spans[1] ~= nil and spans[1].prefix == "" and spans[1].text == "感电" and spans[1].id == "Shock",
			spans[1] and (spans[1].prefix .. "[" .. spans[1].text .. "] " .. spans[1].id) or "no span")
		-- A keyword whose English word is an inflected one ("Leeched"), which the tables of names do
		-- not hold: the game's Chinese stat descriptions show 生命偷取 and 偷取 for it; the line has
		-- 生命偷取量, and the longer word is underlined.
		M.leech = new("Tooltip"):Tooltip()
		M.leech.maxWidth = 300
		M.leech.keywords = { Leeched = "LifeLeech" }
		M.leech:AddLine(16, "8% increased amount of Life Leeched")
		spans = M.leech.lines[1] and M.leech.lines[1].keywords or { }
		check("a keyword is found by the word the game's Chinese shows for it", spans[1] ~= nil and spans[1].text == "生命偷取" and spans[1].id == "LifeLeech",
			spans[1] and ("[" .. spans[1].text .. "] after " .. spans[1].prefix) or "no span; the line reads " .. tostring(M.leech.lines[1] and main:WrapString(M.leech.lines[1].text, 16, 4000)[1]))
		-- A popup's description links its words to other popups, as [id|word]; the words are Chinese.
		M.popupTip = popupTooltip("Physical")
		local linked, count = { }, 0
		for _, entry in ipairs(M.popupTip and M.popupTip.lines or { }) do
			for _, span in ipairs(entry.keywords or { }) do
				linked[span.id] = span.text
				count = count + 1
			end
		end
		local list = { }
		for id, text in pairs(linked) do
			list[#list + 1] = id .. "=" .. text
		end
		check("the links a popup makes are underlined in its Chinese", count >= 5 and linked.DamageTypes == "伤害类型" and linked.Armour == "护甲" and linked.MartialWeapon == "武器", table.concat(list, " "))
	end
	-- Over every node of the tree that has keywords: each underline lies on its word in the row as it
	-- is drawn, and how many of the keywords that have a popup are found in the Chinese lines.
	local nodes, withKeywords, foundKeywords, drawn, off, missing = 0, 0, 0, 0, 0, { }
	for _, node in pairs(tree and tree.nodes or { }) do
		local words = node.keywords
		if type(words) == "table" and next(words) and node.stats and #node.stats > 0 then
			nodes = nodes + 1
			local ids, count = { }, 0
			for word, id in pairs(words) do
				local other = data.keywordPopups and data.keywordPopups[id]
				if other and other.description ~= "" and not ids[id] then
					ids[id] = true
					count = count + 1
				end
			end
			withKeywords = withKeywords + count
			local tip = new("Tooltip"):Tooltip()
			tip.maxWidth = 400
			tip.keywords = words
			for _, line in ipairs(node.stats) do
				tip:AddLine(16, line)
			end
			local seen = { }
			for _, entry in ipairs(tip.lines) do
				local row = StripEscapes(main:WrapString(entry.text, 16, 4000)[1] or "")
				for _, span in ipairs(entry.keywords or { }) do
					drawn = drawn + 1
					seen[span.id] = true
					if row:sub(1, #span.prefix) ~= span.prefix or row:sub(#span.prefix + 1, #span.prefix + #span.text) ~= span.text then
						off = off + 1
					end
				end
			end
			local found = 0
			for id in pairs(seen) do
				if ids[id] then
					found = found + 1
				end
			end
			foundKeywords = foundKeywords + found
			if found < count and #missing < 12 then
				local list, chinese = { }, { }
				for word, id in pairs(words) do
					if ids[id] and not seen[id] then
						list[#list + 1] = word .. "(" .. id .. ")"
					end
				end
				for _, line in ipairs(node.stats) do
					chinese[#chinese + 1] = main:WrapString(line, 16, 4000)[1] or ""
				end
				missing[#missing + 1] = node.id .. " [" .. table.concat(list, ", ") .. "] " .. table.concat(chinese, " / ")
			end
		end
	end
	check("every keyword underline lies on its word in the drawn row", off == 0 and drawn > 0, string.format("%d underlines, %d off", drawn, off))
	check("the keywords of the nodes are found in their Chinese lines", foundKeywords >= withKeywords * 0.9,
		string.format("%d of %d keywords on %d nodes", foundKeywords, withKeywords, nodes) .. (#missing > 0 and "; e.g. " .. table.concat(missing, "; ") or ""))
	-- The description of a skill, which a gem's tooltip shows under the skill's stats, was English in
	-- PoB's data; the game's Chinese took its place when Init ran.
	local sunder = type(data.skills) == "table" and data.skills.SunderPlayer or nil
	M.description = sunder and sunder.description or ""
	check("a gem's description is in Chinese", font.hasWide(M.description) == true and M.description:find("猛击地面", 1, true) ~= nil, M.description)
	local meta = type(data.skills) == "table" and data.skills.MetaCastOnCritPlayer or nil
	check("a meta gem's description is in Chinese", meta ~= nil and font.hasWide(meta.description or "") == true and (meta.description or ""):find("暴击", 1, true) ~= nil, meta and meta.description)
	-- The modifier lines of an item are English text in PoB; the game words a mod from its stats,
	-- and so does describeStats() in Chinese once the mod's stats are found from the line's numbers.
	-- "Adds 5 to 10 Physical Damage" is a weapon's own mod, which the game words with 基础.
	check("the patterns for the modifier lines of items are built quickly", templateError == nil and templateTime < 1500, templateTime .. " ms" .. (templateError and "; error: " .. templateError or ""))
	M.strength = main:WrapString("^x8888FF+10 to Strength", 16, 4000)[1]
	check("an item's modifier line is worded in Chinese", M.strength == "^x8888FF+10 力量", M.strength)
	M.added = main:WrapString("Adds 5 to 10 Physical Damage", 16, 4000)[1]
	check("a modifier line with two numbers", M.added == "附加 5 - 10 基础物理伤害", M.added)
	M.resist = main:WrapString("+25% to Cold Resistance", 16, 4000)[1]
	check("a modifier line whose Chinese has its number elsewhere", M.resist == "冰霜抗性 +25%", M.resist)
	-- The modifiers of a flask, a charm and a jewel are in domains of their own in the game's tables.
	M.flaskMod = main:WrapString("(30-32)% reduced Charges per use", 16, 4000)[1]
	check("a flask's modifier line is worded in Chinese", font.hasWide(M.flaskMod) == true and M.flaskMod:find("30", 1, true) ~= nil, M.flaskMod)
	M.recovery = main:WrapString("(41-45)% increased Recovery rate", 16, 4000)[1]
	check("a flask's recovery line is worded in Chinese", font.hasWide(M.recovery) == true and M.recovery:find("41", 1, true) ~= nil, M.recovery)
	M.reduced = main:WrapString("10% reduced Movement Speed", 16, 4000)[1]
	check("a modifier line with a reduced value", font.hasWide(M.reduced) == true and M.reduced:find("10%", 1, true) ~= nil, M.reduced)
	-- A unique item shows a value as a range, "(10-20)", where the game's text has one number.
	M.ranged = main:WrapString("Bleeding you inflict deals damage (10-20)% faster", 16, 4000)[1]
	expected = data.describeStats({ ["faster_bleed_%"] = 10 }, "stat_descriptions")[1]:gsub("10", "(10-20)", 1)
	check("a modifier line that shows its value as a range", M.ranged == expected, M.ranged)
	check("a line no mod words stays English", main:WrapString("Frobnicate 7 Widgets", 16, 4000)[1] == "Frobnicate 7 Widgets")
	check("a line of a mod without a number", main:WrapString("Cannot be Stunned", 16, 4000)[1] ~= "Cannot be Stunned", main:WrapString("Cannot be Stunned", 16, 4000)[1])
	-- Texts PoB puts a number or a name into: the differences a tooltip lists are signed and read
	-- "name number", a quantity ("30 Spirit") reads "number name"; a line or a prompt with a name in
	-- it is matched against the keys of zh.lua that hold a %s for it.
	M.difference = main:WrapString("^8-5 Average Damage (-68.2%)", 16, 4000)[1]
	check("a difference a tooltip lists", M.difference == "^8" .. zh["Average Damage"] .. " -5 (-68.2%)", M.difference)
	M.quantity = main:WrapString("   ^730 Spirit", 16, 4000)[1]
	check("a quantity keeps its number first", M.quantity == "   ^730 " .. (zh["Spirit"] or names["Spirit"]), M.quantity)
	M.perPoint = main:WrapString("+10 Strength ^8[+5 (+2.5%) per point]", 16, 4000)[1]
	check("a difference per point", M.perPoint == zh["Strength"] .. " +10 ^8［每点 +5 (+2.5%)］", M.perPoint)
	M.gemLine = main:WrapString("   ^720 Levels from Gem (Max)", 16, 4000)[1]
	check("a gem's line with its level put into it", M.gemLine == "   ^7来自宝石的等级 20（上限）", M.gemLine)
	-- a number is a number: the label before it is not taken for one
	M.ofBase = main:WrapString("   Attack Damage: ^7120% of base", 16, 4000)[1]
	check("a gem's line with a number put behind its label", M.ofBase == "   " .. (zh["Attack Damage"] or names["Attack Damage"] or "Attack Damage") .. "：^7基础值的 120%", M.ofBase)
	-- the lines of a flask's tooltip, with each number in its own colour, which the Chinese keeps
	M.flask = main:WrapString("^x7F7F7FRecovers ^x50AE30123 ^x7F7F7FLife over ^x7F7F7F5.000 ^x7F7F7FSeconds", 16, 4000)[1]
	check("a flask's line with its numbers put into it", M.flask == "^x7F7F7F5.000 秒内回复 ^x50AE30123 点^x7F7F7F生命^x7F7F7F", M.flask)
	M.uptime = main:WrapString("^8Flask uptime: ^7100%^8 average, ^7100%^8 minimum", 16, 4000)[1]
	check("a flask's line with per cents in it", M.uptime == "^8药剂覆盖率：平均 ^7100%^8，最低 ^7100%^8", M.uptime)
	M.header = main:WrapString("^7Removing this item from Weapon 1 will give you:", 16, 4000)[1]
	check("a header with the slot's name put into it", M.header == "^7从" .. zh["Weapon 1"] .. "卸下此物品将使你获得：", M.header)
	-- The title bar names the open build, and the box at the bottom left shows a message line by line.
	M.title = main:WrapString("Current build:  Unnamed build", 16, 4000)[1]
	check("the title bar names the build in Chinese", M.title == "当前构筑：      " .. zh["Unnamed build"], M.title)
	M.warning = main:WrapString("^xFF7700Warning: ^7Developer Mode active!", 16, 4000)[1]
	check("the warning of the developer mode keeps its two colours", M.warning == "^xFF7700警告：^7开发者模式已激活！", M.warning)
	M.replacing = main:WrapString("(replacing ^xFF8888Temporalis^7)", 16, 4000)[1]
	check("a name in its own colour put into a text", M.replacing == "（替换^xFF8888" .. (names["Temporalis"] or "Temporalis") .. "^7）", M.replacing)
	-- The name put into it is a rare's, which the tables word too.
	M.prompt = main:WrapString("Are you sure you want to delete 'Hypnotic Silk Robe'?", 16, 4000)[1]
	check("a prompt with a name put into it", M.prompt == "确定要删除“" .. M.rare .. "”吗？", M.prompt)
	check("a text no key with a %s fits is left as it is", main:WrapString("Are you sure you want to keep 'X'?", 16, 4000)[1] == "Are you sure you want to keep 'X'?")
	-- What PoB puts into a frame may be a list it joined with commas: each piece is looked up on its own.
	M.chances = main:WrapString("/ 3.50 ^8(average Critical Hits to reach 100 maximum Energy, 30% chance per skill to consume half its cost, 20% chance per skill to refund half of the Energy spent)", 16, 4000)[1]
	check("a list PoB joined with commas inside a frame", M.chances == "/ 3.50 ^8（达到 100 能量上限平均所需的暴击次数，每个技能有 30% 几率只消耗一半能量消耗，每个技能有 20% 几率返还所消耗能量的一半）", M.chances)
	-- A line with a colour code behind every number is keyed whole with the codes dropped, and each
	-- number gets its colour back; what follows a label goes through a key with a number too.
	M.recovered = main:WrapString("^8Mana recovered: ^7700 ^8instantly", 16, 4000)[1]
	check("a flask's line keyed whole keeps its numbers' colours", M.recovered == "^8回复魔力：^7700（^8即时）", M.recovered)
	M.requires = main:WrapString("Requires: Level 45", 16, 4000)[1]
	check("a number behind a label through a key with a number", M.requires == "需求：等级 45", M.requires)
	-- The notes a breakdown table makes of a modifier's tags are built from their names; a name the
	-- tables lack leaves the note in English.
	M.notes = main:WrapString("Condition: Low Life, +2 per 10 Str, Skill type: Melee", 16, 4000)[1]
	check("the notes of a modifier's tags are built from their names", M.notes == "条件：低血量，每 10 力量 +2，技能类型：近战", M.notes)
	M.notes = main:WrapString("per Zqvx Name", 16, 4000)[1]
	check("a note whose name the tables lack is left in English", M.notes == "per Zqvx Name", M.notes)
	-- The compare tab marks a gem or an item's modifier that only one of two builds has; the mark
	-- stays and what follows it is translated. A weapon's skill is named with its slot in brackets.
	M.marked = main:WrapString("^x33FF77+ +10 to Strength", 16, 4000)[1]
	check("a modifier only one of the compared items has keeps its mark and is Chinese", M.marked == "^x33FF77+ +10 力量", M.marked)
	M.marked = main:WrapString("^xFF3030- Spark^7", 16, 4000)[1]
	check("a gem only one of the compared builds has keeps its mark and is Chinese", M.marked == "^xFF3030- 电球^7", M.marked)
	M.weaponSkill = main:WrapString("^7Mace Strike (Weapon 1)", 18, 4000)[1]
	check("a weapon's skill is named with its slot in Chinese", M.weaponSkill == "^7锤打击（武器 1）", M.weaponSkill)
	M.codedMark = main:WrapString("^x33FF77+ ^x8888FF+15 to maximum Life", 16, 4000)[1]
	check("a marked modifier line, the mark before the line's own colour code, is Chinese", M.codedMark == "^x33FF77+ ^x8888FF+15 生命上限", M.codedMark)
	-- The sidebar names the main skill's weapon set behind its label; the items view of the compare
	-- tab writes a flask's rows as a label, a value and a duration, and the labels of an armour's
	-- rows come from the game's tables with a narrow colon that the interface words wide.
	M.set = main:WrapString("^7Main Skill: Set 1", 16, 4000)[1]
	check("the weapon set of the main skill is named in Chinese", M.set == "^7主技能：武器组 1", M.set)
	M.flask = main:WrapString("^x7F7F7FLife: ^x8888FF260 ^x7F7F7F(5.0s)", 16, 4000)[1]
	check("a flask's row of the compare tab is Chinese and keeps its colours", M.flask == "^x7F7F7F生命：^x8888FF260^x7F7F7F（5.0 秒）", M.flask)
	M.flask = main:WrapString("^x7F7F7FCharges: ^x8888FF10/75", 16, 4000)[1]
	check("a flask's charges are worded as the game words them", M.flask == "^x7F7F7F充能：^x8888FF10/75", M.flask)
	M.armour = main:WrapString("^x7F7F7FArmour: ^x8888FF123", 16, 4000)[1]
	check("a label the game words with a narrow colon reads with the wide one", M.armour == "^x7F7F7F护甲：^x8888FF123", M.armour)
	-- The anoint popup of the items tab: its button and an amulet's enchantment put the game's verb
	-- in front of a node's name (配置 <node> for the enchantment), its tooltip lines are keyed with
	-- the node's name as the one placeholder, and its list filters by the distilled emotions. A
	-- sentence that only begins with one of those verbs must stay English.
	local nodeName = names["Maximum Block"] or "Maximum Block"
	M.anoint = main:WrapString("Allocates Maximum Block", 16, 4000)[1]
	check("an anointed amulet's enchantment is worded like the game's", M.anoint == "配置 " .. nodeName, M.anoint)
	M.anoint = main:WrapString("Anoint Maximum Block", 16, 4000)[1]
	check("the anoint button names the node in Chinese", M.anoint == "涂油" .. nodeName, M.anoint)
	M.anoint = main:WrapString("Remove Maximum Block", 16, 4000)[1]
	check("the button of an anoint that would be replaced says so", M.anoint == "移除" .. nodeName, M.anoint)
	M.anoint = main:WrapString("No Anoint", 16, 4000)[1]
	check("the anoint button without a node says no anoint", M.anoint == "不涂油", M.anoint)
	M.anoint = main:WrapString("^7Anointing Maximum Block will give you: ", 16, 4000)[1]
	check("the anoint tooltip's header names the node", M.anoint == "^7涂油" .. nodeName .. "将使你获得： ", M.anoint)
	M.anoint = main:WrapString("^7Anointing Maximum Block changes nothing because this node is already allocated on the tree.", 16, 4000)[1]
	check("an anoint of an allocated node says so", M.anoint == "^7涂油" .. nodeName .. "没有变化：此节点已在天赋树中点取。", M.anoint)
	M.anoint = main:WrapString("Anointing Maximum Block changes nothing.", 16, 4000)[1]
	check("an anoint that changes nothing says so", M.anoint == "涂油" .. nodeName .. "没有变化。", M.anoint)
	M.anoint = main:WrapString("Distilled Contempt", 16, 4000)[1]
	check("a distilled emotion of the anoint filter is worded like the game's liquid", M.anoint == "液化轻蔑", M.anoint)
	M.anoint = main:WrapString("Emotions: ", 16, 4000)[1]
	check("the label of the emotion filters reads with a wide colon", M.anoint == "情感： ", M.anoint)
	M.anoint = main:WrapString("Sort by Full DPS", 16, 4000)[1]
	check("the anoint list's sort entries name their stat", M.anoint == "按总 DPS排序", M.anoint)
	-- The bare emotion words are the names of a node's anoints, drawn beside the title of its
	-- tooltip; Contempt and Melancholy are in no game table outside the liquid item names, and the
	-- name table words Ferocity as 狂暴, which is a different thing.
	M.anoint = main:WrapString("Contempt", 16, 4000)[1]
	check("an emotion name the tables lack is worded like its liquid", M.anoint == "轻蔑", M.anoint)
	M.anoint = main:WrapString("Ferocity", 16, 4000)[1]
	check("an emotion name the tables word differently follows its liquid", M.anoint == "凶残", M.anoint)
	-- The anoint sentence is the game's own row (a Delirium-like effect), so the tables know it as
	-- a whole; a sentence that only begins with a verb of the popup and is in no table stays
	-- English, which is what keeps the verb rule from reaching further.
	M.anoint = main:WrapString("Remove a random Ailment when you start Sprinting", 16, 4000)[1]
	check("a sentence the game's rows word is Chinese as a whole", M.anoint == "开始冲刺时，随机移除一个异常状态", M.anoint)
	M.anoint = main:WrapString("Remove a random Ailment when you stop Sprinting", 16, 4000)[1]
	check("a sentence that only begins with a verb of the anoint popup stays English", M.anoint == "Remove a random Ailment when you stop Sprinting", M.anoint)
	-- Where a click puts the caret: the host answers in code points where an edit box's caret is a
	-- byte position, which put the caret a character to the left in Chinese text. font.cursorIndex
	-- walks the widths the atlas draws and answers in bytes; a click behind the text ends at the
	-- end, a click on or behind a character starts before it.
	M.click = font.cursorIndex("火焰伤害", 16, "VAR", 1, 8)
	check("a click before the first character puts the caret at its start", M.click == 1, M.click)
	M.click = font.cursorIndex("火焰伤害", 16, "VAR", 4000, 8)
	check("a click behind the text puts the caret at its end", M.click == 13, M.click)
	M.click = font.cursorIndex("火焰伤害", 16, "VAR", font.width("火焰", 16, "VAR") + 2, 8)
	check("a click behind the second character puts the caret before the third", M.click == 7, M.click)
	M.click = font.cursorIndex("火焰伤害", 16, "VAR", font.width("火", 16, "VAR") + 2, 8)
	check("a click behind the first character puts the caret before the second", M.click == 4, M.click)
	M.click = DrawStringCursorIndex(16, "VAR", "火焰伤害", 4000, 8)
	check("the wrapped cursor index answers in bytes too", M.click == 13, M.click)
	M.click = font.cursorIndex("", 16, "VAR", 100, 8)
	check("a click in an empty box puts the caret at its start", M.click == 1, M.click)
	-- A line of the boss type tooltip, which PoB joins a number onto, and a word coloured inside one
	M.boss = main:WrapString("\t64% of monster ^x33FF77Evasion", 16, 4000)[1]
	check("a line of the boss type tooltip keeps its number and its colour", M.boss == "\t怪物^x33FF77闪避值的 64%", M.boss)
	-- Drawn on every frame, so the screenshots show DrawString's own lookup next to PoB's own labels.
	M.labels = { "^7Main Skill:", "Import/Export Build", "New Folder", "LIFE", M.gem, M.row }
end

-- Content for the screenshots: two items with modifiers in the items tab, two gem groups in the
-- skills list. The items are made the way PoB makes one from text copied out of the game; its
-- paste functions are not used, since they read the clipboard and may open a prompt, which nobody
-- would answer while this runs.
local function addContent()
	-- PoB2 keeps the open build in its table of modes; there is no main.build.
	local build = main.modes.BUILD
	local item = new("Item"):Item("Item Class: Body Armours\nRarity: Rare\nHypnotic Silk Robe\nSilk Robe\n--------\nArmour: 123\n--------\nItem Level: 12\n--------\n"
		.. "+10 to Strength\n+15 to maximum Life\nAdds 5 to 10 Physical Damage to Attacks\n+25% to Cold Resistance\n12% increased Attack Speed\n")
	build.itemsTab:AddItem(item)
	M.item = item
	M.itemName = item.name
	M.flask = new("Item"):Item("Item Class: Life Flasks\nRarity: Magic\nGrand Life Flask of the Chemist\n--------\nQuality: +0%\n--------\n"
		.. "Item Level: 60\n--------\nRecovers 260 Life over 5.00 Seconds\nConsumes 10 of 75 Charges on use\n--------\nRequires: Level 16\n--------\n(30-32)% reduced Charges per use\n")
	build.itemsTab:AddItem(M.flask)
	M.weapon = new("Item"):Item("Item Class: One Hand Maces\nRarity: Normal\nWooden Club\n--------\nQuality: +0%\n--------\nItem Level: 60\n")
	build.itemsTab:AddItem(M.weapon)
	-- The slots equip a new item only while the tab is shown, so this is done as the slot's selection does
	-- it: Sunder needs a mace in hand, and the armour's modifiers show in the breakdown of the life total.
	for _, equipped in ipairs({ M.weapon, item, M.flask }) do
		build.itemsTab:EquipItemInSet(equipped, build.itemsTab.activeItemSet.id)
	end
	-- Sunder is a gem of PoB's data; Ground Slam, which the lookups above try, is only in the game's.
	local function gem(nameSpec)
		return { nameSpec = nameSpec, level = 1, quality = 0, enabled = true, count = 1, enableGlobal1 = true, enableGlobal2 = true }
	end
	local group = { label = "", enabled = true, gemList = { gem("Sunder") } }
	table.insert(build.skillsTab.socketGroupList, group)
	-- Spark, triggered by the meta gem Cast on Critical off the critical hits of Sunder it is socketed with.
	local triggered = { label = "", enabled = true, gemList = { gem("Sunder"), gem("Cast on Critical"), gem("Spark") } }
	table.insert(build.skillsTab.socketGroupList, triggered)
	for _, socketGroup in ipairs({ group, triggered }) do
		build.skillsTab:ProcessSocketGroup(socketGroup)  -- finds the gems' data, as the tab does for a group it loads
	end
	M.group, M.triggered = group, triggered
	-- What the list does for a click on the group: shows its gems in the editor.
	build.skillsTab.controls.groupList.selIndex = #build.skillsTab.socketGroupList - 1
	build.skillsTab.controls.groupList.selValue = group
	build.skillsTab:SetDisplayGroup(group)
	build.viewMode = "ITEMS"
	build.buildFlag = true
	return M.itemName .. ", " .. #build.skillsTab.socketGroupList .. " groups"
end

local function frame(frames)
	if frames == 40 and main.mode ~= "BUILD" then
		-- Takes effect in the next frame; this is what the build list's New button does.
		main:SetMode("BUILD", false, "Unnamed build")
	end
	if frames == 64 then
		-- A paste whose text holds Chinese: PoB's own paste replaces every byte of it with a "?"
		-- (the edit control's text:gsub("[\128-\255]", "?")). The wrapper's PasteText, which the
		-- paste goes through whenever the text holds such bytes, inserts it as it is.
		local search = main.modes.BUILD.treeTab.controls.treeSearch
		search:PasteText("火焰伤害")
		check("a pasted Chinese text keeps its characters", search.buf == "火焰伤害", search.buf)
		-- Backspace and delete on a Chinese character: upstream cuts ONE byte out of it, leaving
		-- invalid UTF-8 in the buffer that the next read dies on. The wrapper removes whole
		-- characters, and snaps a selection a double-click has put inside a character to its
		-- boundaries before PoB deletes it. ASCII keeps PoB's own paths.
		search.buf, search.caret, search.sel = "火焰", 7, nil
		search:OnKeyDown("BACK")
		check("backspacing a Chinese character removes the whole character", search.buf == "火" and search.caret == 4, search.buf .. " @" .. search.caret)
		search:OnKeyDown("BACK")
		check("backspacing the last Chinese character empties the box", search.buf == "" and search.caret == 1, search.buf .. " @" .. search.caret)
		search.buf, search.caret, search.sel = "火焰", 1, nil
		search:OnKeyDown("DELETE")
		check("deleting forward removes the whole character", search.buf == "焰" and search.caret == 1, search.buf .. " @" .. search.caret)
		search.buf, search.caret, search.sel = "火焰", 7, 2
		search:OnKeyDown("BACK")
		check("a selection reaching into a character is snapped before it is deleted", search.buf == "" and search.caret == 1, search.buf .. " @" .. search.caret)
		search.buf, search.caret, search.sel = "ab", 3, nil
		search:OnKeyDown("BACK")
		check("backspacing ASCII keeps PoB's own path", search.buf == "a" and search.caret == 2, search.buf .. " @" .. search.caret)
		search.buf, search.caret, search.sel = "", 1, nil
		-- The window shim, end to end: with the tree search focused, a real "?" is posted and then
		-- a Chinese code point, like an input method's commit. The question mark must arrive as
		-- itself (ASCII never enters the queue), and the code point must take the place of the "?"
		-- that the host hands OnChar.
		main:SelectControl(search)
		local posted = postChar(0x3F)
		check("the render window was found for posting", posted == true, posted)
	elseif frames == 70 then
		local search = main.modes.BUILD.treeTab.controls.treeSearch
		check("a posted question mark stays a question mark", search.buf == "?", search.buf)
		postChar(0x706B)  -- 火
	elseif frames == 76 then
		local search = main.modes.BUILD.treeTab.controls.treeSearch
		check("a posted code point is typed instead of a question mark", search.buf == "?火", search.buf)
		search.buf, search.caret, search.sel = "", 1, nil
		main:SelectControl()
	end
	if frames == 60 then
		-- One frame after a build was asked for at the earliest: the mode changes in between.
		local ok, result = pcall(addContent)
		check("two items and two gem groups were added to the build", ok, result .. " / " .. tostring(M.itemName))
		report:flush()
	elseif VIEWS[frames] then
		main.modes.BUILD.viewMode = string.upper(VIEWS[frames])
	elseif frames == 96 then
		-- The items tab is shown since frame 93: the tooltip of the item, built the way the tab
		-- builds it for the item under the cursor, is drawn over it until the screenshot, and the
		-- tooltip of the flask beside it: its lines put each number in its own colour.
		M.tip = new("Tooltip"):Tooltip()
		main.modes.BUILD.itemsTab:AddItemTooltip(M.tip, M.item, nil)
		M.tip2 = new("Tooltip"):Tooltip()
		main.modes.BUILD.itemsTab:AddItemTooltip(M.tip2, M.flask, nil)
		M.tipView = "ITEMS"
	elseif frames == 126 then
		-- The skills tab is shown since frame 123: the tooltips of the gem and of the meta gem, built
		-- the way the box of a gem's name builds them, are drawn over it until the screenshot. The
		-- weapon-set checkboxes were re-anchored for the wider Chinese labels: 94px apart (the
		-- right-aligned label "武器组 2：" is ~66px and must clear the 20px box before it).
		local skills = main.modes.BUILD.skillsTab
		local x1, y1 = skills.controls.set1Enabled:GetPos()
		local x2, y2 = skills.controls.set2Enabled:GetPos()
		local x3, y3 = skills.controls.set3Enabled:GetPos()
		check("the weapon-set checkboxes are spaced for the Chinese labels", x2 - x1 == 94 and x3 - x2 == 94 and y1 == y2 and y2 == y3, x1 .. " " .. x2 .. " " .. x3 .. " @" .. y1)
		local gemTooltip = LoadModule("Classes/GemTooltip")
		M.tip = new("Tooltip"):Tooltip()
		gemTooltip.AddGemTooltip(M.tip, main.modes.BUILD, M.group.gemList[1], { includeQualityRange = true })
		M.tip2 = new("Tooltip"):Tooltip()
		gemTooltip.AddGemTooltip(M.tip2, main.modes.BUILD, M.triggered.gemList[2], { includeQualityRange = true })
		M.tipView = "SKILLS"
		M.tipAt = { 545, 70, 20, 20 }
		M.tip2At = { 545, 400, 20, 20 }
	elseif frames == 157 then
		-- The calcs tab is shown since frame 153 on the first group: from here it shows the triggered
		-- Spark of the second, the skill of the group the meta gem triggers. The group's list of skills
		-- is made by the calculations, so the skill is looked up in it by name.
		local build = main.modes.BUILD
		local index, names, note = nil, { }, "?"
		for i, skill in ipairs(M.triggered.displaySkillListCalcs or { }) do
			local name = skill.activeEffect and skill.activeEffect.grantedEffect.name or "?"
			names[#names + 1] = name
			if name == "Spark" then
				index = i
				note = "triggered by " .. tostring(skill.triggeredBy and skill.triggeredBy.grantedEffect.id or "nothing")
			end
		end
		M.triggered.mainActiveSkillCalcs = index or 2
		build.calcsTab.input.skill_number = 2
		build.buildFlag = true
		check("the meta gem's triggered skill is among its group's skills", index ~= nil, table.concat(names, ", ") .. "; " .. note)
	elseif frames == 165 then
		-- The calcs tab is shown since frame 153: the breakdown of one of its values, pinned the way a
		-- click on the value pins it, is drawn by the tab itself until the screenshot. Its lines put
		-- their reasons in grey brackets. A row of a section keeps its label; what the click passes on
		-- is the row's first column, which holds the format and the breakdown. A breakdown is only shown
		-- while it has lines, which a bare build lacks for most values (nothing for "Area of Effect
		-- Mod"), so the pin is tried on values of choice and then on every value until one stays. A pin
		-- of our own also keeps a hover of the pointer from replacing it.
		local calcsTab = main.modes.BUILD.calcsTab
		local function pin(wanted)
			for _, section in ipairs(calcsTab.sectionList) do
				for _, subSec in ipairs(section.subSection or { }) do
					for _, rowData in ipairs(subSec.data or { }) do
						local colData = rowData[1]
						-- colData.x is set when the cell was drawn: a cell outside the window has no place
						-- for the breakdown yet, and PoB's drawing of a pinned breakdown needs one.
						if (not wanted or rowData.label == wanted) and type(colData) == "table" and colData.format and colData.x then
							calcsTab:SetDisplayStat(colData, true)
							if calcsTab.displayPinned and calcsTab.displayData == colData then
								return rowData.label
							end
						end
					end
				end
			end
		end
		-- "Skill Trigger Rate" is the rate of the triggered skill: its lines are the meta gem's Energy,
		-- the critical hits per second and the cooldown, with their reasons.
		local label = pin("Skill Trigger Rate") or pin("Total") or pin("Average Damage") or pin("Attacks per second") or pin(nil)
		check("the breakdown of the triggered skill's rate was pinned", label == "Skill Trigger Rate", label or "no value with a breakdown among the sections")
	elseif frames == 181 then
		main.modes.BUILD.calcsTab:ClearDisplayStat()
	elseif frames == 195 then
		-- The configuration tab is shown since frame 183: the tooltip of one of its options, with the
		-- text the tab hands to the tooltip of the option under the cursor, is drawn over it until the
		-- screenshot. Its lines after the first are indented with a tab and colour a word inside them.
		local build = main.modes.BUILD
		for _, control in ipairs(build.configTab.controls) do
			local text = type(control.tooltipText) == "function" and control.tooltipText() or nil
			if type(text) == "string" and text:find("Covered in Ash applies", 1, true) then
				M.tip = new("Tooltip"):Tooltip()
				M.tip:AddLine(14, text)
				M.tip2, M.tipAt, M.tip2At = nil, nil, nil
				M.tipView = "CONFIG"
				break
			end
		end
		check("the tooltip of a configuration option was found", M.tipView == "CONFIG")
	elseif frames == 216 then
		-- The tree is shown since frame 213: the tooltip of one of its nodes, built the way the
		-- view builds it for the node under the cursor, is drawn over it until the screenshot, with
		-- the popup of the first keyword underlined in it beside it. "Colossal Shield" links four.
		-- Only the view's own tooltip is given the node's keywords, so that one is used; the view
		-- itself draws it only while a node is hovered.
		local build = main.modes.BUILD
		M.tip = build.treeTab.viewer.tooltip
		M.tip2, M.tipAt, M.tip2At = nil, nil, nil
		build.treeTab.viewer:AddNodeTooltip(M.tip, build.spec.tree.nodes[45751], build, 0)
		M.tipView = "TREE"
		local shown
		for _, entry in ipairs(M.tip.lines) do
			shown = entry.keywords and entry.keywords[1]
			if shown then
				break
			end
		end
		M.popupTip = shown and popupTooltip(shown.id) or nil
		check("a keyword of the node's tooltip is underlined", M.popupTip ~= nil, shown and (shown.id .. " [" .. shown.text .. "] after " .. shown.prefix) or "no underline")
		-- The search box matches a node's English text; a term in Chinese is matched against the
		-- lines as they are shown. Node 4 is "Shock Chance", "15% increased chance to Shock".
		local viewer, node = build.treeTab.viewer, build.spec.tree.nodes[4]
		local found = { }
		for i, term in ipairs({ "感电", "shock", "no such term" }) do
			viewer.searchParams = { term }
			found[i] = viewer:DoesNodeMatchSearchParams(build, node)
		end
		viewer.searchParams = { }
		check("the search of the tree matches a node's Chinese lines", found[1] == true and found[2] == true and found[3] == false, table.concat({ tostring(found[1]), tostring(found[2]), tostring(found[3]) }, " / "))
	elseif COMPARE_VIEWS[frames] then
		-- The compare tab, once the tree's screenshot has been taken: the build as it is, with its
		-- three items and two gem groups, is loaded as the build to compare against; then the armour
		-- is taken off the build itself and a gem is added to its second group, so that the views have
		-- differences to show, among them a modifier and a gem that only one side has. Loading builds
		-- the whole second build and runs its calculations in one go. The first metric of the power
		-- report is chosen the way its drop-down does it, so that the report's list is in the summary
		-- too; the items are shown in full, as the checkbox of the items view has it.
		local build = main.modes.BUILD
		local compareTab = build.compareTab
		if frames == 243 then
			local loaded = compareTab:ImportBuild(build:SaveDB("xml"), "自检对比构筑")
			check("the build was loaded as the one to compare against", loaded == true, loaded)
			build.itemsTab.slots["Body Armour"]:SetSelItemId(0)
			build.itemsTab:PopulateSlots()
			table.insert(M.triggered.gemList, { nameSpec = "Arc", level = 1, quality = 0, enabled = true, count = 1, enableGlobal1 = true, enableGlobal2 = true })
			build.skillsTab:ProcessSocketGroup(M.triggered)
			build.buildFlag = true
			build.viewMode = "COMPARE"
			local select = compareTab.controls.comparePowerStatSelect
			select.selIndex = 2
			select.selFunc(2, select.list[2])
			compareTab.itemsExpandedMode = true
			compareTab.controls.itemsExpandedCheck.state = true
		end
		compareTab.compareViewMode = COMPARE_VIEWS[frames]
	elseif frames == 423 then
		-- The anoint popup, once the compare tree's screenshot has been moved away: an amulet whose
		-- enchantment is an anoint, so the popup's button reads "Remove <node>" and the item's line
		-- reads "Allocates <node>". Its list of notables is built by a coroutine over the next
		-- frames, sorted by name, so no calculation runs per node.
		local build = main.modes.BUILD
		local amulet = new("Item"):Item("Item Class: Amulets\nRarity: Magic\nAzure Amulet\n--------\nItem Level: 12\n--------\n+10 to all Attributes\nAllocates Maximum Block (enchant)\n")
		build.itemsTab:SetDisplayItem(amulet)
		build.viewMode = "ITEMS"
		build.itemsTab:AnointDisplayItem(1)
		-- the popup's list matches the translated notable names now (the notable DB exists only
		-- while the popup does)
		local popup = main.popups[1]
		local anointDb = popup and popup.controls and popup.controls.notableDB
		local notableNode
		for _, node in pairs(anointDb.db or { }) do
			if type(node) == "table" and node.recipe and node.recipe[1] and node.dn and node.dn:match("%a") and node.sd then
				notableNode = node
				break
			end
		end
		if notableNode then
			-- an anointable node, so the upstream filters pass it; the Chinese term is its own
			-- drawn name (a substring of itself)
			local drawnName = main:WrapString(notableNode.dn, 16, 4000)[1]
			anointDb.controls.search.buf = drawnName
			anointDb.controls.searchMode.selIndex = 2
			local chinese = anointDb:DoesNotableMatchFilters(notableNode)
			anointDb.controls.search.buf = notableNode.dn
			local english = anointDb:DoesNotableMatchFilters(notableNode)
			anointDb.controls.search.buf = ""
			check("the anoint list's search matches a Chinese term", chinese == true,
				tostring(chinese) .. " drawn=" .. tostring(drawnName))
			check("the anoint list's search still matches English", english == true, tostring(english))
		else
			check("the anoint list's search matches a Chinese term", false, "no anointable notable found")
		end
	elseif frames == 432 then
		-- The tree search with the reported state: two characters typed, the pointer over the box.
		-- The anoint popup goes away first; it holds the input. SelectControl select-alls (upstream
		-- does that on focus gain in a single-line box), so the caret states are set AFTER it, and
		-- again on every frame a screenshot of a new state is due (the draw must not be left to
		-- change them).
		main:ClosePopup()
		local build = main.modes.BUILD
		build.viewMode = "TREE"
		local search = build.treeTab.controls.treeSearch
		search.buf = "火焰"
		main:SelectControl(search)
		local ok, err = setCursor(search)
		check("the pointer was moved over the search box", ok == true, err)
	elseif frames == 433 or frames == 437 or frames == 441 or frames == 445 then
		local search = main.modes.BUILD.treeTab.controls.treeSearch
		if frames == 433 then
			search.caret, search.sel = 4, 4  -- the caret behind the first character
		elseif frames == 437 then
			search.caret, search.sel = 4, 7  -- the second character selected
		elseif frames == 441 then
			search.caret, search.sel = 4, 2  -- a selection reaching into the first character
		else
			main:SelectControl()  -- and without the focus
			setCursor(nil)
		end
	elseif frames == 454 then
		-- The item database, over the items tab, with its sort drop-down opened: this is the list
		-- the user reported English entries in. A second screenshot scrolls it to the bottom half.
		local build = main.modes.BUILD
		build.viewMode = "ITEMS"
		build.itemsTab.selectedDB = "UNIQUE"
		local sort = build.itemsTab.controls.uniqueDB.controls.sort
		sort.dropped = true
		sort.controls.scrollBar:SetOffset(22)
	elseif frames == 459 then
		local sort = main.modes.BUILD.itemsTab.controls.uniqueDB.controls.sort
		sort.controls.scrollBar:SetOffset(45)
	elseif frames == 462 then
		-- The unique DB's type values and the rare DB's row names (PoB's own class strings and
		-- crafted-comparison labels, filled in at run time), written out (value | drawn), so the
		-- English entries of the item DB's lists can be keyed off it.
		local build = main.modes.BUILD
		build.viewMode = "ITEMS"
		local db = build.itemsTab.controls.uniqueDB
		db.controls.sort.dropped = false
		local type = db.controls.type
		local out = assert(io.open(selftestDir .. "/uniques_types.txt", "w"))
		for _, value in ipairs(type.list) do
			out:write(value, " | ", main:WrapString(value, 16, 4000)[1], "\n")
		end
		out:close()
		out = assert(io.open(selftestDir .. "/rares_rows.txt", "w"))
		for _, item in pairs(main.rareDB.list) do
			out:write(item.name, " | ", main:WrapString(colorCodes.RARE .. item.name, 16, 4000)[1], "\n")
		end
		out:close()
		-- two of the drawn rows, a tagged weapon and a defence combination, now word themselves
		M.dist = main:WrapString(colorCodes.RARE .. "+2 Critical Quiver, Visceral Quiver", 16, 4000)[1]
		check("a crafted comparison's tagged name is Chinese", M.dist == "^xFFFF77暴击箭袋 +2，贯心箭袋", M.dist)
		M.dist = main:WrapString(colorCodes.RARE .. "Armour/Evasion Helmet, Runeforged Gladiatorial Helm", 16, 4000)[1]
		check("a crafted comparison's defence name is Chinese", M.dist == "^xFFFF77护甲/闪避头盔，符文角斗士头盔", M.dist)
	elseif frames == 468 then
		-- The unique DB's type drop-down for its screenshot, over the items tab (the craft popup
		-- of the frame before is closed first; the shot is kept at 471).
		local build = main.modes.BUILD
		build.viewMode = "ITEMS"
		main:ClosePopup()
		build.itemsTab.controls.uniqueDB.controls.type.dropped = true
	elseif frames == 464 then
		-- The craft popup, whose labels the user reported overflowing, and the base drop-down's
		-- distinguishing implicits, which go through the game's mod lines.
		local build = main.modes.BUILD
		build.viewMode = "ITEMS"
		main:ClosePopup()
		build.itemsTab:CraftItem()
		M.dist = main:WrapString("Shrouded Mail (+(20-25)% to Cold Resistance)", 16, 2000)[1]
		check("a base label's distinguishing implicit is worded through the game's mods", M.dist ~= "Shrouded Mail (+(20-25)% to Cold Resistance)", M.dist)

		M.dist = main:WrapString("Two-Stone Ring (+(12-16)% to Fire and Cold Resistances)", 16, 2000)[1]
		check("the two-stone ring's label keeps its name and its implicit", M.dist ~= "Two-Stone Ring (+(12-16)% to Fire and Cold Resistances)", M.dist)
		M.dist = main:WrapString("Runeforged Sacrificial Regalia (+1 to Level of all Corrupted Skill Gems)", 16, 2000)[1]
		check("a corrupted-gem-level distinction is Chinese", M.dist ~= "Runeforged Sacrificial Regalia (+1 to Level of all Corrupted Skill Gems)", M.dist)
		-- the affix drop-down's #-labels, of a stat whose row words "{}" without an index and one
		-- whose label carries the "+" of the affix line
		M.dist = main:WrapString("#% increased Damage with Bow Skills", 16, 2000)[1]
		check("a #-label whose row words {} without an index", M.dist == "弓类技能伤害提高 #%", M.dist)
		M.dist = main:WrapString("+# to Accuracy Rating", 16, 2000)[1]
		check("a #-label carrying the affix's own sign", M.dist == "+# 命中值", M.dist)
		-- the hybrid affix's label joins its two lines with a slash, and the craft preview's
		-- compare header
		M.dist = main:WrapString("#% increased Physical Damage/+# to Accuracy Rating", 16, 2000)[1]
		check("a hybrid affix's label words both of its lines", M.dist == "物理伤害提高 #%/+# 命中值", M.dist)
		M.dist = main:WrapString("Adding this mod will give: ", 16, 2000)[1]
		check("the craft preview's compare header", M.dist == "添加此词缀将使你获得： ", M.dist)
		-- the life-per-enemy-hit suffix's two #-labels, reported half-English in the suffix list
		-- (the local "Grants" variant was stolen by the old "Grants %s" frame)
		M.dist = main:WrapString("Gain # Life per Enemy Hit with Attacks", 16, 2000)[1]
		check("the life-per-enemy-hit label", M.dist == "攻击每击中一名敌人获得#点生命", M.dist)
		M.dist = main:WrapString("Gain # Life per Enemy Hit with Attacks if you have dealt a Critical Hit Recently", 16, 2000)[1]
		check("the life-per-enemy-hit label with its condition", M.dist == "若你在近期造成过暴击，则每次攻击击中敌人时获得 # 点生命", M.dist)
		M.dist = main:WrapString("Grants # Life per Enemy Hit", 16, 2000)[1]
		check("the local life-per-enemy-hit label", M.dist == "每击中一名敌人获得 # 点生命", M.dist)
		M.dist = main:WrapString("Grants Lesser Glacial Affinity", 16, 2000)[1]
		check("an affinity line still words itself through the verb", M.dist == "获得低阶冰川亲和", M.dist)
		-- the craft browser's tag list, PoB's own lower-case tag ids
		M.dist = main:WrapString("Tags: physical_damage, damage, physical, attack", 16, 2000)[1]
		check("the craft tooltip's tag list", M.dist == "标签：物理伤害，伤害，物理，攻击", M.dist)
		-- the item type line PoB composes from a flavour's origin and the item's class, whose
		-- English the user reported under the Aegis Aurora's header
		M.dist = main:WrapString("^x7F7F7FKalguuran Crest Shield", 16, 2000)[1]
		check("a flavour-origin type line", M.dist == "^x7F7F7F卡古兰纹章盾", M.dist)
		M.dist = main:WrapString("Ezomyte Bow", 16, 2000)[1]
		check("an Ezomyte type line", M.dist == "艾兹麦弓类", M.dist)
		M.dist = main:WrapString("Vaal Flask", 16, 2000)[1]
		check("a Vaal type line", M.dist == "瓦尔药剂", M.dist)
		M.dist = main:WrapString("Ring of Blows", 16, 2000)[1]
		check("a sentence that merely starts with a keyable word stays English", M.dist == "Ring of Blows", M.dist)
		-- the flavour texts: the game words Ashrend's afresh in Chinese (its PoE1 quote is gone in
		-- the translated table), so the entries' text is replaced while the Data module loads
		local ashrend
		for _, entry in pairs(data.flavourText) do
			if entry.id == "FourUniqueBodyDex3" then
				ashrend = entry
				break
			end
		end
		check("a flavour the game rewrote is the game's text", ashrend and ashrend.text[1] == "橡树虽已枯萎，依旧永世屹立。",
			ashrend and type(ashrend.text) == "table" and tostring(ashrend.text[1]) or tostring(ashrend and ashrend.text))
		-- the source line whose boss name the name columns lack (the game words it in the chest
		-- and quest rows); the audit passes such a line, because a partly translated line no
		-- longer equals its input
		M.dist = main:WrapString("Drops from Atziri's Vault in Vaal Temple", 16, 2000)[1]
		check("the vault boss's name in a source line", M.dist == "掉落自阿兹里的宝库（瓦尔密殿）", M.dist)
		-- the mist king's name itself holds " in ", which the lazy %s captures split wrong; the
		-- whole-line key words him and the area
		M.dist = main:WrapString("Source: Drops from The King in the Mists in Crux of Nothingness", 16, 2000)[1]
		check("the mist king's source line", M.dist == "来源：掉落自迷雾之王（虚无之症）", M.dist)
		-- the generated uniques' variant names: PoB camel-splits the mod's id, and the mod's own
		-- line words it
		M.dist = main:WrapString("Suffix Crit Chance For Jewel", 16, 2000)[1]
		check("a generated unique's variant name words its mod", M.dist == "暴击率提高 (4-8)%", M.dist)
		M.dist = main:WrapString("Prefix Attack Speed Percent If Rare Or Unique Enemy Nearby", 16, 2000)[1]
		check("another generated unique's variant name", M.dist == "在场有稀有或传奇敌人时，攻击速度提高 (5-8)%", M.dist)
		-- the hand-written variants of PoB's own uniques (the drop-down of The Adorned, whose two
		-- names PoB words itself)
		M.dist = main:WrapString("Cultivated (Rare Jewel Effect)", 16, 2000)[1]
		check("the adorned's variant name", M.dist == "已培育（稀有珠宝效果）", M.dist)
		M.dist = main:WrapString("Uncultivated", 16, 2000)[1]
		check("the adorned's other variant name", M.dist == "未培育", M.dist)
		-- Loreweave's variant names (the fourth id family the generated map missed at first) and
		-- the runeforging choice that keeps the item's own base
		M.dist = main:WrapString("Kulemak 13", 16, 2000)[1]
		check("a loreweave variant name", M.dist == "你和在场的友军的施法速度提高 (11-16)%", M.dist)
		M.dist = main:WrapString("Regular Base", 16, 2000)[1]
		check("the runeforging choice's regular-base name", M.dist == "原底材", M.dist)
		-- the essence list's label: the affix name translates, the square-bracketed mod line and
		-- the type word themselves
		M.dist = main:WrapString("强效丰裕精华   ^8[(15-18)% Increased Rarity of Items found] (Suffix)", 16, 2000)[1]
		check("an essence list's label", M.dist == "强效丰裕精华   ^8[物品稀有度提高 (15-18)%] （后缀）", M.dist)
		M.dist = main:WrapString("^8[+(20-40) to maximum Life] (Prefix)", 16, 2000)[1]
		check("a bracketed label without a name", M.dist == "^8[+(20-40) 生命上限] （前缀）", M.dist)
		-- the pale court's checklist and its per-equipped label, whose tag fill is keyed now
		M.dist = main:WrapString("1: 4% increased Skill Speed", 16, 2000)[1]
		check("a checklist line", M.dist == "1：技能速度提高 4%", M.dist)
		M.dist = main:WrapString("Per Equipped Item with a Speed modifier (0):", 16, 2000)[1]
		check("the per-equipped label's tag fill", M.dist == "每装备一件带有速度修正的物品（0）：", M.dist)
		-- the runeforging choices label themselves by the base's prefix word only
		M.dist = main:WrapString("Runeforged", 16, 2000)[1]
		check("the runeforging choice's prefix label", M.dist == "符文", M.dist)
		M.dist = main:WrapString("Runemastered", 16, 2000)[1]
		check("the runemastered choice's prefix label", M.dist == "符文师匠", M.dist)
		-- the gem search box's tip
		M.dist = main:WrapString("Prefix tag searches with a colon and exclude tags with a dash. e.g. :fire:lightning:-cold:area", 16, 2000)[1]
		check("the gem search box's tip", M.dist == "搜索标签时以冒号开头，用减号排除标签。例如 :fire:lightning:-cold:area", M.dist)
		-- the gem name box accepts typed Chinese (the filter no longer strips it) and the search
		-- matches the translated gem name
		local gemBox = build.skillsTab.socketGrid and build.skillsTab.socketGrid[1] and build.skillsTab.socketGrid[1][1] and build.skillsTab.socketGrid[1][1].nameSpec
			or build.skillsTab.gemSlots and build.skillsTab.gemSlots[1] and build.skillsTab.gemSlots[1].nameSpec
		if gemBox then
			gemBox:SetText("闪电")
			gemBox:UpdateSortCache()
			gemBox:BuildList("闪电")
			local hit = gemBox.list and gemBox.list[1]
			local hitName = hit and build.data.gems[hit] and build.data.gems[hit].name or tostring(hit)
			gemBox:SetText("")
			check("the gem search matches a Chinese term", hit ~= nil and hit ~= "", tostring(hitName) .. " -> " .. tostring(hitName and main:WrapString(hitName, 16, 4000)[1]))
			gemBox:SetText("闪电之矢")
			local before = gemBox.buf
			gemBox:Insert("矢")
			check("the gem name box accepts typed Chinese", gemBox.buf == before .. "矢", tostring(gemBox.buf))
			gemBox:SetText("")
			-- the two lineage gems whose names PoB strips the accents from
			M.dist = main:WrapString("Morrigan's Insight", 16, 2000)[1]
			check("an accent-stripped gem name", M.dist == "莫丽根的洞察", M.dist)
			M.dist = main:WrapString("Oisin's Oath", 16, 2000)[1]
			check("the other accent-stripped gem name", M.dist == "奥辛之誓", M.dist)
		-- the notes page's help lines
		M.dist = main:WrapString("You can use Ctrl +/- (or Ctrl+Scroll) to zoom in and out and Ctrl+0 to reset.", 16, 2000)[1]
		check("the notes page's zoom line", M.dist == "可用 Ctrl +/-（或 Ctrl+滚轮）缩放，Ctrl+0 重置。", M.dist)
		M.dist = main:WrapString("This field also supports different colors.  Using the caret symbol (^) followed by a Hex code or a number (0-9) will set the color.", 16, 2000)[1]
		check("the notes page's colour line", M.dist == "此编辑框也支持不同颜色。输入插入符（^）加十六进制代码或数字（0-9）即可设定颜色。", M.dist)
		M.dist = main:WrapString("Below are some common color codes PoB uses:", 16, 2000)[1]
		check("the notes page's colour-codes line", M.dist == "下面是 PoB 常用的一些颜色代码：", M.dist)
		-- the party page's help lines
		M.dist = main:WrapString("To import a build it must be exported with \"Export support\" enabled in the import/export tab", 16, 2000)[1]
		check("the party page's import line", M.dist == "要导入构筑，需先在导入/导出页启用 \"Export support\" 后导出", M.dist)
		M.dist = main:WrapString("Auras with the highest effect will take priority, your curses will take priority over a support's", 16, 2000)[1]
		check("the party page's priority line", M.dist == "效果最高的光环优先生效，你的诅咒会优先于辅助者的诅咒", M.dist)
		M.dist = main:WrapString("All of these effects can be found in the Calcs tab", 16, 2000)[1]
		check("the party page's calcs line", M.dist == "所有这些效果都可在计算页查看", M.dist)
		-- the tree heat map's config tooltip (three lines, the colours from the theme)
		M.dist = main:WrapString("When enabled, an estimate of the offensive and defensive strength of", 16, 2000)[1]
		check("the heat map tooltip's first line", M.dist == "启用后，将计算并以颜色直观显示每个未分配天赋的", M.dist)
		M.dist = main:WrapString("each unallocated passive is calculated and displayed visually.", 16, 2000)[1]
		check("the heat map tooltip's second line", M.dist == "攻击与防御强度预估。", M.dist)
		M.dist = main:WrapString("Offensive power shows as red, defensive power as blue.", 16, 2000)[1]
		check("the heat map tooltip's colour line", M.dist == "攻击强度显示为红色，防御强度显示为蓝色。", M.dist)
		-- the pale buckler's infusion variants, in the data's own permutations
		M.dist = main:WrapString("Max Res: 1 Fire, 3 Cold, 2 Lightning", 16, 2000)[1]
		check("a max-res infusion variant", M.dist == "抗性上限：1 火焰，3 冰霜，2 闪电", M.dist)
		M.dist = main:WrapString("Level: 1 Fire, 1 Cold, 2 Lightning", 16, 2000)[1]
		check("a level infusion variant with repeated numbers", M.dist == "等级：1 火焰，1 冰霜，2 闪电", M.dist)
		M.dist = main:WrapString("Life (Pre 0.4.0)", 16, 2000)[1]
		check("a versioned variant name", M.dist == "生命（0.4.0 之前）", M.dist)
		M.dist = main:WrapString("Magnitude of Damaging Ailments", 16, 2000)[1]
		check("the ailments magnitude variant", M.dist == "伤害性异常状态的强度", M.dist)
		-- the pale court's constant checklist line (it lives in the #-form table, which the
		-- checklist chain now consults)
		M.dist = main:WrapString("5: Your Elemental Resistances cannot be lowered by Curses", 16, 2000)[1]
		check("a constant checklist line", M.dist == "5：你的元素抗性无法被诅咒降低", M.dist)
		-- the desecrated popup's numbered enchant labels
		for i = (2), (4) do
			M.dist = main:WrapString("Enchant #" .. i .. ":", 16, 2000)[1]
			check("the enchant label #" .. i, M.dist == "附魔 #" .. i .. "：", M.dist)
		end
		-- the side panel's requirement warnings (the gem's name fills from the name table)
		M.dist = main:WrapString("You do not meet the Dexterity requirement of Falling Thunder", 16, 2000)[1]
		check("a requirement warning", M.dist == "未满足敏捷需求：霹雳闪", M.dist)
		M.dist = main:WrapString("You do not meet the Dexterity requirement of your total Dexterity support gems.", 16, 2000)[1]
		check("the support-gems requirement warning", M.dist == "未满足敏捷需求：你的敏捷辅助宝石总和", M.dist)
		M.dist = main:WrapString("Your unreserved Spirit is negative", 16, 2000)[1]
		check("the spirit warning", M.dist == "未保留的精魂为负", M.dist)
		-- the mod list's condition var names
		M.dist = main:WrapString("Weapon Set 1", 16, 2000)[1]
		check("the weapon-set condition var", M.dist == "武器组 1", M.dist)
		M.dist = main:WrapString("Affected By Herald", 16, 2000)[1]
		check("the herald condition var", M.dist == "受到捷技能影响", M.dist)
		-- the conversion rows' source labels
		M.dist = main:WrapString("Skill Physical Damage Convert To Cold", 16, 2000)[1]
		check("the convert-to source label", M.dist == "技能物理伤害转化为冰霜", M.dist)
		M.dist = main:WrapString("Damage Gain As Chaos", 16, 2000)[1]
		check("the gain-as source label", M.dist == "获得混沌伤害", M.dist)
		M.dist = main:WrapString("Damage Gain Is Only Cold", 16, 2000)[1]
		check("the gain-only source label", M.dist == "仅获得冰霜伤害", M.dist)
		else
			check("the gem search matches a Chinese term", false, "no gem name box")
		end
		-- the item DB's search box, which matched the English data only: a Chinese term must find
		-- the item through the translated name
		local db = build.itemsTab.controls.uniqueDB
		local loreweave
		for _, item in pairs(main.uniqueDB.list) do
			if item.title == "Loreweave" then
				loreweave = item
				break
			end
		end
		if loreweave then
			local zhName = main:WrapString(loreweave.name, 16, 4000)[1]
			db.controls.search.buf = "满"
			db.controls.searchMode.selIndex = 2
			local chinese = db:DoesItemMatchFilters(loreweave)
			db.controls.search.buf = "Loreweave"
			local english = db:DoesItemMatchFilters(loreweave)
			db.controls.search.buf = ""
			check("the item DB's search matches a Chinese term", chinese == true,
				tostring(chinese) .. " drawn name=" .. tostring(zhName))
			check("the item DB's search still matches English", english == true, tostring(english))
		-- the amulet class words itself as the game does (the early 护身符 override is gone)
		M.dist = main:WrapString("Amulet", 16, 2000)[1]
		check("the amulet class follows the game's name", M.dist == "项链", M.dist)
		-- the catalyst quality line: the real format has only two colour codes, so "+20%
		-- (augmented)" is one piece and the bracketed tag needs its own key
		M.dist = main:WrapString("^x7F7F7FQuality (Cold Modifiers): ^x7F7F7F+20% (augmented)", 16, 2000)[1]
		check("a catalyst quality line", M.dist == "^x7F7F7F品质（冰霜词缀）：^x7F7F7F+20% （已强化）", M.dist)
		else
			check("the item DB's search matches a Chinese term", false, "no Loreweave in the DB")
		end
	elseif frames == 470 then
		M.dist = main:WrapString("Grants Lesser Glacial Affinity", 16, 2000)[1]
		check("an affinity line is worded from the game's affinities table", M.dist == "获得低阶冰川亲和", M.dist)
		M.dist = main:WrapString("Small Passive Skills in Radius also grant +(2-3)% to Chaos Resistance", 16, 2000)[1]
		check("a time-lost jewel's radius line is composed in Chinese", M.dist == "范围内的小型天赋也会赋予混沌抗性 +(2-3)%", M.dist)
		-- The whole unique database, line by line: every text an item tooltip can draw (title,
		-- base, mod lines, the source line) through translate(), and the lines that stay English
		-- written to uniques_leftover.txt for the batch review.
		local ok, err = pcall(function()
			local out = assert(io.open(selftestDir .. "/uniques_leftover.txt", "w"))
			local items, lines, left = 0, 0, 0
			for _, item in pairs(main.uniqueDB.list) do
				items = items + 1
				local texts = { }
				if item.title then
					texts[#texts + 1] = item.title
				end
				if item.baseName then
					texts[#texts + 1] = item.baseName
				end
				for _, list in ipairs({ item.explicitModLines, item.implicitModLines, item.runeModLines, item.enchantModLines }) do
					for _, ml in ipairs(list or { }) do
						texts[#texts + 1] = ml.line
					end
				end
				if item.source then
					texts[#texts + 1] = "Source: " .. item.source
				end
				local checked = { }
				for _, text in ipairs(texts) do
					if text and text:match("%a%a") and not checked[text] then
						checked[text] = true
						lines = lines + 1
						local drawn = main:WrapString(text, 16, 4000)[1]
						if drawn == text then
							left = left + 1
							out:write((item.name or "?"), " | ", text, "\n")
						end
					end
				end
			end
			out:close()
			check("the unique DB audit", true, string.format("%d items, %d lines, %d left English", items, lines, left))
		end)
		if not ok then
			check("the unique DB audit ran without an error", false, err)
		end
	elseif frames >= 434 and frames <= 451 then
		-- Watch the box: the last run had its text turn into "?火" during these frames — that one
		-- was real keystrokes landing in the focused box while the run was going — and the report
		-- is to say exactly when the text changes.
		local search = main.modes.BUILD.treeTab.controls.treeSearch
		local bytes = { }
		for i = 1, #search.buf do
			bytes[i] = string.format("%02X", search.buf:byte(i))
		end
		M.bufLog = (M.bufLog or "") .. frames .. ":(" .. table.concat(bytes, " ") .. " c" .. tostring(search.caret) .. " s" .. tostring(search.sel) .. ") "
	elseif frames == 453 then
		local search = main.modes.BUILD.treeTab.controls.treeSearch
		check("the search box's text through the states", true, M.bufLog or "none")
	elseif frames == 450 then
		local search = main.modes.BUILD.treeTab.controls.treeSearch
		check("two characters scroll the box not at all", (search.controls.scrollBarH.offset or 0) == 0, search.controls.scrollBarH.offset)
		check("the search box reports its place", true, string.format("caret=%s sel=%s", tostring(search.caret), tostring(search.sel)))
	elseif frames == 452 then
		-- The colour an escape sets stays set after the draw, as the host's does: the edit box
		-- draws the text behind the caret without a colour of its own and lets it inherit the one
		-- the text in front carried — which put a Chinese character after the caret in whatever
		-- colour the last drawing had left.
		SetDrawColor(255, 0, 0)
		M.font.draw("^7字", 0, 0, "LEFT", 16, "VAR")
		local r, g = GetDrawColor()
		check("a colour an escape sets stays set after the draw", r == 1 and g == 1, r .. " " .. g)
		SetDrawColor(255, 0, 0)
		M.font.draw("字", 0, 0, "LEFT", 16, "VAR")
		r, g = GetDrawColor()
		check("a draw without an escape leaves the colour as it was", r == 255 and g == 0, r .. " " .. g)
		-- A selection whose end a double-click has put inside a character is snapped onto the
		-- character's boundaries when the next key is handled. A box of one's own keeps the real
		-- keystrokes of whoever is at the machine out of the check.
		local box = new("EditControl"):EditControl({ "TOPLEFT", nil, "TOPLEFT" }, { -1000, -1000, 200, 20 }, "", nil)
		box.buf = "火焰"
		box.sel, box.caret = 2, 7
		box:OnKeyDown("ESCAPE")
		check("a selection end inside a character is snapped", box.sel == 1 and box.caret == 7, tostring(box.sel) .. " " .. tostring(box.caret))
	end
	if frames >= 30 then
		-- Bottom right, away from the lists on the left: the screenshots are to show PoB's own labels.
		local w, h = GetScreenSize()
		local x, y = w - 640, h - 250
		if M.tip and main.modes.BUILD.viewMode == M.tipView then
			SetDrawLayer(nil, 100)
			local viewPort = { x = 250, y = 30, width = w - 250, height = h - 30 }
			local at = M.tipAt or { 300, 80, 400, 200 }
			M.tip:Draw(at[1], at[2], at[3], at[4], viewPort)
			if M.tip2 then
				at = M.tip2At or { 1100, 120, 20, 20 }
				M.tip2:Draw(at[1], at[2], at[3], at[4], viewPort)
			end
			if M.popupTip and M.tipView == "TREE" then
				M.popupTip:Draw(760, 150, 500, 60, viewPort)
			end
			SetDrawLayer(nil, 0)
		end
		DrawString(x, y, "LEFT", 16, "VAR", "^xFFFFFF简体中文探针 ^7DPS 123,456 ^xFF8080攻击速度 ^x7777770123 ^7未收录字：龘")
		for i, line in ipairs(M.lines) do
			DrawString(x, y + 20 * i, "LEFT", 16, "VAR", line)
		end
		for i, line in ipairs(M.wrapped) do
			DrawString(x, y + 20 * #M.lines + 4 + 18 * i, "LEFT", 16, "VAR", line)
		end
		DrawString(x, y + 20 * #M.lines + 4 + 18 * (#M.wrapped + 1) + 6, "LEFT", 20, "VAR", "字号 20：天赋树与物品说明")
		DrawString(x, y + 20 * #M.lines + 4 + 18 * (#M.wrapped + 1) + 36, "LEFT", 24, "VAR", "字号 24：标题")
		for i, label in ipairs(M.labels) do
			DrawString(x, y + 20 * #M.lines + 4 + 18 * (#M.wrapped + 1) + 66 + 18 * i, "LEFT", 16, "VAR", label)
		end
	end
	-- One screenshot of each view, after it had half a second to settle.
	if SHOTS[frames] then
		-- Console commands run at the start of the next frame and the screenshot is
		-- taken at the end of the frame that runs the command, so ask one frame early.
		ConExecute("screenshot png")
	elseif SHOTS[frames - 3] then
		local ok, what = keepShot(SHOTS[frames - 3])
		check("screenshot " .. SHOTS[frames - 3] .. ".png saved", ok == true, what)
		report:flush()
	elseif frames >= EXIT_FRAME then
		check("frames rendered after Init", frames >= EXIT_FRAME, frames)
		check("mode after startup", main.mode == "LIST" or main.mode == "BUILD", main.mode)
		check("no error prompt while running", errorPrompt() == nil, errorPrompt())
	end
end

function M.afterInit(dir, srcDir, font, zh, names, translateTree, templateTime, templateError)
	MakeDir(dir)
	selftestDir = dir
	M.font = font
	report = assert(io.open(dir .. "/selftest.txt", "w"))
	local ok, err = pcall(init, srcDir, font, zh, names, translateTree, templateTime, templateError)
	if not ok then
		check("checks after Init ran without an error", false, err)
	end
	report:flush()
end

function M.onFrame(dir, frames)
	local ok, err = pcall(frame, frames)
	if not ok then
		check("frame " .. frames .. " ran without an error", false, err)
		frames = EXIT_FRAME  -- close below, so that no dialog waits for a click
	end
	if frames >= EXIT_FRAME then
		-- LaunchZh.lua saves no build of this run and puts the settings back as it found them (M.exiting).
		M.exiting = true
		report:close()
		Exit()
	end
end

return M
