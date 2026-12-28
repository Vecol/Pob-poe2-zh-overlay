#@ SimpleGraphic
-- Standalone probe of what the host offers: the names of the global functions, written to
-- apiprobe.txt next to this file. Run by the stock launcher, like fontprobe.lua:
--   runtime\<launcher>.exe <the absolute path of this file>   (a relative path crashes the launcher)
local dir = ... and (...):match("^(.*)[/\\][^/\\]+$") or "."
local out = assert(io.open(dir .. "/apiprobe.txt", "w"))
local names = { }
for name, value in pairs(_G) do
	if type(value) == "function" and name:match("^[A-Z]") then
		names[#names + 1] = name
	end
end
table.sort(names)
out:write(table.concat(names, " "), "\n")
out:close()
Exit()
