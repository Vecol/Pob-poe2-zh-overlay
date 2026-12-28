-- Self-test companion for translate/LaunchZh.lua, loaded only with --selftest.
--
-- Starts the unmodified program once, checks that it resolves everything against src/, puts an
-- item and a gem group into a build, asks for five screenshots (the item list, the skill list,
-- the calcs tab, the configuration tab, the passive tree) and closes. Results go to
-- selftest\selftest.txt next to this file, the screenshots as items.png, skills.png, calcs.png,
-- config.png and tree.png beside it.
--
-- Nothing in here may raise: the host shows a Lua error as a dialog and then waits for a click.
-- Every check runs under pcall, a failure is a line in the report, and the program is closed at
-- the end whatever happened.

local M = { }

local SHOT_FRAME = 240  -- the last of the five screenshots; the others are asked for 30 frames earlier each
local EXIT_FRAME = 248
-- The views of the build in the order the screenshots show them; a view is switched to two frames
-- after the screenshot before it was asked for.
local VIEWS = { [120] = "items", [150] = "skills", [180] = "calcs", [210] = "config", [240] = "tree" }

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

-- The stat exists in PoB's data and in the game's; the game translates it.
local STAT = "attack_speed_+%"
local PARAGRAPH = "本地化层只在显示时替换文本：技能与宝石说明来自国服客户端自带的简体中文数据，计算与分享码始终保持英文。DPS 123,456，攻击速度 1.5 次/秒。"

local function init(srcDir, font, zh, names)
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
	check("dev mode (repository checkout)", launch.devMode == true, tostring(launch.devMode))
	check("no error prompt after Init", errorPrompt() == nil, errorPrompt())
	check("glyph atlases for CJK text are loaded", font.atlasCount > 0, font.atlasCount)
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
	M.gem = main:WrapString("^x8888FFGround Slam ^720/0", 16, 600)[1]
	check("a gem keeps its level and quality around a translated name", M.gem == "^x8888FF" .. (names["Ground Slam"] or "Ground Slam") .. " ^720/0", M.gem)
	M.both = main:WrapString("Temporalis, Silk Robe\nGround Slam 20/0", 16, 600)
	check("every line of a multi-line text is looked up", #M.both == 2 and M.both[1] == M.unique and M.both[2] == (names["Ground Slam"] or "Ground Slam") .. " 20/0", table.concat(M.both, " | "))
	-- What PoB puts together for its side panels: "label: value", and a stat label with the
	-- abbreviations the panels add in parentheses.
	M.caption = main:WrapString("Main Skill: Both", 16, 600)[1]
	check("a caption keeps what follows its label", M.caption == zh["Main Skill:"] .. "Both", M.caption)
	M.bare = main:WrapString("^7Average Damage:", 16, 600)[1]
	check("a label on its own gets its colon", M.bare == "^7" .. zh["Average Damage"] .. "：", M.bare)
	M.paired = main:WrapString("Fire Resistance: -69%", 16, 600)[1]
	check("a label zh.lua holds without a colon keeps its value", M.paired == zh["Fire Resistance"] .. "：-69%", M.paired)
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
	M.closed = main:WrapString("Current ^x7070FFMana^7 %:", 16, 600)[1]
	check("a code that closed a colour closes it again", M.closed == "当前^x7070FF魔力^7百分比：", M.closed)
	-- The game keeps the English in brackets in some of its strings, "力量(Strength,Str):" for
	-- "Strength:"; the names table holds them without, the way its panels show them.
	M.stat = main:WrapString("^xE05030Strength:", 16, 600)[1]
	check("a stat label comes without the English the game keeps in brackets", M.stat == "^xE05030" .. names["Strength:"] and not names["Strength:"]:find("(", 1, true), M.stat)
	-- Drawn on every frame, so the screenshots show DrawString's own lookup next to PoB's own labels.
	M.labels = { "^7Main Skill:", "Import/Export Build", "New Folder", "LIFE", M.gem, M.row }
end

-- Content for the screenshots: an item in the item list, a gem group in the skill list. The item is
-- made the way PoB makes one from text copied out of the game; its paste functions are not used,
-- since they read the clipboard and may open a prompt, which nobody would answer while this runs.
local function addContent()
	-- PoB2 keeps the open build in its table of modes; there is no main.build.
	local build = main.modes.BUILD
	local item = new("Item"):Item("Item Class: Body Armours\nRarity: Normal\nSilk Robe\n")
	build.itemsTab:AddItem(item)
	M.item = item.name
	local group = { label = "", enabled = true, gemList = { { nameSpec = "Ground Slam", level = 1, quality = 0, enabled = true, count = 1, enableGlobal1 = true, enableGlobal2 = true } } }
	table.insert(build.skillsTab.socketGroupList, group)
	build.skillsTab.controls.groupList.selIndex = #build.skillsTab.socketGroupList
	build.skillsTab.controls.groupList.selValue = group
	build.viewMode = "ITEMS"
	build.buildFlag = true
	return M.item .. ", " .. #build.skillsTab.socketGroupList .. " group"
end

local function frame(frames)
	if frames == 40 and main.mode ~= "BUILD" then
		-- Takes effect in the next frame; this is what the build list's New button does.
		main:SetMode("BUILD", false, "Unnamed build")
	end
	if frames == 60 then
		-- One frame after a build was asked for at the earliest: the mode changes in between.
		local ok, result = pcall(addContent)
		check("an item and a gem group were added to the build", ok, result)
		report:flush()
	elseif VIEWS[frames + 30] then
		-- Two frames after the previous screenshot was asked for: it is taken at the end of the next frame.
		main.modes.BUILD.viewMode = string.upper(VIEWS[frames + 30])
	end
	if frames >= 30 then
		-- Bottom right, away from the lists on the left: the screenshots are to show PoB's own labels.
		local w, h = GetScreenSize()
		local x, y = w - 640, h - 250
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
	if VIEWS[frames] then
		-- Console commands run at the start of the next frame and the screenshot is
		-- taken at the end of the frame that runs the command, so ask one frame early.
		ConExecute("screenshot png")
	elseif VIEWS[frames - 3] then
		local ok, what = keepShot(VIEWS[frames - 3])
		check("screenshot " .. VIEWS[frames - 3] .. ".png saved", ok == true, what)
		report:flush()
	elseif frames >= EXIT_FRAME then
		check("frames rendered after Init", frames >= EXIT_FRAME, frames)
		check("mode after startup", main.mode == "LIST" or main.mode == "BUILD", main.mode)
		check("no error prompt while running", errorPrompt() == nil, errorPrompt())
	end
end

function M.afterInit(dir, srcDir, font, zh, names)
	MakeDir(dir)
	selftestDir = dir
	report = assert(io.open(dir .. "/selftest.txt", "w"))
	local ok, err = pcall(init, srcDir, font, zh, names)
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
		report:close()
		Exit()
	end
end

return M
