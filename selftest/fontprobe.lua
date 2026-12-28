#@ SimpleGraphic
-- Standalone check of translate/font.lua with the stock launcher (no PoB):
--   runtime\<launcher>.exe <the absolute path of this file>   (a relative path crashes the launcher)
-- Writes fontprobe.txt next to this file and a screenshot under runtime\SimpleGraphic\Screenshots.
local selfPath = ...
local dir = selfPath:match("^(.*)[/\\][^/\\]+$") or "."
local overlayDir = dir:match("^(.*)[/\\][^/\\]+$") or "."
local log = { }
local function logf(fmt, ...)
	log[#log + 1] = string.format(fmt, ...)
end
local function writeLog()
	local f = assert(io.open(dir .. "/fontprobe.txt", "w"))
	f:write(table.concat(log, "\n"), "\n")
	f:close()
end

local font = dofile(overlayDir .. "/font.lua")(overlayDir .. "/build/zh/font")
local text = "^xFFFFFF简体中文探针 ^7DPS 123,456 ^xFF8080攻击速度 ^x7777770123 ^7未收录字：龘"
local lines

local probe = { }

function probe:OnInit()
	RenderInit("DPI_AWARE")
	local ok, err = pcall(font.load)
	if not ok then
		logf("font.load failed: %s", tostring(err))
		writeLog()
		Exit()
		return
	end
	logf("atlases: %d", font.atlasCount)
	logf("hasWide(text): %s   hasWide(ascii): %s", tostring(font.hasWide(text)), tostring(font.hasWide("DPS")))
	logf("width16 mixed: %d   latin only: %d", font.width(text, 16, "VAR"), font.width("DPS 123,456", 16, "VAR"))
	logf("host width16 latin only: %d", DrawStringWidth(16, "VAR", "DPS 123,456"))
	lines = font.wrap("本地化层只在显示时替换文本：技能与宝石说明来自国服客户端自带的简体中文数据，计算与分享码始终保持英文。DPS 123,456，攻击速度 1.5 次/秒。", 16, "VAR", 360)
	for i, line in ipairs(lines) do
		logf("wrap %d (%d px): %s", i, font.width(line, 16, "VAR"), line)
	end
end

local frames = 0
function probe:OnFrame()
	frames = frames + 1
	SetDrawColor(1, 1, 1)
	DrawString(24, 20, "LEFT", 16, "VAR", "host DrawString, ASCII only")
	font.draw(text, 24, 44, "LEFT", 16, "VAR")
	for i, line in ipairs(lines) do
		font.draw(line, 24, 70 + 20 * i, "LEFT", 16, "VAR")
	end
	font.draw("字号 20：天赋树与物品说明 ABC abc", 24, 240, "LEFT", 20, "VAR")
	font.draw("字号 24：标题 ABC abc", 24, 272, "LEFT", 24, "VAR")
	font.draw("字号 12：小字 ABC abc", 24, 312, "LEFT", 12, "VAR")
	font.draw("居中对齐 CENTER", 400, 340, "CENTER", 16, "VAR")
	font.draw("右对齐 RIGHT", 600, 370, "RIGHT", 16, "VAR")
	if frames == 40 then
		ConExecute("screenshot png")
	elseif frames >= 48 then
		logf("frames drawn: %d", frames)
		writeLog()
		Exit()
	end
end
SetMainObject(probe)
