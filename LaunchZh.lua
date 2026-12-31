#@ SimpleGraphic
-- Bootstrap for the Simplified Chinese overlay of Path of Building (PoE2).
--
-- The upstream program in pob (a copy of the official portable build; the release lays
-- src's files at the program root) is loaded unmodified. This file only prepares the
-- environment so that it runs exactly as if src/Launch.lua had been started directly,
-- and adds what the overlay needs:
--   * Stat descriptions in Simplified Chinese (generated from the game's own files by
--     tools/csd_export.py) are served in place of the English ones.
--   * Text with characters outside ASCII is drawn by font.lua from glyph atlases; the
--     host's bitmap fonts stop at 128 glyphs.
--   * The English strings of PoB's own interface are looked up in zh.lua, pure data, and what
--     the game names things in zh_names.lua, generated from the game's tables.
--   * The stat lines of the passive tree exist in PoB's tree data in English only; they are paired
--     with Chinese ones worded by PoB's own describeStats() from zh_passives.lua when a tree loads.
--     The tree's search box matches a node's Chinese lines as well as its English ones.
--
-- The host treats the directory of the script it was given as the program directory, so
-- three things have to be redirected to the program directory, pob\ (LaunchZh.lua's own folder
-- is the repository, and PoB builds its file names from what these answers say):
--   * SetWorkDir(): the host resets the working directory to that directory before every
--     Lua callback and resolves relative image paths against it; SetWorkDir() replaces it.
--   * GetScriptPath(): PoB builds file names from it.
--   * LoadModule()/PLoadModule(): the host resolves relative names against its own,
--     fixed, script path.
--
-- Launch:  LaunchZh.cmd, which passes the absolute path of this file to pob\Path of Building-PoE2.exe
-- (the stock launcher crashes on a relative script path). build/ is not part of the repository: run
-- rebuild.cmd once, it fills build/ from a local game installation. With the argument
-- --selftest the program is started once, screenshotted, checked and closed again; the report is
-- written next to this file in selftest\.

local selfPath = ...
local selfTest = false
for i = 2, select("#", ...) do
	if select(i, ...) == "--selftest" then
		selfTest = true
	end
end
-- PoB takes its first argument for the address of a build to import from the web, so it must not
-- get to see this one.
for i = #arg, 1, -1 do
	if arg[i] == "--selftest" then
		table.remove(arg, i)
	end
end

local overlayDir = selfPath:match("^(.*)[/\\][^/\\]+$") or "."
-- The Path of Building release lives in pob\ next to the overlay's files; POB_ZH_APP points
-- elsewhere, or the window's pick is remembered in build/app.txt, which is read the same way.
-- The release flattens src\ onto the program root, so the program directory PoB builds its
-- file names from is pob\ itself.
local pobDir = os.getenv("POB_ZH_APP")
if not pobDir then
    local remembered = io.open(overlayDir .. "/build/app.txt", "r")
    if remembered then
        pobDir = remembered:read("*l")
        remembered:close()
        pobDir = pobDir and pobDir:match("^%s*(.-)%s*$")
        if pobDir == "" then
            pobDir = nil
        end
    end
end
pobDir = pobDir or overlayDir .. "/pob"
local srcDir = pobDir
local selftestDir = overlayDir .. "/selftest"
local zhDir = overlayDir .. "/build/zh"

SetWorkDir(srcDir)

local hostGetScriptPath = GetScriptPath
function GetScriptPath()
	return srcDir
end

local hostLoadModule, hostPLoadModule = LoadModule, PLoadModule
local STAT_DESCRIPTIONS = "Data/StatDescriptions/"
local KEYWORD_POPUPS = "Data/KeywordPopups"
local moduleHooks = { }  -- by module name: what to wrap in a class once its module is loaded (see below)
local englishScopes = false  -- set while the English stat descriptions are wanted instead of the Chinese ones
local function resolveModule(name)
	if englishScopes then
		return srcDir .. "/" .. name
	end
	if name:match("^[%a]:[/\\]") or name:match("^[/\\]") then
		return name
	end
	-- Scopes without a Chinese counterpart fall through to the English file.
	local zh = name:sub(1, #STAT_DESCRIPTIONS) == STAT_DESCRIPTIONS and zhDir .. "/" .. name .. ".lua"
		or name == KEYWORD_POPUPS and zhDir .. "/Data/KeywordPopups.lua"
	local file = zh and io.open(zh, "rb")
	if file then
		file:close()
		return zh
	end
	return srcDir .. "/" .. name
end
function LoadModule(name, ...)
	local hook = moduleHooks[name]
	if not hook then
		return hostLoadModule(resolveModule(name), ...)
	end
	-- PoB's classes are registered under their name by newClass() when their module runs. Every
	-- value the module returned is passed on: PoB's Init dies when one is lost.
	local results = { hostLoadModule(resolveModule(name), ...) }
	hook(common and common.classes and common.classes[name:match("^Classes/(%w+)$") or ""])
	return unpack(results)
end

-- The self-test must find the program as after a fresh start, and leave nothing behind. Settings.xml
-- names the build PoB was on when it last closed; in a repository checkout (launch.devMode) a build
-- that was never saved is kept as Builds/~~temp~~.xml for that. Restored, the build the self-test
-- makes would come back at every run, grown by the item and the gem group it adds, over whatever the
-- user had not saved. So the self-test reads no build from the settings (LoadSettings' ignoreBuild,
-- the way PoB starts without a Settings.xml), puts the settings back as it found them when PoB
-- saves them on closing, and saves no build of its own (buildMode.abortSave, endSelfTest below).
local parkedSettings  -- what Settings.xml held when the self-test started, to be put back on closing
local function startSelfTest(main)
	if not (selfTest and type(main) == "table" and main.LoadSettings) then
		return
	end
	-- Main.lua fixes its user path in OnInit(), before the first LoadSettings(): the settings are
	-- parked then.
	local settings
	local loadSettings = main.LoadSettings
	function main:LoadSettings()
		if not settings then
			settings = self.userPath .. "Settings.xml"
			local file = io.open(settings, "rb")
			if file then
				parkedSettings = file:read("*a")
				file:close()
			end
			local saveSettings = self.SaveSettings
			function self:SaveSettings()
				saveSettings(self)
				local out = parkedSettings and io.open(settings, "wb")
				if out then
					out:write(parkedSettings)
					out:close()
				end
			end
		end
		return loadSettings(self, true)
	end
end
local function endSelfTest()
	local main = launch and launch.main
	local build = main and main.modes and main.modes.BUILD
	if build then
		build.abortSave = true
	end
end
function PLoadModule(name, ...)
	local results = { hostPLoadModule(resolveModule(name), ...) }
	if name == "Modules/Main" then
		-- Main.lua is loaded, its OnInit() not yet run: that reads the settings and opens the build
		-- they name. The module is the second value, behind the error message of a failed load.
		startSelfTest(type(results[1]) == "table" and results[1] or results[2])
	end
	return unpack(results)
end

-- font.lua draws text with characters outside ASCII from glyph atlases; the host's bitmap fonts
-- stop at 128 glyphs. PoB looks the globals below up on every call, so wrapping them before it
-- loads covers every caller. Numbers pass through to the host like before (dropdown labels can
-- be numbers). The atlases themselves are read in OnInit(), once the renderer runs.
local font = dofile(overlayDir .. "/font.lua")(zhDir .. "/font")

-- zh.lua translates the interface strings PoB hard-codes in English; zh_names.lua (generated by
-- tools/build_zh.py from the game's tables) what the game names things: items, skills, passives,
-- classes and its own labels. Text is looked up as a whole in every one of the three functions
-- below; colour codes (^7, ^xRRGGBB) around it are kept. What came out is remembered per text,
-- since DrawString runs for every label on every frame; the keys are weak, so text that is gone
-- is forgotten.
local zh = dofile(overlayDir .. "/zh.lua")
local names = { }
local namesFile = io.open(zhDir .. "/Data/zh_names.lua", "r")
if namesFile then
	namesFile:close()
	names = dofile(zhDir .. "/Data/zh_names.lua")
end
-- The keywords of a tree node are the English words PoB's tree data names for the game's keyword
-- popups; zh_keywords.lua (generated by tools/build_zh.py) holds, by a keyword's id, the words the
-- game's Chinese stat descriptions show for such a word, which are the ones in the node's Chinese lines.
local keywordWords = { }
local keywordsFile = io.open(zhDir .. "/Data/zh_keywords.lua", "r")
if keywordsFile then
	keywordsFile:close()
	keywordWords = dofile(zhDir .. "/Data/zh_keywords.lua")
end
-- The affix drop-downs draw every craftable mod with its numbers as PoB's "#"; zh_hashlines.lua
-- (generated by tools/build_zh.py) holds the game's stat-description lines in that same #-form,
-- English line -> Chinese line.
local hashLines = { }
local hashFile = io.open(zhDir .. "/Data/zh_hashlines.lua", "r")
if hashFile then
	hashFile:close()
	hashLines = dofile(zhDir .. "/Data/zh_hashlines.lua")
end
-- The same lines keyed by their skeleton, each value holding "%1$d"-style markers in the Chinese
-- for the numbers of the line: a tooltip draws real numbers and ranges ("(12-16)% increased Spirit
-- Reservation Efficiency"), and the skeleton key is what is left when those go.
local hashForms = { }
local hashFormsFile = io.open(zhDir .. "/Data/zh_hashforms.lua", "r")
if hashFormsFile then
	hashFormsFile:close()
	hashForms = dofile(zhDir .. "/Data/zh_hashforms.lua")
end
-- The description of a skill, which a gem's tooltip shows under the skill's stats, is English in
-- PoB's data too; zh_descriptions.lua (generated by tools/build_zh.py) holds the game's Chinese
-- for it by the skill's id, and OnInit() puts it in place of PoB's.
local descriptions = { }
local descriptionsFile = io.open(zhDir .. "/Data/zh_descriptions.lua", "r")
if descriptionsFile then
	descriptionsFile:close()
	descriptions = dofile(zhDir .. "/Data/zh_descriptions.lua")
end
-- The flavour texts of uniques, which an item's tooltip shows at the bottom, are PoB's English
-- ones; zh_flavours.lua holds the game's own texts by the flavour's id, each a list of the lines
-- the game words them in (the game sometimes words a flavour afresh instead of translating
-- PoB's, so the English could never key it). The entries' text is replaced while the Data module
-- loads, before the items tab builds its flavour lookup.
local zhFlavours = { }
local zhFlavoursFile = io.open(zhDir .. "/Data/zh_flavours.lua", "r")
if zhFlavoursFile then
	zhFlavoursFile:close()
	zhFlavours = dofile(zhDir .. "/Data/zh_flavours.lua")
end
-- The generated uniques' variant names ("Prefix Crit Chance For Jewel" …), which PoB words by
-- camel-splitting the mod's id, hold no game wording and would be some 190 rotting keys. They map
-- to the mods' own lines (zh_variantnames.lua, generated by tools/build_zh.py), and the normal
-- pipeline words those.
local variantNames = { }
local variantNamesFile = io.open(zhDir .. "/Data/zh_variantnames.lua", "r")
if variantNamesFile then
	variantNamesFile:close()
	variantNames = dofile(zhDir .. "/Data/zh_variantnames.lua")
end
moduleHooks["Modules/Data"] = function()
	if data and data.flavourText then
		for _, entry in pairs(data.flavourText) do
			local zh = type(entry) == "table" and entry.id and zhFlavours[entry.id]
			if zh then
				entry.text = zh
			end
		end
	end
end

-- The stat lines of a passive tree node exist in PoB's data in English only, and have to stay so:
-- PoB parses the node's modifiers from them. But every node and every option it offers names a
-- passive skill by its node id, and zh_passives.lua (generated by tools/build_zh.py) holds the stats
-- of each; the passives of the Timeless Jewels (PoB's LegionPassives.lua) come with their stats.
-- PoB's own describeStats() words them in Chinese, and when a tree is loaded those lines are
-- paired with the English entries of the same passive.
local passives  -- zh_passives.lua, read when the first tree is loaded
local lines = { }  -- English stat entry -> Chinese one; "" for the second half of a cut sentence
local trees = setmetatable({ }, { __mode = "k" })
local function pairLines(english, chinese)
	-- A description the game breaks into lines is one entry per line in PoB's data: the Chinese is
	-- cut at its line breaks the same way.
	local pieces = { }
	for _, line in ipairs(chinese) do
		for piece in line:gmatch("[^\n]+") do
			pieces[#pieces + 1] = piece
		end
	end
	local entries = { }
	for _, line in ipairs(english) do
		-- "Grants Skill: <name>" is no stat description; the tables word that label and the name.
		if not line:match("^Grants Skill: ") then
			entries[#entries + 1] = line
		end
	end
	local starts = { }  -- the entry each description starts with
	for i, line in ipairs(entries) do
		-- Where the game's English data cuts a sentence in two entries and its Chinese is one
		-- line, the second entry starts in lower case; it gets "" and the tooltip leaves it out.
		if #entries == #pieces or i == 1 or not line:match("^[a-z]") then
			starts[#starts + 1] = i
		end
	end
	if #starts == #pieces then
		for k, first in ipairs(starts) do
			for i = first, starts[k + 1] and starts[k + 1] - 1 or #entries do
				lines[entries[i]] = lines[entries[i]] or (i == first and pieces[k] or "")
			end
		end
	end
end
local function describePassive(id, english)
	local stats = id and passives[id]
	if not stats or not english then
		return
	end
	local values = { }
	for i = 1, #stats, 2 do
		values[stats[i]] = stats[i + 1]
	end
	pairLines(english, data.describeStats(values, "passive_skill_stat_descriptions"))
end
local function translateTree(tree)
	if trees[tree] then
		return
	end
	passives = passives or dofile(zhDir .. "/Data/zh_passives.lua")
	for _, node in pairs(tree.nodes) do
		describePassive(node.id, node.stats)
		-- An option of an attribute node is a passive skill of its own ("+5 to Strength"). PoB
		-- gives such an option its node's id when it loads the tree, so the table says by the
		-- option's name which skill it is; any other option keeps the id it has.
		local skills = passives.options[node.id]
		for _, option in pairs(node.options or { }) do
			describePassive(skills and skills[option.name] or (option.id ~= node.id and option.id), option.stats)
		end
	end
	-- The passives a Timeless Jewel adds to or puts in place of a node hold their stats with a
	-- range each; describeStats() writes into the values it is given, so it gets copies.
	for _, list in pairs(tree.legion or { }) do
		if type(list) == "table" then
			for _, entry in pairs(list) do
				local values = { }
				for stat, range in pairs(entry.stats or { }) do
					values[stat] = { min = range.min, max = range.max }
				end
				pairLines(entry.sd or { }, data.describeStats(values, "passive_skill_stat_descriptions"))
			end
		end
	end
	trees[tree] = true
end

-- An item's modifier lines are English text in PoB, which keeps nothing else of the mods behind
-- them. The game words a mod from its stats, and zh_mods.lua (generated by tools/build_zh.py) holds
-- the stats of every mod an item can have, in groups of the same stats with the widest range each.
-- For every group, at each end of that range, PoB's describeStats() words the stats in English and
-- in Chinese, once with those values and once with values further off, so that the numbers standing
-- for a stat tell apart from the numbers in the text and from each other: the English text becomes
-- a pattern that captures the numbers of a line, the Chinese one the text they go into. A line
-- that none of the patterns matches as a whole stays English.
local m_abs, m_log = math.abs, math.log
local NUMBER = "%d+%.?%d*"
local modLines = { }  -- the lines of a mod that show no number: English -> Chinese
local patterns = { }  -- an English line with its numbers replaced by "#", in lower case -> templates
local templates = false  -- built once, in OnInit(); stays false when that failed
local templateTime = 0  -- how long that took, and why it failed, for the self-test
local templateError
local englishDescriber  -- Modules/StatDescriber a second time, which gets the English descriptions
local function describe(values, english)
	englishDescriber = englishDescriber or hostLoadModule(srcDir .. "/Modules/StatDescriber")
	englishScopes = english
	local described = (english and englishDescriber or data.describeStats)(values, "stat_descriptions")
	englishScopes = false
	local out = { }  -- a description the game breaks into lines comes with line breaks in it
	for _, line in ipairs(described) do
		for piece in line:gmatch("[^\n]+") do
			out[#out + 1] = piece
		end
	end
	return out
end
local function numbers(line)
	local out = { }
	for first, token, last in line:gmatch("()(" .. NUMBER .. ")()") do
		out[#out + 1] = { first = first, last = last - 1, text = token }
	end
	return out
end
local function skeleton(line)
	-- a value PoB shows as a range, "(10-20)", counts as its first number
	return (line:lower():gsub("%(([%+%-]?%d+%.?%d*)%s*%-[%+%-]?%d+%.?%d*%)", "%1"):gsub("[%+%-]?" .. NUMBER, "#"))
end
-- The stat a number belongs to: its ratio between the two runs comes nearest to that stat's.
local function statOf(a, b, values, moved)
	if b == 0 or a / b <= 0 then
		return
	end
	local best, bestDistance
	for i, v in ipairs(values) do
		local w = moved[i]
		if w ~= 0 and v ~= 0 and w ~= v then
			local distance = m_abs(m_log(a / b) - m_log(v / w))
			if not bestDistance or distance < bestDistance then
				best, bestDistance = i, distance
			end
		end
	end
	return bestDistance and bestDistance < 0.03 and best or nil
end
-- The numbers of a line that moved with the stats between the two runs, and which stat each is.
local function changed(line, other, values, moved)
	local here, there = numbers(line), numbers(other)
	if #here ~= #there then
		return
	end
	local out = { }
	for j, token in ipairs(here) do
		if token.text ~= there[j].text then
			local stat = statOf(tonumber(token.text), tonumber(there[j].text), values, moved)
			if not stat then
				return
			end
			out[#out + 1] = { first = token.first, last = token.last, stat = stat }
		end
	end
	return out
end
local function signBefore(line, first)
	-- the sign in front of a number is part of it ("+101 to Strength")
	return first > 1 and line:sub(first - 1, first - 1):match("[%+%-]") and first - 1 or first
end
local function addTemplate(english, placesE, chinese, placesC, values)
	local pattern, capture, built = "^", { }, { }
	local pos = 1
	for _, p in ipairs(placesE) do
		local first = signBefore(english, p.first)
		built[#built + 1] = english:sub(pos, first - 1):gsub("(%W)", "%%%1")
		capture[#capture + 1] = p.stat
		-- a number, or the range a unique item's line shows it in ("(10-20)")
		built[#built + 1] = "(%(*[%+%-]?" .. NUMBER .. "[%d%.%-]*%)*)"
		pos = p.last + 1
	end
	built[#built + 1] = english:sub(pos):gsub("(%W)", "%%%1")
	built[#built + 1] = "$"
	pattern = table.concat(built)
	local shown = { }  -- stat -> number of its capture
	for n, stat in ipairs(capture) do
		shown[stat] = n
	end
	local pieces, pos = { }, 1
	for _, p in ipairs(placesC) do
		if not shown[p.stat] then
			return  -- the Chinese shows a number the English text has no place for
		end
		local first = signBefore(chinese, p.first)  -- the capture brings its own sign
		pieces[#pieces + 1] = chinese:sub(pos, first - 1)
		pieces[#pieces + 1] = p.stat
		pos = p.last + 1
	end
	pieces[#pieces + 1] = chinese:sub(pos)
	if #capture == 0 then
		modLines[english] = modLines[english] or chinese
		return
	end
	local key = skeleton(english)
	local list = patterns[key] or { }
	patterns[key] = list
	list[#list + 1] = { pattern = pattern, capture = capture, pieces = pieces, values = values }
end
local function buildTemplates()
	for _, mod in ipairs(dofile(zhDir .. "/Data/zh_mods.lua")) do
		local low, high = { }, { }
		for i = 2, #mod, 3 do
			low[#low + 1], high[#high + 1] = mod[i], mod[i + 1]
		end
		local ends, same = { low }, true
		for i, v in ipairs(low) do
			same = same and high[i] == v
		end
		if not same then
			ends[2] = high
		end
		for _, values in ipairs(ends) do
			-- the second run moves every stat by its own factor, so their ratios differ
			local moved, stats, statsMoved = { }, { }, { }
			for i = 1, #low do
				moved[i] = values[i] == 0 and i or values[i] * (1 + i)
			end
			for i = 1, #mod, 3 do
				stats[mod[i]], statsMoved[mod[i]] = values[(i + 2) / 3], moved[(i + 2) / 3]
			end
			local english, englishMoved = describe(stats, true), describe(statsMoved, true)
			local chinese, chineseMoved = describe(stats, false), describe(statsMoved, false)
			if #english == #chinese and #english == #englishMoved and #chinese == #chineseMoved then
				for k = 1, #english do
					local placesE = changed(english[k], englishMoved[k], values, moved)
					local placesC = placesE and changed(chinese[k], chineseMoved[k], values, moved)
					if placesE and placesC then
						addTemplate(english[k], placesE, chinese[k], placesC, values)
					end
				end
			end
		end
	end
end
local function modLine(text)
	local list = patterns[skeleton(text)]
	if not list then
		return
	end
	local best, bestDistance
	for _, t in ipairs(list) do
		local found = { text:match(t.pattern) }
		if found[1] then
			-- several mods word a line the same way with different ranges: the one whose values
			-- come nearest to the numbers of the line has the wording that fits them
			local args, distance = { }, 0
			for n, stat in ipairs(t.capture) do
				args[stat] = found[n]
				distance = distance + (m_log(1 + (tonumber(found[n]:match("[%d%.]+")) or 0)) - m_log(1 + m_abs(t.values[stat]))) ^ 2
			end
			if not bestDistance or distance < bestDistance then
				local out = { }
				for k, piece in ipairs(t.pieces) do
					out[k] = type(piece) == "number" and args[piece] or piece
				end
				best, bestDistance = table.concat(out), distance
			end
		end
	end
	return best
end

local namesUpper  -- the game's names again, keyed in capitals: an imported item can word a name in
                  -- capitals ("Grants Skill: Level 20 HEART OF ICE") where the tables key it "Heart of Ice"
local function lookup(text)
	local hit = zh[text] or names[text] or lines[text] or modLines[text]
	if hit or not names or not text:find("%a") then
		return hit
	end
	-- the exact spelling missed, and the text has letters: once, key every game name by its
	-- capitals, and a name worded in any capitalization still finds its tables
	if not namesUpper then
		namesUpper = { }
		for key, value in pairs(names) do
			namesUpper[key:upper()] = value
		end
	end
	return namesUpper[text]
end
-- zh.lua also holds the texts PoB puts a name or a number into, with a "%d" or a "%s" where it
-- goes: "Are you sure you want to delete '%s'?". Such a text is matched as a whole against them,
-- the keys with the most words of their own first; what stood in for a %d (a number) or a %s (a
-- name) is looked up too, as a piece of text on its own, so that a list PoB joined with commas is
-- looked up piece by piece ("… to reach 100 maximum Energy, 30% chance …, 20% chance …").
local part  -- defined below, after single()
local forms = { }
for key, value in pairs(zh) do
	local pattern, words, pos = { "^" }, 0, 1
	while true do
		local s, e = key:find("%%[ds]", pos)
		local literal = key:sub(pos, s and s - 1 or -1)
		pattern[#pattern + 1] = literal:gsub("(%W)", "%%%1")
		words = words + #literal
		if not s then
			break
		end
		pattern[#pattern + 1] = key:sub(s, e) == "%d" and "([%+%-]?%d[%d,]*%.?%d*%%?)" or "([^:]-)"  -- a number, or a name
		pos = e + 1
	end
	pattern[#pattern + 1] = "$"
	if #pattern > 3 then
		forms[#forms + 1] = { pattern = table.concat(pattern), value = value, words = words }
	end
end
table.sort(forms, function(a, b)
	return a.words > b.words
end)
local function formed(text)
	text = text:match("^%s*(.-)%s*$")
	for _, form in ipairs(forms) do
		local captured = { text:match(form.pattern) }
		if captured[1] then
			local n, inTurn = 0, 0  -- the capture a %2$s names, and the next one for a plain %s
			return (form.value:gsub("%%(%d*)$?[ds]", function(digits)
				if digits ~= "" then
					n = tonumber(digits)
				else
					inTurn, n = inTurn + 1, inTurn + 1
				end
			local one = captured[n] or ""
			return lookup(one:match("^%s*(.-)%s*$")) or part(one) or modLine(one) or one
			end))
		end
	end
end
-- A text's own words, and the whitespace and colour codes around them: (words, before, behind).
local function around(text)
	local lead, tail = "", ""
	while true do
		local code = text:match("^%^x%x%x%x%x%x%x") or text:match("^%^%d") or text:match("^%s")
		if not code then
			break
		end
		lead, text = lead .. code, text:sub(#code + 1)
	end
	while true do
		local code = text:match("%^x%x%x%x%x%x%x$") or text:match("%^%d$") or text:match("%s$")
		if not code then
			break
		end
		tail, text = code .. tail, text:sub(1, #text - #code)
	end
	return text, lead, tail
end
local seen = setmetatable({ }, { __mode = "k" })

-- The notes a breakdown table makes of a modifier's tags (CalcBreakdownControl.lua): a multiplier
-- ("per 5 Frenzy Charge"), a value per point of a stat ("+2 per 10 Str"), a share of a stat ("25% of
-- Life"), a threshold ("If Devotion >= 150") and a negation ("Not Low Life"). Every name has to be in
-- the tables; one that is not leaves the note in English, as a name PoB puts an actor in front of
-- does when that actor is not. How a name is counted is the tables' too ("per Level" is 每级).
local function noteName(text)
	local hit = lookup(text)
	if hit then
		return hit
	end
	local actor, name = text:match("^(%a+) (.+)$")
	actor, name = actor and lookup(actor), name and lookup(name)
	if actor and name then
		return actor .. name
	end
	-- a stat of one slot: "Armour On Weapon 2" is the armour of weapon 2
	local stat, slot = text:match("^(.+) On (.-)$")
	local where = slot and slot:match("^Weapon (%d+)$")
	where = where and "武器 " .. where or slot and lookup(slot)
	stat = stat and lookup(stat)
	return stat and where and where .. (where:match("%d$") and " " or "") .. "的" .. stat or nil
end
-- The value PoB puts in front of a note: a number with its sign and per cent ("+2", "5%"), or the
-- base of the modifier and the value behind it ("+1 + 2", "10% + 5"). A Lua pattern has no optional
-- group, so they are two.
local A_VALUE = "^[%+%-]?%d[%d.,]*%%?$"
local A_BASE_VALUE = "^[%+%-]?%d[%d.,]*%%? %+ %d[%d.,]*%%?$"
local function note(core)
	if core:find(", ", 1, true) then
		return nil  -- notes come one by one; this is a list of them
	end
	local head, each, name = core:match("^(.-) ?per (%d*)(.*)$")
	local hit
	if head == "" or head and (head:match(A_VALUE) or head:match(A_BASE_VALUE)) then
		name = name and name:match("^%s*(.-)%s*$")
		hit = name and noteName(name)
		if name and each ~= "" and not hit then
			local whole = lookup(each .. " " .. name)  -- "per 200 Mana Spent Recently": the number belongs to the name
			if whole then
				each, hit = "", whole
			end
		end
		if hit then
			local every = lookup("per " .. (each == "" and "" or each .. " ") .. name)
				or each == "" and "每个" .. hit or each == "1" and "每点" .. hit or "每 " .. each .. " " .. hit
			local base, value = head:match("^(.*) %+ (.+)$")
			if head == "" then
				return every
			elseif base then
				return "基础值 " .. base .. "，" .. every .. " " .. value
			end
			return every .. " " .. head
		end
	end
	local share, of = core:match("^(.-)%% of (.+)$")
	hit = of and (share:match(A_VALUE) or share:match(A_BASE_VALUE)) and noteName(of:match("^%s*(.-)%s*$"))
	if hit then
		return hit .. "的 " .. share .. "%"
	end
	local left, op, right = core:match("^If (.+) ([<>]=) (.+)$")
	if left then
		local newLeft = noteName(left)
		local newRight
		if tonumber(right) then
			newRight = right
		else
			local percent, other = right:match("^(%d+)%% (.+)$")
			newRight = percent and lookup(other) and percent .. "% " .. lookup(other) or noteName(right)
		end
		if newLeft and newRight then
			return "若" .. newLeft .. (op == ">=" and " ≥ " or " ≤ ") .. newRight
		end
	end
	local inner = core:match("^Not (.+)$")
	hit = inner and noteName(inner)
	return hit and "非" .. hit or nil
end

-- The name of a magic or a rare item, which PoB keeps as the game words it in English: an affix
-- before the base and one after it, each a name of the game's tables ("Dense Grand Life Flask of
-- the Chemist", "Hypnotic Silk Robe", "Scholar's Platinum Kris of Joy"). The game's Chinese puts
-- the affixes before the base (浓稠的药学之优质生命药剂); a part the tables lack leaves it English.
local basesByWord  -- the first word of an item base's name -> the names of the bases so beginning
local function magic(text)
	if not basesByWord then
		local itemBases = data and data.itemBases
		if not itemBases then
			return nil  -- PoB's data is not loaded yet
		end
		basesByWord = { }
		for _, base in pairs(itemBases) do
			local first = type(base) == "table" and type(base.name) == "string" and base.name:match("^[^ ]+") or nil
			if first then
				basesByWord[first] = basesByWord[first] or { }
				table.insert(basesByWord[first], base.name)
			end
		end
	end
	local pos = 1
	while true do
		local s, word = text:match("()([^ ]+)", pos)
		if not s then
			return nil
		end
		pos = s + #word + 1
		for _, base in ipairs(basesByWord[word] or { }) do
			local after = s + #base
			if (s == 1 or text:sub(s - 1, s - 1) == " ") and (after > #text or text:sub(after, after) == " ") and text:sub(s, after - 1) == base then
				local zhBase = lookup(base)
				local front = s > 1 and text:sub(1, s - 2) or ""
				local back = after <= #text and text:sub(after + 1) or ""
				local zhFront = front == "" and "" or lookup(front)
				local zhBack = back == "" and "" or lookup(back)
				if zhBase and zhFront and zhBack and (zhFront ~= "" or zhBack ~= "") then
					return zhFront .. zhBack .. zhBase
				end
			end
		end
	end
end

-- The skeleton of a line for zh_hashforms.lua: like skeleton(), but a number keeps its commas and
-- a "+" or "-" that leans on the "#" of a key is dropped, so "Adds +# to # Fire Damage" (the
-- drop-downs' wording) and "Adds (4-8) to (76-112) Fire Damage" (a tooltip's) word one key.
local hashSkeletons
local function hashSkeletonOf(text)
	return (text:lower():gsub("%(([%+%-]?%d+%.?%d*)%s*%-[%+%-]?%d+%.?%d*%)", "%1"):gsub("[%+%-]?%d[%d,]*%.?%d*", "#"):gsub("[%+%-]#", "#"))
end
-- A line of a tooltip worded from the game's stat descriptions through its skeleton; the numbers
-- it draws go back into the places the Chinese wording keeps for them.
local function hashLine(core)
	if not hashSkeletons then
		hashSkeletons = { }
		for key, value in pairs(hashForms) do
			hashSkeletons[hashSkeletonOf(key)] = value
		end
	end
	local value = hashSkeletons[hashSkeletonOf(core)]
	if not value then
		return
	end
	-- the numbers of the line, in the order they stand in it: a "(10-20)" range is one of them,
	-- and the "+" or "-" before it stays in the line's text
	local tokens = { }
	local scan, s = core:lower(), 1
	while s <= #scan do
		local fs, fe = scan:find("%(([%+%-]?%d+%.?%d*)%s*%-[%+%-]?%d+%.?%d*%)", s)
		local ns, ne = scan:find("[%+%-]?%d[%d,]*%.?%d*", s)
		if fs and (not ns or fs <= ns) then
			tokens[#tokens + 1] = { text = scan:sub(fs, fe), start = fs }
			s = fe + 1
		elseif ns then
			tokens[#tokens + 1] = { text = scan:sub(ns, ne), start = ns }
			s = ne + 1
		else
			break
		end
	end
	-- the markers "%1$d" and "%2$+d" of the wording, each the number of the line it names; a
	-- number the wording has no place for, or a place with no number, leaves the line alone.
	-- A line with no numbers at all is a label PoB words with its numbers already "#": each "#"
	-- takes a marker's place, and the sign before it is still there to be taken ("+# to Accuracy
	-- Rating" words the game's "{0:+d} 命中值" as "+# 命中值").
	if not tokens[1] then
		local pos = 1
		while true do
			local hs, he = scan:find("#", pos)
			if not hs then
				break
			end
			tokens[#tokens + 1] = { text = "#", start = hs }
			pos = he + 1
		end
	end
	local out, mpos = { }, 1
	while true do
		local ms, me, idx, plus = value:find("%%(%d+)$(%+?)d", mpos)
		if not ms then
			break
		end
		local token = tokens[tonumber(idx)]
		if not token then
			return
		end
		table.insert(out, value:sub(mpos, ms - 1))
		local text = token.text
		if plus == "+" and text:sub(1, 1) ~= "+" and text:sub(1, 1) ~= "-" then
			local sign = scan:sub(token.start - 1, token.start - 1)
			if sign == "+" or sign == "-" then
				text = sign .. text
			end
		end
		-- a sign the Chinese wording carries itself is not doubled ("+#% 火焰抗性" keeps its own)
		local back = out[#out]:sub(-1)
		if (back == "+" or back == "-") and text:sub(1, 1) == back then
			text = text:sub(2)
		end
		table.insert(out, text)
		mpos = me + 1
	end
	table.insert(out, value:sub(mpos))
	return table.concat(out)
end

-- The classes an item base can have, for the type line PoB composes from a flavour's origin and
-- the item's class ("Kalguuran Crest Shield"); built once from the bases, like magic()'s table.
local itemClasses
local function classOf(text)
	if not itemClasses then
		itemClasses = { }
		if data and data.itemBases then
			for _, base in pairs(data.itemBases) do
				if type(base) == "table" and type(base.type) == "string" then
					itemClasses[base.type] = true
				end
			end
		end
	end
	return itemClasses[text]
end

-- Text PoB puts together from parts it draws as one string, each looked up on its own:
-- "Ground Slam 20/0" (a gem with its level and quality), "Main Skill: Both" (a label, which zh.lua
-- holds ending in its colon, and what follows it, which the tables may know too) and "Average
-- Damage:" (a label on its own).
local function single(core)
	local hit = lookup(core) or hashLines[core] or hashLine(core)
	if not hit then
		-- a generated unique's variant name: its mod's own line words it
		local line = variantNames[core]
		if line then
			hit = single(line)
		end
	end
	if hit then
		if core:sub(-1) == ":" then
			-- a label the game words with a narrow colon and a space behind it ("Armour:" = "护甲: ") reads
			-- with the wide one the rest of the interface uses, and the space behind it is not wanted
			hit = hit:gsub(":%s*$", "：")
		end
		return hit
	end
	local name, level, quality = core:match("^(.-) (%d+)/(%d+)$")
	name = name and lookup(name)
	if name then
		return name .. " " .. level .. "/" .. quality
	end
	-- a granted skill PoB words with its level ("Grants Skill: Level 20 Heart of Ice" — the value
	-- comes back through part()): the game words it 等级 first and the name after it
	local skillLevel, skill = core:match("^Level (%d+) (.+)$")
	local newSkill = skill and lookup(skill)
	if newSkill then
		return "等级 " .. skillLevel .. " " .. newSkill
	end
	local label, value = core:match("^(.-): (.+)$")
	local newLabel = label and (lookup(label .. ":") or lookup(label))
	if newLabel then
		-- The label comes with its colon or without; a narrow one the game's tables put behind it
		-- ("Price: ") becomes the wide one, a missing one is added. What follows it is translated
		-- when the tables have it ("Grants Skill: Demon Form"), or a key with a number fits it
		-- ("Requires: Level 45"), or it is put together the way the notes of a modifier are.
		newLabel = newLabel:gsub(":%s*$", "：")
		return newLabel .. (newLabel:sub(-3) == "：" and "" or "：") .. (lookup(value) or part(value) or value)
	end
	local bare = core:match("^(.-):$")  -- a label on its own, PoB draws the value next to it
	local newBare = bare and lookup(bare)
	if newBare then
		return newBare .. "："
	end
	local words = formed(core)  -- a piece with a name or a number in it ("[+5 (+2.5%) per point]")
	if words then
		return words
	end
	-- The reason a line of a breakdown puts in brackets ("x 1.50 ^8(increased/reduced)"): the tables
	-- hold it without them, with what PoB puts into it as %d or %s ("level 82 enemy leech resistance: 15%").
	-- PoB sometimes leaves the bracket unclosed ("^8(overridden from the Configuration tab"), or closes
	-- an inner one only ("(total time of the recoup (survival time + 4 seconds)"); the Chinese gets both.
	local inner = core:match("^%((.+)$")
	if inner then
		local closed = inner:sub(-1) == ")"
		inner = closed and inner:sub(1, -2) or inner
		words = lookup(inner) or formed(inner) or modLine(inner)
		local opens, closes = select(2, inner:gsub("%(", "")), select(2, inner:gsub("%)", ""))
		if not words and closed and opens > closes then
			inner = inner .. ")"
			words = lookup(inner) or formed(inner) or modLine(inner)
		end
		if words then
			return "（" .. words .. "）"
		end
	end
	-- The pale court's checklist ("1: 4% increased Skill Speed"): the numbering stays and the
	-- line words itself.
	local listNo, listLine = core:match("^(%d+): (.+)$")
	if listLine then
		local words = hashLines[listLine] or hashLine(listLine) or modLine(listLine) or formed(listLine) or lookup(listLine)
		if words then
			return listNo .. "：" .. words
		end
	end
	-- A piece wholly in square brackets holds a mod line (the essence list's labels: "精华名
	-- ^8[(15-18)% Increased Rarity of Items found] (Suffix)"), alone or with the affix type
	-- behind; each part words itself, and the type must be in the tables.
	local square, listType = core:match("^%[(.+)%] %((%a+)%)$")
	if not square then
		square = core:match("^%[(.+)%]$")
	end
	if square then
		local words = hashLine(square) or lookup(square) or formed(square) or modLine(square)
		local newType = listType and lookup(listType)
		if words and (not listType or newType) then
			return "[" .. words .. "]" .. (newType and " （" .. newType .. "）" or "")
		end
	end
	-- A number in front of the name of what it counts, as the tooltips word it: the difference a
	-- change makes ("+10 Strength", always signed) becomes 力量 +10, a quantity ("30 Spirit") 30 精魂.
	-- What stands in brackets or a full stop behind the name stays behind it.
	local number, name = core:match("^([%+%-]?%d[%d,]*%.?%d*%%?) (.-)%.?$")
	local newName = name and lookup(name)
	local behind
	if name and not newName then
		local label
		label, behind = name:match("^(.-) (%b())$")
		newName = label and lookup(label)
	end
	if newName then
		behind = behind and " " .. (lookup(behind) or behind) or ""
		if core:sub(-1) == "." then
			behind = behind .. "。"
		end
		if number:find("[%+%-]") then
			return newName .. " " .. number .. behind
		end
		return number .. " " .. newName .. behind
	end
	-- The compare tab marks what only one of two builds has: "+ " or "- " before a gem's name, "+ ",
	-- "> " or "< " before an item's modifier line ("^x33FF77+ +10 to Strength"). The mark stays, and
	-- what follows it is translated as a line of its own.
	local mark, rest = core:match("^([%+%-%<>] )(.+)$")
	if mark then
		local marked = single(rest) or modLine(rest)
		if marked and marked ~= rest then
			return mark .. marked
		end
	end
	-- A skill's name with what PoB puts behind it in brackets, the slot the skill comes from
	-- ("Mace Strike (Weapon 1)"), and a base's name with its distinguishing implicit behind it
	-- ("Shrouded Mail (+(20-25)% to Cold Resistance)" — the context may itself hold parens): the
	-- name from the tables, the bracketed part as a line of its own.
	local skill, context = core:match("^(.-) %((.*)%)$")
	local newSkill = skill and lookup(skill)
	local newContext = context and (lookup(context) or formed(context) or modLine(context) or single(context))
	if newSkill and newContext then
		return newSkill .. "（" .. newContext .. "）"
	end
	-- The anoint popup names the node it acts on ("Anoint <node>", "Remove <node>"), the
	-- enchantment an anointed amulet carries is "Allocates <node>", the game's 配置 <node>, and a
	-- crafted mod the tables know words itself "Grants <name>" (获得低阶冰川亲和). The name must be
	-- one the tables know, so sentences that merely begin with these words are left alone
	-- ("Remove a random Ailment when you start Sprinting").
	local verb, name
	for _, word in ipairs({ "Anoint", "Remove", "Allocates", "Grants" }) do
		name = core:match("^" .. word .. " (.+)$")
		verb = name and word
		if verb then
			break
		end
	end
	local newName = verb and lookup(name)
	local newVerb = newName and lookup(verb)
	if newVerb then
		return newVerb .. (verb == "Allocates" and " " or "") .. newName
	end
	-- An item's granted skill with the level range its variants span ("Level (1-20) Cast on
	-- Elemental Ailment"): the skill's name from the tables, the range in a bracket behind it.
	local range, granted = core:match("^Level %((%d+%-%d+)%) (.+)$")
	local grantedName = granted and lookup(granted)
	if grantedName then
		return grantedName .. "（" .. range .. " 级）"
	end
	-- A jewel's gem-level mod ("+(1-3) to Level of all Arc Skills"): the game words it
	-- 所有<skill>技能等级 +(1-3)，and the skill's name is a word of the tables. The game words one
	-- family with the colon of a prefix still in it ("all Soul Crystal:  Skills", two spaces).
	local gemSign, gemRange, gemSkill = core:match("^([%+%-]?)%((%d+%-%d+)%) to Level of all (.+) Skills$")
	local gemName = gemSkill and lookup(gemSkill)
	if gemName then
		return "所有" .. gemName .. "技能等级 " .. gemSign .. "(" .. gemRange .. ")"
	end
	-- From Nothing's line: the keystone whose radius it frees ("Passives in radius of Ancestral
	-- Bond can be Allocated without being connected to your tree"), worded after the game's own
	-- disconnected-passives rows (无需与天赋树相连即可配置).
	local freeName = core:match("^Passives in radius of (.+) can be Allocated without being connected to your tree$")
	local freeZh = freeName and lookup(freeName)
	if freeZh then
		return freeZh .. "范围内的天赋，无需与天赋树相连即可配置"
	end
	-- The second line of the "remove % of maximum Life from a nearby Minion" mod, which PoB keeps
	-- as a line of its own ("Minion to deal (40-60)% more Damage"); the game words it 总增.
	local minionRange = core:match("^Minion to deal %((%d+%-%d+)%)%% more Damage$")
	if minionRange then
		return "使召唤生物造成的伤害总增 " .. minionRange .. "%"
	end
	-- The first line of the exploding-minions mod ("Minions explode on death, dealing (8-12)% of
	-- their maximum"), whose second line ("life as Physical Damage…") is keyed in zh.lua.
	local burstRange = core:match("^Minions explode on death, dealing %((%d+%-%d+)%)%% of their maximum$")
	if burstRange then
		return "召唤生物死亡时爆炸，造成其生命上限 " .. burstRange .. "%"
	end
	-- A hybrid affix's label joins its two lines with a slash ("#% increased Physical
	-- Damage/+# to Accuracy Rating"): each line words itself, and the slash stays. Both halves
	-- must translate, so a text that merely holds a slash is left alone.
	local slash = core:find("/", 1, true)
	if slash then
		local newL = single(core:sub(1, slash - 1))
		local newR = single(core:sub(slash + 1))
		if newL and newR then
			return newL .. "/" .. newR
		end
	end
	-- The item type line PoB composes from a flavour's origin and the item's class ("Kalguuran
	-- Crest Shield" = 卡古兰纹章盾): the class is one of the bases', the origin word is in the
	-- tables, and both halves translating is what keeps sentences out.
	local origin, class = core:match("^(%a+) (.+)$")
	if origin and class and classOf(class) then
		local newOrigin, newClass = lookup(origin), lookup(class)
		if newOrigin and newClass then
			return newOrigin .. newClass
		end
	end
	return magic(core) or note(core)  -- the name of a magic item; the note of a modifier's tag ("per 10 Str", "25% of Life", "If Devotion >= 150")
end

part = function(text)
	local first, last = 1, #text
	while first <= last and text:sub(first, first):find("%s") do
		first = first + 1
	end
	while last >= first and text:sub(last, last):find("%s") do
		last = last - 1
	end
	if first > last then
		return nil
	end
	local head, core, tail = text:sub(1, first - 1), text:sub(first, last), text:sub(last + 1)
	local hit = single(core)
	if hit then
		if hit:sub(-3) == "：" then
			tail = tail:gsub("^ ", "")  -- the space PoB puts behind a label's colon is not wanted behind the wide one
		end
		return head .. hit .. tail
	end
	-- Pieces joined with commas or with " / ": a unique item's "title, base", the lists of skill names
	-- the calcs tab shows ("Hatred, Determination"), the skill types of a modifier ("Melee / Ranged
	-- Attack"). Each piece is looked up on its own; the comma becomes the wide one between two pieces
	-- that were both translated. A " / " is only taken apart when every piece but a bare number is
	-- translated: "Guardian / Pinnacle Boss adds the following modifiers:" is a sentence.
	for _, sep in ipairs({ ", ", " / " }) do
		local s = core:find(sep, 1, true)
		if s then
			local out, pos, any, all, before = { }, 1, false, true, nil
			while true do
				local piece = core:sub(pos, s and s - 1 or -1)
				local one = single(piece) or piece
				if #out > 0 then
					out[#out + 1] = sep == ", " and (before and one ~= piece and "，" or ", ") or sep
				end
				before = one ~= piece
				any, all = any or before, all and (before or piece:match("^[%+%-]?%d[%d.,]*%%?$") ~= nil)
				out[#out + 1] = one
				if not s then
					break
				end
				pos = s + #sep
				s = core:find(sep, pos, true)
			end
			if any and (sep == ", " or all) then
				return head .. table.concat(out) .. tail
			end
		end
	end
	return nil
end

-- The text between the colour codes, each through part(). A colon PoB puts behind the colour code
-- that follows a label ("^7Crit Multiplier^7:") becomes the wide one when the label was translated.
local function parts(text)
	local out, pos, any, before = { }, 1, nil, false
	while true do
		local s1, e1 = text:find("%^x%x%x%x%x%x%x", pos)
		local s2, e2 = text:find("%^%d", pos)
		local s, e = s1, e1
		if s2 and (not s or s2 < s) then
			s, e = s2, e2
		end
		local piece = text:sub(pos, s and s - 1 or -1)
		local hit = part(piece)
		if not hit and piece == ":" and before then
			hit = "："
		end
		any = any or hit
		before = hit ~= nil
		out[#out + 1] = hit or piece
		if not s then
			break
		end
		out[#out + 1] = text:sub(s, e)
		pos = e + 1
	end
	return any and table.concat(out) or nil
end

-- The colour codes a label has inside it ("Effect of ^x3F6DB3Chill:"), put back into the
-- translation of the whole label: a code goes before the translation of the word it coloured, or
-- after that word when it closed the colour ("^x7070FFMana^7"). The word needs a translation of
-- its own in the tables; a code whose word has none is dropped.
local function recolour(text, hit)
	local codes, pieces, pos = { }, { }, 1
	while true do
		local s1, e1 = text:find("%^x%x%x%x%x%x%x", pos)
		local s2, e2 = text:find("%^%d", pos)
		local s, e = s1, e1
		if s2 and (not s or s2 < s) then
			s, e = s2, e2
		end
		pieces[#pieces + 1] = text:sub(pos, s and s - 1 or -1)
		if not s then
			break
		end
		codes[#codes + 1] = text:sub(s, e)
		pos = e + 1
	end
	local out, pos, last = { }, 1, nil
	for i, code in ipairs(codes) do
		local run = pieces[i + 1]:match("^%s*(%a[%a ']*)")
		local s, e
		if not run then
			-- A number PoB colours on its own ("^7%d", "+%s"): the same number in the Chinese, wherever
			-- the key put it.
			local number = pieces[i + 1]:match("^%s*([%+%-]?%d[%d,]*%.?%d*%%?)")
			if number then
				s, e = hit:find(number, pos, true)
			end
		end
		if run then
			-- The longest start of the words after the code that has a translation: "Cold Damage:"
			-- has 冰霜伤害, but "Cold Damage" alone may only have 冰霜.
			local words = { }
			for word in run:gmatch("%S+") do
				words[#words + 1] = word
			end
			for n = #words, 1, -1 do
				local hit_ = lookup(table.concat(words, " ", 1, n))
				if hit_ then
					s, e = hit:find(hit_, pos, true)
					if s then
						break
					end
				end
			end
		end
		if s then
			out[#out + 1] = hit:sub(pos, s - 1) .. code
			pos, last = s, e
		elseif last and last >= pos then
			out[#out + 1] = hit:sub(pos, last) .. code
			pos, last = last + 1, nil
		end
	end
	out[#out + 1] = hit:sub(pos)
	return table.concat(out)
end

local function translate(text)
	local hit = seen[text]
	if hit then
		return hit
	end
	if text:find("\n", 1, true) then
		return (text:gsub("[^\n]+", translate))
	end
	hit = lookup(text)
		if not hit then
			-- Codes and whitespace around a text: "Main Skill:" is found for "^7Main Skill:" and for a
			-- line a tooltip indents with a tab; codes inside it: the translation of "Effect of Chill:"
			-- is found for "Effect of ^x3F6DB3Chill:".
			local core, lead, tail = around(text)
			local plain = core:gsub("%^x%x%x%x%x%x%x", ""):gsub("%^%d", "")
			-- where the text without its codes stands in what is drawn: known only when no code is
			-- inside it (a modifier line keeps its colour code through that)
			local s, e
			if plain ~= text and plain ~= "" then
				if plain == core then
					s, e = #lead + 1, #lead + #core
				end
				hit = lookup(plain)
				if hit then
					hit = s and lead .. hit .. tail or lead .. recolour(core, hit) .. tail
				end
			end
			if not hit then
				-- a text PoB put a name or a number into ("Are you sure you want to delete 'X'?"): its
				-- words are matched as a whole; a colour code inside it goes back onto its word or its number
				local words = formed(plain)
				if words then
					hit = s and lead .. words .. tail or lead .. recolour(core, words) .. tail
				end
			end
			if not hit and templates and plain:find("%d") then
			-- a modifier line of an item, with a number in it: worded in Chinese from the mod's stats
			local words = modLine(plain)
			if words and s then
				hit = text:sub(1, s - 1) .. words .. text:sub(e + 1)
			else
				hit = words
			end
		end
		if not hit then
			hit = parts(text)
		end
	end
	if not hit then
		-- The compare tab puts a mark before the modifier line of an item only one of two builds has,
		-- and the mark stands before the line's own colour code: "^x33FF77+ ^x8888FF+15 to maximum
		-- Life". The line behind the code is worded as a modifier line; the mark and the code stay.
		local lead, mark, code, line = text:match("^(%^x%x%x%x%x%x%x)([%+%-%<>] )(%^x%x%x%x%x%x%x)(.+)$")
		local words = line and (modLine(line) or single(line))
		if words then
			hit = lead .. mark .. code .. words
		end
	end
	hit = hit or text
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
-- Where a click puts the caret of an edit box: the host answers in code points where the buffer is
-- byte-indexed, which put the caret a character to the left in Chinese text. The atlas walks the
-- widths instead and answers in bytes; see font.cursorIndex. (The caller translates nothing here:
-- the text it measures is what a control keeps in its buffer, not a line it draws.)
local hostDrawStringCursorIndex = DrawStringCursorIndex
function DrawStringCursorIndex(h, f, text, x, y)
	if type(text) == "string" and font.hasWide(text) then
		return font.cursorIndex(text, h, f, x, y)
	end
	return hostDrawStringCursorIndex(h, f, text, x, y)
end

-- An entry of a tree node that is the second half of a sentence has "" for its Chinese while the
-- first half shows the whole sentence: the tooltip leaves such an entry out.
--
-- The keywords of a node are the English words PoB underlines in the node's lines, to open the
-- game's popup for them; the lines are drawn in Chinese, so a word is looked up in the Chinese of
-- its row, the way the row is drawn. The popups are the game's Chinese ones (build/zh/Data/
-- KeywordPopups.lua); the links a popup makes to other popups name their words in Chinese already.
moduleHooks["Classes/Tooltip"] = function(class)
	if not class then
		return
	end
	local upstreamAddLine = class.AddLine
	function class:AddLine(size, text, font, background, modLine)
		if type(text) == "string" and lines[text:gsub("%^x%x%x%x%x%x%x", ""):gsub("%^%d", "")] == "" then
			return
		end
		return upstreamAddLine(self, size, text, font, background, modLine)
	end
	local upstreamFindKeywords = class.FindKeywords
	local chineseWords = setmetatable({ }, { __mode = "k" })  -- a node's keywords -> each with the Chinese the game shows for it
	function class:FindKeywords(text, rowStart, rowLength)
		local words = self.keywords
		if not words then
			return upstreamFindKeywords(self, text, rowStart, rowLength)
		end
		-- AddLine() had WrapString() break the Chinese of the text into rows and hands each row's
		-- length in; the rows lie end to end in that Chinese, and are taken in turn from there.
		local row = StripEscapes(translate(text))
		if rowStart and rowLength then
			local walk = self.keywordWalk
			if rowStart == 1 or not walk or walk.text ~= text then
				walk = { text = text, pos = 1 }
				self.keywordWalk = walk
			end
			row = row:sub(walk.pos, walk.pos + rowLength - 1)
			walk.pos = walk.pos + rowLength
		end
		local known = chineseWords[words]
		if not known then
			known = { }
			for word, id in pairs(words) do
				local popup = data.keywordPopups and data.keywordPopups[id]
				known[#known + 1] = { word = word, id = id, shown = keywordWords[id] and keywordWords[id][word], name = popup and popup.name }
			end
			chineseWords[words] = known
		end
		-- The Chinese the game shows for a word varies with the text: the longest one in this row;
		-- where the Chinese text has no link for it, the name of its popup.
		local chinese = { }
		for _, keyword in ipairs(known) do
			local translated
			for _, shown in ipairs(keyword.shown or { }) do
				if row:find(shown, 1, true) and not (translated and #translated > #shown) then
					translated = shown
				end
			end
			if not translated and type(keyword.name) == "string" and keyword.name ~= "" and row:find(keyword.name, 1, true) then
				translated = keyword.name
			end
			translated = translated or translate(keyword.word)
			if translated ~= "" then
				chinese[translated] = keyword.id
			end
		end
		self.keywords = chinese
		local spans = upstreamFindKeywords(self, row)
		self.keywords = words
		return spans
	end
end

-- The search box of the passive tree matches a node's English name and lines; a term is matched
-- against their translations as well, so the tree can be searched in Chinese.
moduleHooks["Classes/NotableDBControl"] = function(class)
	if not class then
		return
	end
	-- The anoint popup's list matches the English node names and lines only. The search term is
	-- matched against the translated name and lines as well: the non-search filters run first
	-- with the box blanked (a node they reject stays rejected), then the term is matched against
	-- the raw text and the translation both.
	local upstreamMatch = class.DoesNotableMatchFilters
	function class:DoesNotableMatchFilters(node)
		local search = self.controls.search
		if not search.buf:match("%S") then
			return upstreamMatch(self, node)
		end
		local term, mode = search.buf, self.controls.searchMode.selIndex
		search.buf = ""
		local pass, result = pcall(upstreamMatch, self, node)
		search.buf = term
		if not pass or not result then
			return false
		end
		local searchStr = term:lower():gsub("[%-%.%+%[%]%$%^%%%?%*]", "%%%0")
		if mode == 1 or mode == 2 then
			local err, match = PCall(string.matchOrPattern, node.dn:lower(), searchStr)
			if not err and match then
				return true
			end
			err, match = PCall(string.matchOrPattern, translate(node.dn):lower(), searchStr)
			if not err and match then
				return true
			end
		end
		if mode == 1 or mode == 3 then
			for _, line in ipairs(node.sd or { }) do
				local err, match = PCall(string.matchOrPattern, line:lower(), searchStr)
				if not err and match then
					return true
				end
				err, match = PCall(string.matchOrPattern, translate(line):lower(), searchStr)
				if not err and match then
					return true
				end
			end
		end
		return false
	end
end

moduleHooks["Classes/ItemDBControl"] = function(class)
	if not class then
		return
	end
	-- The item database's search box matches the English data only, so a Chinese term ("满" for
	-- Loreweave) found nothing. After PoB's own filters pass an item, the term is matched against
	-- the translated name and mod lines as well, the way the tree search matches a node's
	-- translated name.
	local upstreamMatch = class.DoesItemMatchFilters
	function class:DoesItemMatchFilters(item)
		local search = self.controls.search
		if not search.buf:match("%S") then
			return upstreamMatch(self, item)
		end
		local term, mode = search.buf, self.controls.searchMode.selIndex
		search.buf = ""
		local pass, result = pcall(upstreamMatch, self, item)
		search.buf = term
		if not pass or not result then
			return false
		end
		local searchStr = term:lower():gsub("[%-%.%+%[%]%$%^%%%?%*]", "%%%0")
		if mode == 1 or mode == 2 then
			local err, match = PCall(string.matchOrPattern, item.name:lower(), searchStr)
			if not err and match then
				return true
			end
			err, match = PCall(string.matchOrPattern, translate(item.name):lower(), searchStr)
			if not err and match then
				return true
			end
		end
		if mode == 1 or mode == 3 then
			for _, list in ipairs({ item.enchantModLines, item.explicitModLines, item.implicitModLines, item.runeModLines }) do
				for _, line in ipairs(list or { }) do
					local err, match = PCall(string.matchOrPattern, line.line:lower(), searchStr)
					if not err and match then
						return true
					end
					err, match = PCall(string.matchOrPattern, translate(line.line):lower(), searchStr)
					if not err and match then
						return true
					end
				end
			end
		end
		return false
	end
end

moduleHooks["Classes/PassiveTreeView"] = function(class)
	if not class then
		return
	end
	local upstreamMatch = class.DoesNodeMatchSearchParams
	function class:DoesNodeMatchSearchParams(build, node)
		local found = upstreamMatch(self, build, node)
		if found or node.type == "ClassStart" or node.type == "OnlyImage"
			or node.unlockConstraint and not self:checkUnlockConstraints(build, node)
			or node.variantRequirement and not build.spec:IsNodeVariantVisible(node) then
			return found  -- matched, or a node the search leaves out either way
		end
		-- A search term may be a Lua pattern, which raises on a node's text; PoB catches that too.
		local ok, every = pcall(function()
			for _, term in ipairs(self.searchParams or { }) do
				local hit = node.dn and (node.dn:lower():matchOrPattern(term) or translate(node.dn):matchOrPattern(term))
				for _, line in ipairs(node.sd or { }) do
					hit = hit or line:lower():matchOrPattern(term) or translate(line):matchOrPattern(term)
				end
				if not hit then
					return false
				end
			end
			return true
		end)
		return ok and every or false
	end
end

moduleHooks["Classes/SkillsTab"] = function(class)
	if not class then
		return
	end
	-- The weapon-set checkboxes of a socket group sit 50px apart, sized to the English "Set 1:"
	-- (~30px); the right-aligned Chinese labels ("武器组 2：", ~66px) lie right over the previous
	-- box. Space them for the wider labels: the first box moves right so its own label fits, and
	-- the other two follow 74px apart (box 20 + gap 5 + label 66 + margin 3). The detail panel is
	-- 380px wide and the three boxes with their labels end at 321px, so they all stay inside it.
	local upstreamInit = class.SkillsTab
	function class:SkillsTab(build)
		local result = upstreamInit(self, build)
		local controls = self.controls
		if controls.set1Enabled and controls.set2Enabled and controls.set3Enabled then
			controls.set1Enabled:SetAnchor("TOPLEFT", self.anchorGroupDetail, "TOPLEFT", 113, 30)
			controls.set2Enabled:SetAnchor("LEFT", controls.set1Enabled, "RIGHT", 74, 0)
			controls.set3Enabled:SetAnchor("LEFT", controls.set2Enabled, "RIGHT", 74, 0)
		end
		return result
	end
end

	moduleHooks["Classes/GemSelectControl"] = function(class)
		if not class then
			return
		end
		-- The gem search box matches the English gem names only (and its filter strips typed
		-- Chinese below). When the term holds non-ASCII, the translated names are matched with
		-- the same broadening patterns and the list is built from them.
		local upstreamList = class.BuildList
		function class:BuildList(buf)
			upstreamList(self, buf)
			local term = (buf or ""):match("^([^:]*)")
			if not term or not term:match("[\128-\255]") then
				return
			end
			local lowerSearch = term:lower()
			local patternList = {
				"^ " .. lowerSearch .. "$",
				"^" .. lowerSearch:gsub("%a", " %0%%l+") .. "$",
				"^ " .. lowerSearch,
				lowerSearch,
			}
			local matchList = { }
			for gemId, gemData in pairs(self.gems) do
				if self:FilterSupport(gemId, gemData) then
					local zhName = translate(gemData.name):lower()
					for _, pattern in ipairs(patternList) do
						if (" " .. zhName):match(pattern) then
							table.insert(matchList, gemId)
							break
						end
					end
				end
			end
			self:SortGemList(matchList)
			self.list = matchList
			if not self.list[1] then
				self.list[1] = ""
				self.noMatches = true
			else
				self.noMatches = false
			end
		end
	end

	moduleHooks["Classes/EditControl"] = function(class)
	if not class then
		return
	end
	-- Two fixes for text with characters the byte-wise code does not know. PoB pastes with
	-- text:gsub("[\128-\255]", "?"), byte by byte: a Chinese text comes out as one "?" per byte.
	-- Its backspace and delete cut ONE byte out of a Chinese character, which leaves invalid UTF-8
	-- in the buffer — the next read of the text walks into the truncated sequence and dies on it.
	-- Pastes with such bytes and deletions of such characters are done here instead, and a
	-- selection a double-click has put inside a character is snapped to its boundaries before PoB
	-- deletes it. ASCII keeps PoB's own path everywhere.
	local utf8 = require("lua-utf8")
	-- The gem search box's filter ("^ %a':-") strips typed Chinese characters; a character
	-- outside ASCII passes the filter of any non-numeric box untouched (the numeric filters keep
	-- stripping, as their authors intended).
	local numericFilters = { ["%D"] = true, ["^%-%d"] = true, ["^%d."] = true }
	local function bypassFilter(self)
		return self.filter and not numericFilters[self.filter]
	end
	local upstreamInsert = class.Insert
	local upstreamReplaceSel = class.ReplaceSel
	-- the filter fields are cleared around the nested call, so a re-entrant insert (the change
	-- function runs inside) must not clear them again
	local function filteredBypass(self, text, upstream)
		if bypassFilter(self) and text:match("[-ÿ]") and not self._zhFilterBypass then
			local filter, pattern = self.filter, self.filterPattern
			-- the change function runs inside the nested call and may insert again; the filter is
			-- swapped for the permissive one instead of cleared, so that call works too
			self.filter, self.filterPattern = "%c", "[%c]"
			self._zhFilterBypass = true
			local result = upstream(self, text)
			self._zhFilterBypass = nil
			self.filter, self.filterPattern = filter, pattern
			return result
		end
		return upstream(self, text)
	end
	function class:Insert(text)
		return filteredBypass(self, text, upstreamInsert)
	end
	function class:ReplaceSel(text)
		return filteredBypass(self, text, upstreamReplaceSel)
	end
	local upstreamOnKeyDown = class.OnKeyDown
	local function snapToCharacter(s, pos)
		if pos <= 1 then
			return 1
		elseif pos > #s then
			return #s + 1
		end
		local byte = s:byte(pos)
		while byte and byte >= 0x80 and byte < 0xC0 and pos > 1 do
			pos = pos - 1
			byte = s:byte(pos)
		end
		return pos
	end
	function class:PasteText(text)
		if self.pasteFilter then
			text = self.pasteFilter(text)
		end
		if self.sel and self.sel ~= self.caret then
			self:ReplaceSel(text)
		else
			self:Insert(text)
		end
	end
	class.OnKeyDown = function(self, key, doubleClick)
		if self:IsShown() and self:IsEnabled() then
			if key == "v" and IsKeyDown("CTRL")
				or key == "RIGHTBUTTON" and self.Object:IsMouseOver() and not self.disableRightClickPaste then
				local text = Paste()
				if text and text:find("[\128-\255]") then
					self:PasteText(text)
					return self
				end
			elseif key == "BACK" or key == "DELETE" then
				if self.sel and self.sel ~= self.caret then
					self.sel = snapToCharacter(self.buf, self.sel)
					self.caret = snapToCharacter(self.buf, self.caret)
					if self.sel == self.caret then
						self.sel = nil
					end
				end
				if not (self.sel and self.sel ~= self.caret) then
					local at = key == "BACK" and self.caret - 1 or self.caret
					local byte = self.buf:byte(at)
					if byte and byte >= 0x80 then
						local from, to
						if key == "BACK" then
							from = utf8.next(self.buf, self.caret, -1) or 0
							to = self.caret
						else
							from = self.caret
							to = utf8.next(self.buf, self.caret, 1) or #self.buf + 1
						end
						self.buf = self.buf:sub(1, from - 1) .. self.buf:sub(to)
						self.caret = from
						self.sel = nil
						self.blinkStart = GetTime()
						if key == "BACK" then
							self:ScrollCaretIntoView()
						end
						if self.changeFunc then
							self.changeFunc(self.buf)
						end
						self:AddUndoState()
						return self
					end
				end
			end
		end
		local result = upstreamOnKeyDown(self, key, doubleClick)
		-- PoB selects words byte by byte (a double-click's walk, a shift+arrow's jump): an end can
		-- land inside a Chinese character, which the draw then trips over and a deletion cuts in
		-- half. Snap both ends of a selection onto character boundaries once a key was handled.
		if self.sel and self.sel ~= self.caret then
			self.sel = snapToCharacter(self.buf, self.sel)
			self.caret = snapToCharacter(self.buf, self.caret)
			if self.sel == self.caret then
				self.sel = nil
			end
		end
		return result
	end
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

-- The state of the text-input shim in OnInit below: the code points the render window saw, oldest
-- first; whether an input method is composing (its keys go to it, not to the focused control); and
-- the subclassing callback itself, kept referenced for the whole run — if the collector freed it
-- while the window still pointed at it, the next message would jump into freed memory.
local charQueue = { }
local composing = false
local charWndProc = false

local upstreamOnInit = shim.OnInit

function shim:OnInit()
	upstreamOnInit(self)
	-- Init() above loaded the passive tree of the current game version; the Chinese lines of its
	-- nodes are put next to the English ones here, and next to those of any tree loaded later the
	-- moment it is loaded. An error in that must not reach the host, where it would be a dialog:
	-- PoB runs fine with English nodes.
	local main = launch.main
	if main then
		local function withChinese(tree)
			if tree then
				local ok, err = pcall(translateTree, tree)
				if not ok then
					ConPrintf("Chinese lines of the passive tree: %s", err)
				end
			end
			return tree
		end
		local upstreamLoadTree = main.LoadTree
		function main:LoadTree(treeVersion)
			return withChinese(upstreamLoadTree(self, treeVersion))
		end
		for _, tree in pairs(main.tree) do
			withChinese(tree)
		end
	end
	-- The description of a skill, which a gem's tooltip shows under the skill's stats: PoB's data has
	-- it in English; the game's Chinese takes its place. Nothing but the tooltips reads the field.
	local ok, err = pcall(function()
		for id, skill in pairs(data.skills or { }) do
			if type(skill) == "table" and skill.description and descriptions[id] then
				skill.description = descriptions[id]
			end
		end
	end)
	if not ok then
		ConPrintf("Chinese descriptions of the skills: %s", err)
	end
	-- The modifier lines of items are matched against patterns made from the game's stats of the
	-- mods; without them PoB runs as before, with English items.
	local started = GetTime()
	local ok, err = pcall(buildTemplates)
	templates = ok
	templateTime = GetTime() - started
	if not ok then
		templateError = tostring(err)
		ConPrintf("Chinese lines of the item modifiers: %s", err)
	end
	font.load()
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
	-- Text the user types: the host hands Lua's OnChar a literal "?" for every character whose code
	-- point is not ASCII (ui_main.cpp looks such key codes up in its table of key names, and
	-- NameForKey answers "?"), so an input method's commit arrives as one "?" per character. GLFW
	-- gives the host the right code point, which is dropped at that bridge; the overlay cannot get
	-- it back from Lua. So the render window is subclassed and WM_CHAR is read before GLFW's own
	-- proc runs: each code point is queued here, and OnChar replaces a "?" with the next one of the
	-- queue. A "?" really typed stays one (ASCII never enters the queue); mixing it into a Chinese
	-- phrase can swap which of the two wins. While an input method composes, GLFW still hands PoB
	-- the raw keys — the letters and the candidate keys — and those are dropped: they belong to the
	-- input method, not to the focused control. Everything runs under pcall: without the ffi
	-- library or the window, PoB behaves as before, with typed Chinese as broken as upstream.
	charQueue = { }
	local ok, err = pcall(function()
		local ffi = require("ffi")
		ffi.cdef[[
			int EnumWindows(int (*callback)(void* hwnd, void* param), void* param);
			int GetWindowThreadProcessId(void* hwnd, uint32_t* pid);
			uint32_t GetCurrentProcessId(void);
			int GetClassNameW(void* hwnd, uint16_t* buf, int max);
			long long GetWindowLongPtrW(void* hwnd, int index);
			long long SetWindowLongPtrW(void* hwnd, int index, long long value);
			long long CallWindowProcW(void* prev, void* hwnd, unsigned int msg, unsigned long long wp, long long lp);
			int PostMessageW(void* hwnd, unsigned int msg, unsigned long long wp, long long lp);
		]]
		local function utf8Encode(cp)
			if cp < 0x800 then
				return string.char(0xC0 + math.floor(cp / 64), 0x80 + cp % 64)
			elseif cp < 0x10000 then
				return string.char(0xE0 + math.floor(cp / 4096), 0x80 + math.floor(cp / 64) % 64, 0x80 + cp % 64)
			end
			return string.char(0xF0 + math.floor(cp / 262144), 0x80 + math.floor(cp / 4096) % 64, 0x80 + math.floor(cp / 64) % 64, 0x80 + cp % 64)
		end
		-- The render window: GLFW registers it under the class name "GLFW30" (its helper window and
		-- the console have other names).
		local hwnd
		local function collectWindow(win, param)
			local pid = ffi.new("uint32_t[1]")
			ffi.C.GetWindowThreadProcessId(win, pid)
			if pid[0] == ffi.C.GetCurrentProcessId() then
				local cls = ffi.new("uint16_t[8]")
				ffi.C.GetClassNameW(win, cls, 8)
				local name = { }
				for i = 0, 7 do
					if cls[i] == 0 then
						break
					end
					name[#name + 1] = string.char(cls[i])
				end
				if table.concat(name) == "GLFW30" then
					hwnd = win
					return 0  -- this stops the enumeration
				end
			end
			return 1
		end
		local enumProc = ffi.cast("int (*)(void*, void*)", collectWindow)
		ffi.C.EnumWindows(enumProc, nil)
		enumProc:free()
		if not hwnd then
			error("the render window was not found")
		end
		local prevProc = ffi.C.GetWindowLongPtrW(hwnd, -4)  -- GWLP_WNDPROC
		local high = false  -- the first half of a surrogate pair whose second half has not come
		charWndProc = ffi.cast("long long (*)(void*, unsigned int, unsigned long long, long long)",
			function(win, msg, wp, lp)
				if msg == 0x0102 then  -- WM_CHAR
					local cp = tonumber(wp)
					if cp and cp >= 0x80 and cp < 0x110000 then
						if high then
							if cp >= 0xDC00 and cp < 0xE000 then
								charQueue[#charQueue + 1] = utf8Encode(0x10000 + (high - 0xD800) * 0x400 + (cp - 0xDC00))
							end
							high = false
						elseif cp >= 0xD800 and cp < 0xDC00 then
							high = cp
						else
							charQueue[#charQueue + 1] = utf8Encode(cp)
						end
					else
						high = false
					end
				elseif msg == 0x010D then  -- WM_IME_STARTCOMPOSITION
					composing = true
				elseif msg == 0x010E then  -- WM_IME_ENDCOMPOSITION
					composing = false
				end
				return ffi.C.CallWindowProcW(ffi.cast("void*", prevProc), win, msg, wp, lp)
			end)
		ffi.C.SetWindowLongPtrW(hwnd, -4, ffi.cast("long long", charWndProc))
		local upstreamOnChar = main.OnChar
		function main:OnChar(key)
			if key == "?" and #charQueue > 0 then
				key = table.remove(charQueue, 1)
			end
			return upstreamOnChar(self, key)
		end
		local upstreamOnKeyDown = main.OnKeyDown
		function main:OnKeyDown(key, doubleClick)
			if composing and key and not key:find("BUTTON") then
				return
			end
			return upstreamOnKeyDown(self, key, doubleClick)
		end
	end)
	if not ok then
		ConPrintf("Chinese text input: %s", err)
	end
	if selftest then
		selftest.afterInit(selftestDir, srcDir, font, zh, names, translateTree, templateTime, templateError)
	end
end

if selfTest then
	-- An error in OnInit would be a dialog that waits for a click while the self-test runs: it goes
	-- into the report instead, and the program is closed.
	local selfOnInit = shim.OnInit
	function shim:OnInit()
		local ok, err = pcall(selfOnInit, self)
		if not ok then
			MakeDir(selftestDir)
			local report = io.open(selftestDir .. "/selftest.txt", "a")
			report:write(string.format("%-50s FAIL   %s\n", "OnInit ran without an error", err))
			report:close()
			endSelfTest()
			Exit()
		end
	end
	local upstreamOnFrame = shim.OnFrame
	local frames = 0
	function shim:OnFrame()
		upstreamOnFrame(self)
		frames = frames + 1
		selftest.onFrame(selftestDir, frames)
		if selftest.exiting then
			endSelfTest()
		end
	end
end
