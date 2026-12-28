#@ SimpleGraphic
-- Standalone check of what translate() of translate/LaunchZh.lua makes of the texts PoB puts together
-- from parts: numbers, names and colour codes. Run tools/ui_strings.py --non-keys first: it lists
-- every text of src/Modules and src/Classes that is not a key of zh.lua or zh_names.lua in
-- build/zh/nonkeys.txt. This runs translate() over them (lua-utf8 is in effect, as in PoB) and
-- writes the ones it changes to composeprobe.txt next to this file, to be looked over.
--   runtime\<launcher>.exe <the absolute path of this file>   (a relative path crashes the launcher)
local dir = ... and (...):match("^(.*)[/\\][^/\\]+$") or "."
local overlayDir = dir:match("^(.*)[/\\][^/\\]+$") or "."
local out = assert(io.open(dir .. "/composeprobe.txt", "w"))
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
	local input = assert(io.open(overlayDir .. "/build/zh/nonkeys.txt", "r"))
	local count = 0
	for line in input:lines() do
		local text = loadstring("return " .. line)()
		local shown = translate(text)
		if shown ~= text then
			count = count + 1
			log("%s\n  -> %s", line, shown)
		end
	end
	input:close()
	log("changed %d", count)
end)
log(ok and "done" or ("ERROR " .. tostring(err)))
out:close()
