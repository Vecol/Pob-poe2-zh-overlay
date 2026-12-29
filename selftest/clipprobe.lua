#@ SimpleGraphic
-- Standalone probe of the clipboard round trip: Copy() a Chinese sentence, Paste() it back, and
-- write every byte of what came back, so a broken conversion shows at a glance. Run by the stock
-- launcher with the absolute path of this file; writes clipprobe.txt next to this file and exits.
local dir = ... and (...):match("^(.*)[/\\][^/\\]+$") or "."
local overlayDir = dir:match("^(.*)[/\\][^/\\]+$") or "."
local out = assert(io.open(dir .. "/clipprobe.txt", "w"))
local function log(fmt, ...)
	out:write(string.format(fmt .. "\n", ...))
	out:flush()
end
local ok, err = pcall(function()
	Copy("\xE7\x81\xAB\xE7\x84\xB0\xE4\xBC\xA4\xE5\xAE\xB3")  -- 火焰伤害
	local text = Paste()
	if not text then
		log("Paste() returned nothing")
		return
	end
	log("len=%d", #text)
	for i = 1, #text do
		log("%d: %02X (%s)", i, text:byte(i), text:sub(i, i))
	end
end)
log(ok and "done" or ("ERROR: " .. tostring(err)))
out:close()
Exit()
