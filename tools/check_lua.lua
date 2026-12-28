-- Syntax-check Lua files with PoB's own Lua 5.1 host (runtime\Update.exe), which only reports
-- through files.  arg[0] is this script; the arguments are:
--   1: a text file holding one path per line   2: the report file to write
-- The report lists failures and ends with a summary line; the exit code is 0 when all files parse.
--
-- Example (Git Bash, from the repository root):
--   find translate/build/zh -name "*.lua" | while read f; do cygpath -m "$f"; done > /tmp/files.txt
--   ./runtime/Update.exe "$(cygpath -m translate/tools/check_lua.lua)" "$(cygpath -m /tmp/files.txt)" "$(cygpath -m /tmp/report.txt)"

local list, report = arg[1], arg[2]
local out = assert(io.open(report, "w"))
local f = assert(io.open(list, "r"))
local total, bad = 0, 0
local path = f:read("*l")
while path do
	total = total + 1
	local chunk, err = loadfile(path)
	if not chunk then
		bad = bad + 1
		out:write(path, ": ", tostring(err), "\n")
	end
	path = f:read("*l")
end
f:close()
out:write(string.format("%d files checked, %d with syntax errors\n", total, bad))
out:close()
os.exit(bad == 0 and 0 or 1)
