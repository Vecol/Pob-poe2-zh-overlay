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
--
-- The host treats the directory of the script it was given as the program directory, so
-- three things have to be redirected to src/:
--   * SetWorkDir(): the host resets the working directory to that directory before every
--     Lua callback and resolves relative image paths against it; SetWorkDir() replaces it.
--   * GetScriptPath(): PoB builds file names from it.
--   * LoadModule()/PLoadModule(): the host resolves relative names against its own,
--     fixed, script path.
--
-- Launch:  runtime\<launcher>.exe translate\LaunchZh.lua
-- build/ is not part of the repository: run translate\rebuild.cmd once, it fills build/ from a
-- local game installation. With the argument --selftest the program is started once,
-- screenshotted, checked and closed again; the report is written next to this file in selftest\.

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
local hostDrawString, hostDrawStringWidth = DrawString, DrawStringWidth
function DrawString(x, y, align, h, f, text)
	if type(text) == "string" and font.hasWide(text) then
		return font.draw(text, x, y, align, h, f)
	end
	return hostDrawString(x, y, align, h, f, text)
end
function DrawStringWidth(h, f, text)
	if type(text) == "string" and font.hasWide(text) then
		return font.width(text, h, f)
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
	local upstreamWrapString = main.WrapString
	function main:WrapString(text, height, width)
		if font.hasWide(text) then
			return font.wrap(text, height, "VAR", width)
		end
		return upstreamWrapString(self, text, height, width)
	end
	if selftest then
		selftest.afterInit(selftestDir, srcDir, font)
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
