#@ SimpleGraphic
-- Bootstrap for the Simplified Chinese overlay of Path of Building (PoE2).
--
-- The upstream program in ../src is loaded unmodified. This file only prepares the
-- environment so that it runs exactly as if src/Launch.lua had been started directly,
-- and adds what the overlay needs:
--   * Stat descriptions in Simplified Chinese (generated from the game's own files by
--     tools/csd_export.py) are served in place of the English ones.
--   * Text with characters outside ASCII is drawn by font.lua from glyph atlases; the
--     host's bitmap fonts stop at 128 glyphs.
--   * The English strings of PoB's own interface are looked up in zh.lua, pure data.
--
-- The host treats the directory of the script it was given as the program directory, so
-- three things have to be redirected to src/:
--   * SetWorkDir(): the host resets the working directory to that directory before every
--     Lua callback and resolves relative image paths against it; SetWorkDir() replaces it.
--   * GetScriptPath(): PoB builds file names from it.
--   * LoadModule()/PLoadModule(): the host resolves relative names against its own,
--     fixed, script path.
--
-- Launch:  translate\LaunchZh.cmd, which passes the absolute path of this file to runtime\<launcher>.exe
-- (the stock launcher crashes on a relative script path). build/ is not part of the repository: run
-- translate\rebuild.cmd once, it fills build/ from a local game installation. With the argument
-- --selftest the program is started once, screenshotted, checked and closed again; the report is
-- written next to this file in selftest\.

local selfPath = ...
local selfTest = false
for i = 2, select("#", ...) do
	if select(i, ...) == "--selftest" then
		selfTest = true
	end
end

local overlayDir = selfPath:match("^(.*)[/\\][^/\\]+$") or "."
local rootDir = overlayDir:match("^(.*)[/\\][^/\\]+$") or "."
local srcDir = rootDir .. "/src"
local selftestDir = overlayDir .. "/selftest"
local zhDir = overlayDir .. "/build/zh"

SetWorkDir(srcDir)

local hostGetScriptPath = GetScriptPath
function GetScriptPath()
	return srcDir
end

local hostLoadModule, hostPLoadModule = LoadModule, PLoadModule
local STAT_DESCRIPTIONS = "Data/StatDescriptions/"
local function resolveModule(name)
	if name:match("^[%a]:[/\\]") or name:match("^[/\\]") then
		return name
	end
	-- Scopes without a Chinese counterpart fall through to the English file.
	local zh = name:sub(1, #STAT_DESCRIPTIONS) == STAT_DESCRIPTIONS and zhDir .. "/" .. name .. ".lua"
	local file = zh and io.open(zh, "rb")
	if file then
		file:close()
		return zh
	end
	return srcDir .. "/" .. name
end
function LoadModule(name, ...)
	return hostLoadModule(resolveModule(name), ...)
end
function PLoadModule(name, ...)
	return hostPLoadModule(resolveModule(name), ...)
end

-- font.lua draws text with characters outside ASCII from glyph atlases; the host's bitmap fonts
-- stop at 128 glyphs. PoB looks the globals below up on every call, so wrapping them before it
-- loads covers every caller. Numbers pass through to the host like before (dropdown labels can
-- be numbers). The atlases themselves are read in OnInit(), once the renderer runs.
local font = dofile(overlayDir .. "/font.lua")(zhDir .. "/font")

-- zh.lua translates the interface strings PoB hard-codes in English. Text is looked up as a
-- whole, in every one of the three functions below; colour codes (^7, ^xRRGGBB) around it are
-- kept. What came out is remembered per text, since DrawString runs for every label on every
-- frame; the keys are weak, so text that is gone is forgotten.
local zh = dofile(overlayDir .. "/zh.lua")
local seen = setmetatable({ }, { __mode = "k" })
local function translate(text)
	local hit = seen[text]
	if hit then
		return hit
	end
	local plain = text:gsub("%^x%x%x%x%x%x", ""):gsub("%^%d", "")
	if plain == text then
		hit = zh[text] or text
	else
		-- Only codes around the whole text are handled; codes inside it are left alone.
		local s, e = text:find(plain, 1, true)
		hit = zh[plain] and s and (text:sub(1, s - 1) .. zh[plain] .. text:sub(e + 1)) or zh[text] or text
	end
	seen[text] = hit
	return hit
end

local hostDrawString, hostDrawStringWidth = DrawString, DrawStringWidth
function DrawString(x, y, align, h, f, text)
	if type(text) == "string" then
		text = translate(text)
		if font.hasWide(text) then
			return font.draw(text, x, y, align, h, f)
		end
	end
	return hostDrawString(x, y, align, h, f, text)
end
function DrawStringWidth(h, f, text)
	if type(text) == "string" then
		text = translate(text)
		if font.hasWide(text) then
			return font.width(text, h, f)
		end
	end
	return hostDrawStringWidth(h, f, text)
end

dofile(srcDir .. "/Launch.lua")

---------------------------------------------------------------------------
-- Main object: every callback goes to the real launcher object unchanged.
---------------------------------------------------------------------------
local shim = { }
for name, fn in pairs(launch) do
	if type(fn) == "function" then
		shim[name] = function(_, ...)
			return fn(launch, ...)
		end
	end
end
SetMainObject(shim)

local selftest = selfTest and dofile(overlayDir .. "/selftest.lua") or nil

local upstreamOnInit = shim.OnInit

function shim:OnInit()
	upstreamOnInit(self)
	font.load()
	-- Update checks run in a sub-script: a separate Lua state that still sees this
	-- overlay's directory as the program directory. Keep them from starting; in a
	-- repository checkout dev mode already disables them.
	if not launch.devMode then
		launch.updateCheckRunning = true
	end
	-- PoB wraps tooltip lines with main:WrapString, which only breaks at spaces; Chinese has none.
	-- Whole texts are translated before they are broken into lines.
	local upstreamWrapString = main.WrapString
	function main:WrapString(text, height, width)
		if type(text) == "string" then
			text = translate(text)
			if font.hasWide(text) then
				return font.wrap(text, height, "VAR", width)
			end
		end
		return upstreamWrapString(self, text, height, width)
	end
	if selftest then
		selftest.afterInit(selftestDir, srcDir, font, zh)
	end
end

if selfTest then
	local upstreamOnFrame = shim.OnFrame
	local frames = 0
	function shim:OnFrame()
		upstreamOnFrame(self)
		frames = frames + 1
		selftest.onFrame(selftestDir, frames)
	end
end
