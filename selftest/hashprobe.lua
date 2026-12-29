#@ SimpleGraphic
-- Standalone probe of the hashLine logic (mirrors LaunchZh.lua) against the leftover lines. Run by
-- the stock launcher with the absolute path of this file; writes hashprobe.txt next to this file.
local dir = ... and (...):match("^(.*)[/\\][^/\\]+$") or "."
local out = assert(io.open(dir .. "/hashprobe.txt", "w"))
local function log(fmt, ...)
	out:write(string.format(fmt .. "\n", ...))
	out:flush()
end
local ok, err = pcall(function()
local hashForms = dofile(dir .. "/../build/zh/Data/zh_hashforms.lua")

local function hashSkeletonOf(text)
	return (text:lower():gsub("%(([%+%-]?%d+%.?%d*)%s*%-[%+%-]?%d+%.?%d*%)", "%1"):gsub("[%+%-]?%d[%d,]*%.?%d*", "#"):gsub("[%+%-]#", "#"))
end

local hashSkeletons = { }
for key, value in pairs(hashForms) do
	hashSkeletons[hashSkeletonOf(key)] = value
end

local function hashLine(core)
	local value = hashSkeletons[hashSkeletonOf(core)]
	if not value then
		return
	end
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
	local out2, mpos = { }, 1
	while true do
		local ms, me, idx, plus = value:find("%%(%d+)$(%+?)d", mpos)
		if not ms then
			break
		end
		local token = tokens[tonumber(idx)]
		if not token then
			return nil, "no token " .. idx
		end
		table.insert(out2, value:sub(mpos, ms - 1))
		local text = token.text
		if plus == "+" and text:sub(1, 1) ~= "+" and text:sub(1, 1) ~= "-" then
			local sign = scan:sub(token.start - 1, token.start - 1)
			if sign == "+" or sign == "-" then
				text = sign .. text
			end
		end
		local back = out2[#out2]:sub(-1)
		if (back == "+" or back == "-") and text:sub(1, 1) == back then
			text = text:sub(2)
		end
		table.insert(out2, text)
		mpos = me + 1
	end
	table.insert(out2, value:sub(mpos))
	return table.concat(out2)
end

for _, line in ipairs({
	"+(-30-30)% to Fire Resistance",
	"(20-30)% increased Mana Regeneration Rate while moving",
	"25% chance to Intimidate Enemies for 4 seconds on Hit",
	"Minion to deal (40-60)% more Damage",
	"You and Allies in your Presence have +(17-23)% to Chaos Resistance",
	"(6-10)% increased Spirit Reservation Efficiency",
	"Passives in radius of Ancestral Bond can be Allocated without being connected to your tree",
	"Glorifying the defilement of (79-30977) souls in tribute to Amanamu",
	"Skills have -(2-1) seconds to Cooldown",
}) do
	local skel = hashSkeletonOf(line)
	local hit, why = hashLine(line)
	log("%s\n  skel: %s\n  value: %s\n  -> %s %s", line, skel, hashSkeletons[skel] or "nil", hit and hit or "MISS", why or "")
end
end)
if not ok then
	log("ERROR: " .. tostring(err))
end
out:close()
