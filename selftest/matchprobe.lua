#@ SimpleGraphic
-- Standalone check of translate() as it is in translate/LaunchZh.lua, run by the stock launcher so
-- that lua-utf8 is in effect: PoB loads it, and it replaces string.match, string.find and the rest.
--   runtime\<launcher>.exe <the absolute path of this file>   (a relative path crashes the launcher)
-- Writes matchprobe.txt next to this file and exits. Every line of the report is one input and what
-- translate() made of it, so a change to the lookup shows its effect at a glance.
local dir = ... and (...):match("^(.*)[/\\][^/\\]+$") or "."
local overlayDir = dir:match("^(.*)[/\\][^/\\]+$") or "."
local out = assert(io.open(dir .. "/matchprobe.txt", "w"))
local function log(fmt, ...)
	out:write(string.format(fmt .. "\n", ...))
	out:flush()
end
local ok, err = pcall(function()
	local file = assert(io.open(overlayDir .. "/LaunchZh.lua", "r"))
	local source = file:read("*a")
	file:close()
	local block = assert(source:match("(local zh = dofile.-)\nlocal hostDrawString"), "translate() not found in LaunchZh.lua")
	local translate = assert(loadstring("local overlayDir, zhDir = ...\n" .. block .. "\nreturn translate"))(overlayDir, overlayDir .. "/build/zh")
	for _, text in ipairs({
		"Items", "^7Main Skill:", "^xFF8080Items ^7and ^9Skills",       -- zh.lua, codes around and inside
		"Ground Slam", "Ground Slam 20/0", "^x8888FFGround Slam ^720/0", -- names from the game's tables
		"Temporalis, Silk Robe", "Ground Slam\nTemporalis, Silk Robe",   -- put together, several lines
		"Main Skill: Both", "^xE05030Strength:",                         -- a caption and a stat label of the side panel
		"^7Average Damage:", "^xFF3030Fire Resistance: ^7-69%",         -- a label on its own, a label with its value
		"Average Damage: 0.2", "http://example.org/a: b",                 -- not labels: left alone
		"^7Player modifiers^7:", "^7Player modifiers:", "^7: x",         -- a row and a section label of the calcs tab
		"Hatred, Determination, Wrath", "No such, text",                 -- a list of skill names, a comma without translations
		"No such text", "  ", "^7", "1/2", "x 1/2/3", "中 1/2",          -- left alone
		-- a line a tooltip indents with a tab and a word coloured inside it; lines PoB fills in
		"\t20% increased ^xB97123Fire ^7Damage taken", "(Grants 30% of Physical Damage as Extra ^xD02090Chaos ^7Damage)",
		"^7Active Skill #1's Main Minion Skill:", "   +15% Quality from Global Modifiers",
		"Glorious Vanity 12345 was successfully added to your build.", "Couldn't move 'a' to 'b' : nope",
		"Tip: Press Ctrl+D in the Items tab to disable the display of stat differences.",
		"Are you sure you want to delete 'Mine' from the shared item set list?",
		-- lines of a breakdown: the reason in grey brackets, the numbers PoB fills in
		"x 1.50 ^8(increased/reduced)", "= ((1.00 + 0.50) x 1.20) ^8((base + extra) x more)",
		"0.1500 ^8(level 82 enemy leech resistance: 15.2%)", "(20 / 10) ^8(Power / per = base)",
		"20% increased", "+10 base", "3 Frenzy Charges", "Enemy Fire Resistance: 30% ^8(from config)",
		"^8(43.2% leech uptime; non-overlapping instances use average roll)", "^8Hit damage is capped at 150 for leech",
	}) do
		log("%q\n  -> %q", text, translate(text))
	end
end)
log(ok and "done" or ("ERROR: " .. tostring(err)))
out:close()
Exit()
