-- Self-test companion for translate/LaunchZh.lua, loaded only with --selftest.
--
-- Starts the unmodified program once, checks that it resolves everything against src/,
-- asks for a screenshot and closes. Results go to selftest\selftest.txt next to this file;
-- the screenshot itself is written by the host under runtime\SimpleGraphic\Screenshots.

local M = { }

local SHOT_FRAME = 150
local EXIT_FRAME = 158

local report

local function check(label, ok, extra)
	report:write(string.format("%-50s %s%s\n", label, ok and "OK" or "FAIL", extra ~= nil and ("   " .. tostring(extra)) or ""))
	return ok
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
	return (msg:gsub("%^%d", ""):gsub("%^x%x%x%x%x%x", ""))
end

-- The stat exists in PoB's data and in the game's; the game translates it.
local STAT = "attack_speed_+%"
local PARAGRAPH = "本地化层只在显示时替换文本：技能与宝石说明来自国服客户端自带的简体中文数据，计算与分享码始终保持英文。DPS 123,456，攻击速度 1.5 次/秒。"

function M.afterInit(dir, srcDir, font, zh)
	MakeDir(dir)
	report = assert(io.open(dir .. "/selftest.txt", "w"))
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
	M.font = font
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
	check("text without a translation is left as it is", main:WrapString("No such text", 16, 300)[1] == "No such text")
	-- Drawn on the frame, so the screenshot shows DrawString's own lookup next to PoB's buttons.
	M.labels = { "^7Main Skill:", "Import/Export Build", "New Folder", "LIFE" }
	report:flush()
end

function M.onFrame(dir, frames)
	if frames >= 30 then
		-- Drawn after the program, so the screenshot shows CJK text in tooltips' sizes and wrapping.
		DrawString(24, 24, "LEFT", 16, "VAR", "^xFFFFFF简体中文探针 ^7DPS 123,456 ^xFF8080攻击速度 ^x7777770123 ^7未收录字：龘")
		for i, line in ipairs(M.lines) do
			DrawString(24, 24 + 20 * i, "LEFT", 16, "VAR", line)
		end
		for i, line in ipairs(M.wrapped) do
			DrawString(24, 90 + 18 * i, "LEFT", 16, "VAR", line)
		end
		DrawString(24, 90 + 18 * (#M.wrapped + 1) + 10, "LEFT", 20, "VAR", "字号 20：天赋树与物品说明")
		DrawString(24, 90 + 18 * (#M.wrapped + 1) + 40, "LEFT", 24, "VAR", "字号 24：标题")
		for i, label in ipairs(M.labels) do
			DrawString(300 + 110 * ((i - 1) % 2), 90 + 18 * (#M.wrapped + 1) + 10 + 20 * math.floor((i - 1) / 2), "LEFT", 16, "VAR", label)
		end
	end
	if frames == SHOT_FRAME then
		-- Console commands run at the start of the next frame and the screenshot is
		-- taken at the end of the frame that runs the command, so ask one frame early.
		ConExecute("screenshot png")
	elseif frames >= EXIT_FRAME then
		check("frames rendered after Init", frames >= EXIT_FRAME, frames)
		check("mode after startup", main.mode == "LIST" or main.mode == "BUILD", main.mode)
		check("no error prompt while running", errorPrompt() == nil, errorPrompt())
		report:close()
		Exit()
	end
end

return M
