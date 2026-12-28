#@ SimpleGraphic
-- Font "plan B" spike for the Simplified Chinese localization of Path of Building (PoE2).
--
-- Shows that the STOCK runtime can display Chinese: CJK glyphs come from atlases baked by
-- translate/tools/gen_atlas.py and are drawn one textured quad each through the 9-argument
-- DrawImage(). Latin text keeps going through the host's DrawString.
--
-- Run from the repository root (or use run.cmd):
--   runtime\Path of Building-PoE2.exe translate\spike\FontSpike.lua
-- Leaves out\result.txt next to this file and a PNG under runtime\SimpleGraphic\Screenshots.

local scriptPath = ...
local scriptDir = scriptPath:match("^(.*)[/\\][^/\\]+$") or "."
local outDir = scriptDir .. "/out/"

local log = { }
local function logf(fmt, ...)
	log[#log + 1] = string.format(fmt, ...)
end

local function writeLog(name)
	local f = io.open(outDir .. name, "w")
	if f then
		f:write(table.concat(log, "\n"), "\n")
		f:close()
	end
end

ConExecute("set vid_mode 9")
ConExecute("set vid_resizable 1")
SetWindowTitle("PoB2 zh - font plan B spike")

---------------------------------------------------------------------------
-- Atlas-backed text drawing (prototype of the real library)
---------------------------------------------------------------------------
local hostDrawString = DrawString
local hostDrawStringWidth = DrawStringWidth

-- Where the host's bitmap fonts put the baseline inside a line box (measured from
-- Liberation Sans.tgf: 13px of 16, 16px of 20).
local LATIN_BASELINE = 0.8125

local atlases = { }
local glyphsDrawn = 0

local function utf8Next(text, i)
	local b = text:byte(i)
	if b < 0xE0 then
		return (b - 0xC0) * 64 + (text:byte(i + 1) - 0x80), i + 2
	elseif b < 0xF0 then
		return (b - 0xE0) * 4096 + (text:byte(i + 1) - 0x80) * 64 + (text:byte(i + 2) - 0x80), i + 3
	end
	return (b - 0xF0) * 262144 + (text:byte(i + 1) - 0x80) * 4096 + (text:byte(i + 2) - 0x80) * 64 + (text:byte(i + 3) - 0x80), i + 4
end

local function loadAtlas(name)
	local atlas = dofile(outDir .. name .. ".lua")
	atlas.name = name
	local handle = NewImageHandle()
	handle:Load(outDir .. atlas.image, "CLAMP")
	atlas.handle = handle
	atlas.uv = { }
	return atlas
end

local function drawGlyph(atlas, idx, x, top, cw, ch)
	local uv = atlas.uv[idx]
	if not uv then
		local col = (idx - 1) % atlas.cols
		local row = math.floor((idx - 1) / atlas.cols)
		uv = {
			col * atlas.cellW / atlas.width,
			row * atlas.cellH / atlas.height,
			(col + 1) * atlas.cellW / atlas.width,
			(row + 1) * atlas.cellH / atlas.height,
		}
		atlas.uv[idx] = uv
	end
	DrawImage(atlas.handle, x, top, cw, ch, uv[1], uv[2], uv[3], uv[4])
	glyphsDrawn = glyphsDrawn + 1
end

-- Draws text whose colour escapes have already been split off; returns the new x.
local function drawSegments(atlas, text, x, y, h, font, scale)
	local from, n = 1, #text
	local top = y + math.floor(h * LATIN_BASELINE + 0.5) - atlas.baseline * scale
	local cw, ch = atlas.cellW * scale, atlas.cellH * scale
	while from <= n do
		local s, e = text:find("^[\128-\255]+", from)
		if s then
			local i = s
			while i <= e do
				local cp
				cp, i = utf8Next(text, i)
				local idx = atlas.index[cp]
				if idx then
					drawGlyph(atlas, idx, x, top, cw, ch)
					x = x + atlas.adv[idx] * scale
				else
					hostDrawString(x, y, "LEFT", h, font, "?")
					x = x + hostDrawStringWidth(h, font, "?")
				end
				x = math.ceil(x)
			end
			from = e + 1
		else
			local s2 = text:find("[\128-\255]", from)
			local e2 = s2 and s2 - 1 or n
			local seg = text:sub(from, e2)
			hostDrawString(x, y, "LEFT", h, font, seg)
			x = x + hostDrawStringWidth(h, font, seg)
			from = e2 + 1
		end
	end
	return x
end

-- Drop-in for the host DrawString(): same arguments, plus the atlas to use.
local function drawText(atlas, text, x, y, h, font, scale)
	if not text:find("^", 1, true) then
		return drawSegments(atlas, text, x, y, h, font, scale)
	end
	local r, g, b, a = GetDrawColor()
	local pos, segStart, n = 1, 1, #text
	while pos <= n do
		local s = text:find("^", pos, true)
		if not s then
			break
		end
		-- "^N" or "^xRRGGBB"; anything else behind a '^' is ordinary text.
		local esc = text:sub(s, s + 1):match("^%^%d$") or text:sub(s, s + 7):match("^%^[xX]%x%x%x%x%x%x$")
		if not esc then
			pos = s + 1
		else
			if s > segStart then
				x = drawSegments(atlas, text:sub(segStart, s - 1), x, y, h, font, scale)
			end
			SetDrawColor(esc)
			segStart = s + #esc
			pos = segStart
		end
	end
	x = drawSegments(atlas, text:sub(segStart), x, y, h, font, scale)
	SetDrawColor(r, g, b, a)
	return x
end

local function widthText(atlas, text, h, font, scale)
	local w = 0
	local from, n = 1, #text
	while from <= n do
		local s, e = text:find("^[\128-\255]+", from)
		if s then
			local i = s
			while i <= e do
				local cp
				cp, i = utf8Next(text, i)
				local idx = atlas.index[cp]
				w = w + (idx and atlas.adv[idx] * scale or h)
			end
			from = e + 1
		else
			local s2 = text:find("[\128-\255]", from)
			local e2 = s2 and s2 - 1 or n
			w = w + hostDrawStringWidth(h, font, text:sub(from, e2))
			from = e2 + 1
		end
	end
	return w
end

-- CJK-aware wrapping: may break between any two characters, never inside one.
local function wrapText(atlas, text, h, font, scale, maxWidth)
	local lines = { }
	local lineStart, x, i, n = 1, 0, 1, #text
	while i <= n do
		local b = text:byte(i)
		local cp, next
		if b >= 128 then
			cp, next = utf8Next(text, i)
		else
			cp, next = b, i + 1
		end
		local idx = atlas.index[cp]
		local adv = idx and atlas.adv[idx] * scale or hostDrawStringWidth(h, font, text:sub(i, next - 1))
		if x + adv > maxWidth and i > lineStart then
			lines[#lines + 1] = text:sub(lineStart, i - 1)
			lineStart, x = i, 0
		end
		x = x + adv
		i = next
	end
	if lineStart <= n then
		lines[#lines + 1] = text:sub(lineStart)
	end
	return lines
end

---------------------------------------------------------------------------
-- Test scene
---------------------------------------------------------------------------
local SAMPLE = "流放之路2 天赋模拟器：物理伤害 +123.4，攻击速度 1.5 次/秒，每秒伤害 123,456。"
local COLORED = "^xFFFFFF生命^7 恢复 ^xFF5050+50^7 点，^x8888FF法力^7 保留 ^xFF505050%^7，^xFFFF00闪电^7 抗性 +31%，未收录字：龘"
local PARAGRAPH = "流放之路2的天赋模拟器可以在离线环境下计算流派伤害。你可以导入国服的装备与技能，调整配置选项，查看每秒伤害、生存能力与各种异常状态的详细分解。本地化层只在显示时替换文本，计算与分享码始终保持英文。"

local WORDS = {
	"伤害", "生命", "护甲", "闪避", "抗性", "火焰", "冰霜", "闪电", "混沌", "攻击",
	"速度", "暴击", "命中", "提高", "降低", "更多", "更少", "范围", "持续", "时间",
	"技能", "宝石", "辅助", "装备", "武器", "头盔", "手套", "靴子", "戒指", "项链",
	"腰带", "药剂", "传奇", "稀有", "魔法", "普通", "词缀", "前缀", "后缀", "属性",
	"力量", "敏捷", "智慧", "信仰", "等级", "需求", "插槽", "品质", "腐化", "交易",
	"导入", "导出", "设置", "选项", "帮助", "保存", "加载", "删除", "新建", "备注",
	"配置", "输出", "数据", "统计", "计算", "防御", "进攻", "光环", "诅咒", "增益",
	"中毒", "点燃", "感电", "冰缓", "流血", "晕眩", "每秒", "几率", "附加", "吸收",
	"回复", "保留", "消耗", "召唤", "仆从", "图腾", "地雷", "陷阱", "法术", "投射物",
}

local seed = 7
local function rnd(n)
	seed = (seed * 1103515245 + 12345) % 2147483648
	return seed % n + 1
end

local SIZES = { 12, 14, 16, 18, 20, 22, 24, 28 }

-- Picks the atlas whose em is closest to 0.86 * h, like the real library would.
local function pickAtlas(h)
	local em = 0.86 * h
	local best, bestDiff
	for _, atlas in ipairs({ atlases.sh14, atlases.sh17 }) do
		local diff = math.abs(atlas.em - em)
		if not bestDiff or diff < bestDiff then
			best, bestDiff = atlas, diff
		end
	end
	return best, em / best.em
end

local function setGray(c)
	SetDrawColor(c[1], c[2], c[3])
end

local GRAY = { 0.78, 0.78, 0.78 }
local DIM = { 0.5, 0.56, 0.66 }
local RULER = { 0.35, 0.38, 0.44 }

local function drawScene()
	local before = glyphsDrawn
	local left = "LEFT"
	SetDrawColor(1, 1, 1)
	hostDrawString(24, 14, left, 18, "VAR BOLD", "Font plan B spike: stock SimpleGraphic.dll, CJK glyphs drawn from atlas via DrawImage()")

	local y = 62
	setGray(GRAY)
	hostDrawString(24, y, left, 16, "VAR", "Latin VAR 16: The quick brown fox jumps over the lazy dog 0123456789 |HxgAf|")
	y = y + 24
	SetDrawColor(1, 1, 1)
	drawText(atlases.sh14, SAMPLE, 24, y, 16, "VAR", 1)
	y = y + 24
	drawText(atlases.yh14, SAMPLE, 24, y, 16, "VAR", 1)
	y = y + 24
	drawText(atlases.sh14, "每秒伤害 DPS 123,456  |  Total DPS 提高 more，降低 less  |  攻击速度 Attack Speed 1.5 次/秒", 24, y, 16, "VAR", 1)
	y = y + 26
	drawText(atlases.sh14, COLORED, 24, y, 16, "VAR", 1)
	y = y + 24
	drawText(atlases.yh14, COLORED, 24, y, 16, "VAR", 1)

	-- Sizes: each row shows CJK next to host Latin at the same nominal height.
	y = y + 30
	setGray(DIM)
	hostDrawString(24, y, left, 14, "VAR", "sizes (CJK taken from the nearest atlas and scaled):")
	y = y + 20
	for _, h in ipairs(SIZES) do
		local atlas, scale = pickAtlas(h)
		local other = atlas == atlases.sh17 and atlases.sh14 or atlases.sh17
		setGray(GRAY)
		hostDrawString(24, y, left, h, "VAR", string.format("Latin %d AaBb 0123", h))
		SetDrawColor(1, 1, 1)
		drawText(atlas, "中文测试 流放之路", 230, y, h, "VAR", scale)
		drawText(other, "缩放对照", 520, y, h, "VAR", 0.86 * h / other.em)
		y = y + h + 8
	end

	-- Alignment: left / centred / right inside a 420px column, checked against rulers.
	y = y + 16
	setGray(DIM)
	hostDrawString(24, y, left, 14, "VAR", "alignment inside a 420px column (left / center / right):")
	y = y + 20
	local colX, colW = 24, 420
	local ay = y
	for _ = 1, 3 do
		setGray(RULER)
		DrawImage(nil, colX, y - 4, colW, 1)
		DrawImage(nil, colX, y - 4, 1, 22)
		DrawImage(nil, colX + colW - 1, y - 4, 1, 22)
		y = y + 24
	end
	local alignText = "左对齐 Centered 居中 Right 右对齐"
	SetDrawColor(1, 1, 1)
	drawText(atlases.sh14, alignText, colX, ay, 16, "VAR", 1)
	drawText(atlases.sh14, alignText, colX + (colW - widthText(atlases.sh14, alignText, 16, "VAR", 1)) / 2, ay + 24, 16, "VAR", 1)
	drawText(atlases.sh14, alignText, colX + colW - widthText(atlases.sh14, alignText, 16, "VAR", 1), ay + 48, 16, "VAR", 1)

	-- Wrapped paragraph.
	setGray(DIM)
	hostDrawString(24, y + 6, left, 14, "VAR", "wrapped at 480px:")
	y = y + 26
	setGray(GRAY)
	for _, line in ipairs(wrapText(atlases.sh14, PARAGRAPH, 16, "VAR", 1, 480)) do
		drawText(atlases.sh14, line, 24, y, 16, "VAR", 1)
		y = y + 20
	end

	-- Dense block: what a fully translated Items/Calcs screen costs per frame.
	local bx, by = 940, 62
	setGray(DIM)
	hostDrawString(bx, by - 24, left, 14, "VAR", "dense block: 40 lines, about 45 CJK glyphs each, one colour switch per 7th line")
	for line = 1, 40 do
		local parts = { }
		for k = 1, 9 do
			parts[k] = WORDS[rnd(#WORDS)]
		end
		local text
		if line % 7 == 0 then
			text = "^x88AAFF" .. table.concat(parts, " ", 1, 4) .. "^7 " .. table.concat(parts, " ", 5, 9)
		else
			text = table.concat(parts, " ", 1, 9)
		end
		setGray(GRAY)
		drawText(line % 2 == 0 and atlases.sh14 or atlases.yh14, text, bx, by + (line - 1) * 20, 16, "VAR", 1)
	end
	SetDrawColor(1, 1, 1)
	return glyphsDrawn - before
end

---------------------------------------------------------------------------
-- Frame driver: screenshot, idle vs. scene frame intervals, micro benchmarks
---------------------------------------------------------------------------
local SHOT_FRAME = 10        -- the screenshot is taken at the end of this frame
local LAST_SCENE_FRAME = 12
-- Optional command-line argument: last idle frame. A long idle stretch (e.g. 70) covers the
-- moment after launch where Windows occasionally stalls, which separates environment hiccups
-- from the cost of drawing.
local IDLE_TO = tonumber((select(2, ...))) or 24
local STRESS_REPS = 5        -- later frames draw the scene this many times per frame
local STRESS_FROM = IDLE_TO + 3
-- Second optional argument: number of stress frames before the benchmarks (default 14).
local STRESS_FRAMES = tonumber((select(3, ...))) or 14
local PERF_START = STRESS_FROM + STRESS_FRAMES

local spike = { }
SetMainObject(spike)

local frame, lastTime = 0, nil
local sceneIntervals, idleIntervals, stressIntervals = { }, { }, { }
local sceneGlyphs = 0

local function stats(t)
	if #t == 0 then
		return "n/a"
	end
	local sum, max = 0, 0
	-- Buckets: around a 60 Hz refresh, then increasingly slow frames.
	local buckets, names = { 0, 0, 0, 0, 0 }, { "<=17", "18-25", "26-40", "41-80", ">80" }
	local raw = { }
	for _, v in ipairs(t) do
		sum = sum + v
		max = math.max(max, v)
		raw[#raw + 1] = v
		local b = v <= 17 and 1 or v <= 25 and 2 or v <= 40 and 3 or v <= 80 and 4 or 5
		buckets[b] = buckets[b] + 1
	end
	local parts = { }
	for i = 1, 5 do
		parts[#parts + 1] = names[i] .. "ms:" .. buckets[i]
	end
	return string.format("avg %.1f ms, max %d ms, n=%d  [%s]", sum / #t, max, #t, table.concat(parts, " "))
end

function spike:OnInit()
	RenderInit("DPI_AWARE")
	SetForeground()
	local ok, err = pcall(function()
		MakeDir(outDir)
		for _, name in ipairs({ "sh14", "sh17", "yh14", "yh17" }) do
			atlases[name] = loadAtlas(name)
		end
	end)
	if not ok then
		logf("init failed: %s", tostring(err))
		writeLog("error.txt")
		Exit()
		return
	end
	local w, h = GetScreenSize()
	local scale = GetScreenScale and GetScreenScale() or 1
	logf("screen %dx%d physical, scale %s => %dx%d virtual", w, h, tostring(scale), math.floor(w / scale), math.floor(h / scale))
	for _, name in ipairs({ "sh14", "sh17", "yh14", "yh17" }) do
		local atlas = atlases[name]
		local iw, ih = atlas.handle:ImageSize()
		logf(
			"atlas %s: %s %dx%d px, %d glyphs, em %d, cell %dx%d, baseline %d | loaded=%s image=%dx%d",
			name, atlas.image, atlas.width, atlas.height, atlas.count, atlas.em, atlas.cellW, atlas.cellH, atlas.baseline,
			tostring(atlas.handle:IsValid()), iw, ih
		)
	end
end

-- Runs f(n) once and returns microseconds per call.
local function bench(label, n, f)
	collectgarbage("collect")
	local t0 = GetTime()
	f(n)
	local t1 = GetTime()
	local us = (t1 - t0) * 1000 / n
	logf("%-50s %6d calls %5d ms   %8.3f us/call", label, n, t1 - t0, us)
	return us
end

local function runPerf(index)
	local atlas = atlases.sh14
	local handle = atlas.handle
	local cw, ch = atlas.cellW, atlas.cellH
	local cjk = table.concat(WORDS, " ", 1, 20)
	local mixed = "每秒伤害 DPS 123,456，攻击速度 Attack Speed 提高 25%，^xFF5050生命^7 +120"
	local us
	if index == 0 then
		bench("DrawImage 9-arg, one atlas glyph", 100000, function(n)
			for _ = 1, n do
				DrawImage(handle, 100, 100, cw, ch, 0.1, 0.1, 0.2, 0.2)
			end
		end)
	elseif index == 1 then
		bench("host DrawString, one ASCII char", 100000, function(n)
			for _ = 1, n do
				hostDrawString(100, 100, "LEFT", 16, "VAR", "A")
			end
		end)
	elseif index == 2 then
		bench("host DrawStringWidth, one ASCII char", 100000, function(n)
			for _ = 1, n do
				hostDrawStringWidth(16, "VAR", "A")
			end
		end)
	elseif index == 3 then
		us = bench("drawText, 40 CJK glyphs, no escapes", 2000, function(n)
			for _ = 1, n do
				drawText(atlas, cjk, 100, 100, 16, "VAR", 1)
			end
		end)
		logf("%-50s %38.3f us", "  => per CJK glyph", us / 40)
	elseif index == 4 then
		us = bench("drawText, mixed 14 CJK + Latin + 2 escapes", 4000, function(n)
			for _ = 1, n do
				drawText(atlas, mixed, 100, 100, 16, "VAR", 1)
			end
		end)
		logf("%-50s %38.3f us", "  => per CJK glyph", us / 14)
	elseif index == 5 then
		us = bench("widthText, 40 CJK glyphs", 20000, function(n)
			for _ = 1, n do
				widthText(atlas, cjk, 16, "VAR", 1)
			end
		end)
		logf("%-50s %38.3f us", "  => per CJK glyph", us / 40)
	elseif index == 6 then
		bench("wrapText, 110-char paragraph to 480px", 20000, function(n)
			for _ = 1, n do
				wrapText(atlas, PARAGRAPH, 16, "VAR", 1, 480)
			end
		end)
	elseif index == 7 then
		bench("SetDrawColor(r,g,b,a)", 100000, function(n)
			for _ = 1, n do
				SetDrawColor(1, 1, 1, 1)
			end
		end)
	elseif index == 8 then
		bench("GetDrawColor()", 100000, function(n)
			for _ = 1, n do
				GetDrawColor()
			end
		end)
	elseif index == 9 then
		-- The whole scene five times in one frame, for timer resolution.
		local before = glyphsDrawn
		us = bench("drawScene x5 (" .. sceneGlyphs .. " CJK glyphs each)", 5, function(n)
			for _ = 1, n do
				drawScene()
			end
		end)
		local perScene = glyphsDrawn - before
		logf("%-50s %38.3f us", "  => per CJK glyph, whole scene", us * 5 / perScene)
		logf("%-50s %38.3f ms", "  => one scene, CPU side", us / 1000)
	else
		logf("")
		logf("frame interval, scene frames : %s", stats(sceneIntervals))
		logf("frame interval, idle frames  : %s", stats(idleIntervals))
		logf("frame interval, %dx scene     : %s", STRESS_REPS, stats(stressIntervals))
		logf("raw scene intervals (ms)      : %s", table.concat(sceneIntervals, " "))
		logf("raw idle intervals (ms)       : %s", table.concat(idleIntervals, " "))
		logf("raw %dx scene intervals (ms)   : %s", STRESS_REPS, table.concat(stressIntervals, " "))
		logf("CJK glyphs drawn per scene    : %d", sceneGlyphs)
		writeLog("result.txt")
		Exit()
	end
end

local function onFrame(f)
	local now = GetTime()
	if lastTime and f > 2 then
		if f > LAST_SCENE_FRAME and f <= IDLE_TO + 2 then
			idleIntervals[#idleIntervals + 1] = now - lastTime
		elseif f > IDLE_TO + 2 then
			stressIntervals[#stressIntervals + 1] = now - lastTime
		else
			sceneIntervals[#sceneIntervals + 1] = now - lastTime
		end
	end
	lastTime = now
	if f >= PERF_START then
		runPerf(f - PERF_START)
		return
	end
	SetDrawColor(0.11, 0.12, 0.14)
	DrawImage(nil, 0, 0, 4000, 4000)
	if f > LAST_SCENE_FRAME and f <= IDLE_TO then
		return
	end
	sceneGlyphs = drawScene()
	if f >= STRESS_FROM then
		for _ = 2, STRESS_REPS do
			drawScene()
		end
	end
	-- Console commands only run at the start of the next frame, and the screenshot is
	-- taken at the end of the frame that runs the command, so ask one frame early.
	if f == SHOT_FRAME - 1 then
		ConExecute("screenshot png")
	end
end

function spike:OnFrame()
	frame = frame + 1
	local ok, err = pcall(onFrame, frame)
	if not ok then
		logf("frame %d failed: %s", frame, tostring(err))
		writeLog("error.txt")
		Exit()
	end
end
