-- Simplified Chinese text for the stock SimpleGraphic runtime of Path of Building (PoE2).
--
-- The runtime's bitmap fonts hold 128 glyphs per height, so every other codepoint draws as
-- "[U+4E2D]". This module draws such codepoints from glyph atlases baked by translate/tools/
-- gen_atlas.py (sh<em>.png and sh<em>.lua per em size: white glyphs, alpha = coverage) and leaves
-- ASCII to the host. LaunchZh.lua installs it over the host's DrawString and DrawStringWidth.
--
--   local font = dofile("font.lua")( "<folder with the atlases>" )
--   font.load()                        reads the atlases; needs the renderer, so call it from OnInit()
--   font.hasWide(text)                 true once loaded when text holds a character outside ASCII
--   font.missing(text)                 the codepoints of text that an atlas does not hold, as a set
--                                       {cp = true}; nil when every one is in all of them
--   font.draw(text, x, y, align, h, f)  the DrawString(x, y, align, h, f, text) contract of the host
--   font.width(text, h, f)              the DrawStringWidth(h, f, text) contract of the host
--   font.wrap(text, h, f, maxWidth)     the lines that fit maxWidth: breaks after any CJK
--                                       character and between Latin words, never inside either

local hostDrawString, hostDrawStringWidth = DrawString, DrawStringWidth

local LATIN_BASELINE = 0.8125 -- baseline of the host's bitmap fonts, as a fraction of the height
local CJK_EM = 0.86           -- em of the CJK glyphs, as a fraction of the height

local function utf8Next(text, i)
	local b = text:byte(i)
	if b < 0x80 then
		return b, i + 1
	elseif b < 0xE0 then
		local b2 = text:byte(i + 1)
		if not b2 or b2 < 0x80 or b2 >= 0xC0 then
			return 0xFFFD, i + 1
		end
		return (b - 0xC0) * 64 + (b2 - 0x80), i + 2
	elseif b < 0xF0 then
		local b2, b3 = text:byte(i + 1), text:byte(i + 2)
		if not b2 or not b3 or b2 < 0x80 or b2 >= 0xC0 or b3 < 0x80 or b3 >= 0xC0 then
			return 0xFFFD, i + 1
		end
		return (b - 0xE0) * 4096 + (b2 - 0x80) * 64 + (b3 - 0x80), i + 3
	end
	local b2, b3, b4 = text:byte(i + 1), text:byte(i + 2), text:byte(i + 3)
	if not b2 or not b3 or not b4 or b2 < 0x80 or b2 >= 0xC0 or b3 < 0x80 or b3 >= 0xC0 or b4 < 0x80 or b4 >= 0xC0 then
		return 0xFFFD, i + 1
	end
	return (b - 0xF0) * 262144 + (b2 - 0x80) * 4096 + (b3 - 0x80) * 64 + (b4 - 0x80), i + 4
end

-- "^N" or "^xRRGGBB" at position s; anything else behind a '^' is ordinary text.
local function escapeAt(text, s)
	return text:sub(s, s + 1):match("^%^%d$") or text:sub(s, s + 7):match("^%^[xX]%x%x%x%x%x%x$")
end

return function(atlasDir)
	local atlases = { }
	local font = { atlasCount = 0 }

	-- Image handles need the renderer, which RenderInit() starts: not before OnInit().
	function font.load()
		for em = 8, 30 do
			local file = io.open(atlasDir .. "/sh" .. em .. ".lua", "r")
			if file then
				file:close()
				local atlas = dofile(atlasDir .. "/sh" .. em .. ".lua")
				local handle = NewImageHandle()
				handle:Load(atlasDir .. "/" .. atlas.image, "CLAMP")
				atlas.handle, atlas.uv = handle, { }
				atlases[#atlases + 1] = atlas
			end
		end
		font.atlasCount = #atlases
	end

	-- The atlas baked for the em of this height; other heights take the nearest one and draw it
	-- at its own size, unscaled: the host resamples DrawImage bilinearly, and even a 2% scale
	-- visibly softens the glyphs, while the size difference from the intended em stays under 3%.
	local function pick(h)
		local em = CJK_EM * h
		local best, bestDiff
		for _, atlas in ipairs(atlases) do
			local diff = math.abs(atlas.em - em)
			if not bestDiff or diff < bestDiff then
				best, bestDiff = atlas, diff
			end
		end
		return best, 1
	end

	local function glyphWidth(atlas, scale, cp, h)
		local idx = atlas.index[cp]
		return idx and atlas.adv[idx] * scale or h
	end

		function font.hasWide(text)
			return atlases[1] ~= nil and text:find("[\128-\255]") ~= nil
		end

		-- What drawSegments() would draw as "?": the codepoints no atlas holds.
		function font.missing(text)
			local missing
			for _, atlas in ipairs(atlases) do
				local i, n = 1, #text
				while i <= n do
					if text:byte(i) >= 128 then
						local cp
						cp, i = utf8Next(text, i)
						if not atlas.index[cp] then
							missing = missing or { }
							missing[cp] = true
						end
					else
						i = i + 1
					end
				end
			end
			return missing
		end

	local function drawGlyph(atlas, idx, x, top, scale)
		local uv = atlas.uv[idx]
		if not uv then
			local col, row = (idx - 1) % atlas.cols, math.floor((idx - 1) / atlas.cols)
			uv = {
				col * atlas.cellW / atlas.width,
				row * atlas.cellH / atlas.height,
				(col + 1) * atlas.cellW / atlas.width,
				(row + 1) * atlas.cellH / atlas.height,
			}
			atlas.uv[idx] = uv
		end
		DrawImage(atlas.handle, x, top, atlas.cellW * scale, atlas.cellH * scale, uv[1], uv[2], uv[3], uv[4])
	end

	-- Draws text without colour escapes from x: CJK runs glyph by glyph, Latin runs through the host.
	local function drawSegments(atlas, scale, text, x, y, h, f)
		local top = y + math.floor(h * LATIN_BASELINE + 0.5) - atlas.baseline * scale
		local from, n = 1, #text
		while from <= n do
			local s, e = text:find("^[\128-\255]+", from)
			if s then
				local i = s
				while i <= e do
					local cp
					cp, i = utf8Next(text, i)
					local idx = atlas.index[cp]
					if idx then
						drawGlyph(atlas, idx, x, top, scale)
						x = x + atlas.adv[idx] * scale
					else
						hostDrawString(x, y, "LEFT", h, f, "?")
						x = x + hostDrawStringWidth(h, f, "?")
					end
					x = math.ceil(x)
				end
				from = e + 1
			else
				local s2 = text:find("[\128-\255]", from)
				local e2 = s2 and s2 - 1 or n
				local seg = text:sub(from, e2)
				hostDrawString(x, y, "LEFT", h, f, seg)
				x = x + hostDrawStringWidth(h, f, seg)
				from = e2 + 1
			end
		end
		return x
	end

	-- The width of one line, the text up to its line break.
	local function lineWidth(atlas, scale, text, h, f)
		local w, from, n = 0, 1, #text
		while from <= n do
			local s, e = text:find("^[\128-\255]+", from)
			if s then
				local i = s
				while i <= e do
					local cp
					cp, i = utf8Next(text, i)
					w = w + glyphWidth(atlas, scale, cp, h)
					w = math.ceil(w)  -- the drawing rounds its position up after every glyph, and this is to say the same thing it will draw
				end
				from = e + 1
			else
				local s2 = text:find("[\128-\255]", from)
				local e2 = s2 and s2 - 1 or n
				w = w + hostDrawStringWidth(h, f, text:sub(from, e2))
				from = e2 + 1
			end
		end
		return w
	end

	function font.width(text, h, f)
		local atlas, scale = pick(h)
		local widest = 0  -- the host measures the widest line
		for line in (text .. "\n"):gmatch("([^\n]*)\n") do
			local w = lineWidth(atlas, scale, line, h, f)
			if w > widest then
				widest = w
			end
		end
		return widest
	end

	-- The byte position of the caret under a click: DrawStringCursorIndex of the host walks code
	-- points and answers their count where an edit box's caret is a byte position, which puts the
	-- caret a character to the left of the click in Chinese text, and it measures a Chinese
	-- character as the "[U+XXXX]" placeholder its 128-glyph fonts draw, which no atlas draws. Walk
	-- the widths the drawing walks here, answer in bytes, and a click behind the text puts the
	-- caret at its true end. The line for a click is the one the click is in, as the host's.
	function font.cursorIndex(text, h, f, x, y)
		local atlas, scale = pick(h)
		local start, lineY = 1, h
		while true do
			local nl = text:find("\n", start, true)
			local stop = nl and nl - 1 or #text
			local from, run = start, 0
			while from <= stop do
				local esc = escapeAt(text, from)
				if esc then
					from = from + #esc
				else
					local b = text:byte(from)
					local w, next
					if b >= 128 then
						local cp
						cp, next = utf8Next(text, from)
						w = glyphWidth(atlas, scale, cp, h)
					elseif b == 9 then
						w, next = hostDrawStringWidth(h, f, "\t"), from + 1
					else
						local last = from
						while last < stop do
							local c = text:byte(last + 1)
							if not c or c >= 128 or c == 9 or c == 94 then
								break
							end
							last = last + 1
						end
						w, next = hostDrawStringWidth(h, f, text:sub(from, last)), last + 1
					end
					run = run + w
					run = math.ceil(run)  -- the drawing rounds its position up after every glyph; the click is to land on what it drew
					if x <= run then
						break
					end
					from = next
				end
			end
			if y <= lineY or not nl then
				return from
			end
			start, lineY = nl + 1, lineY + h
		end
	end

	-- The text from first to last, the escapes in it changing the colour as they come.
	-- Draws text without colour escapes from x: CJK runs glyph by glyph, Latin runs through the
	-- host. Returns the colour escape the text set last, if any.
	local function drawText(atlas, scale, text, first, last, x, y, h, f)
		local pos, segStart, set = first, first
		while pos <= last do
			local s = text:find("^", pos, true)
			if not s or s > last then
				break
			end
			local esc = escapeAt(text, s)
			if not esc then
				pos = s + 1
			else
				if s > segStart then
					x = drawSegments(atlas, scale, text:sub(segStart, s - 1), x, y, h, f)
				end
				SetDrawColor(esc)
				set = esc
				segStart = s + #esc
				pos = segStart
			end
		end
		drawSegments(atlas, scale, text:sub(segStart, last), x, y, h, f)
		return set
	end

	function font.draw(text, x, y, align, h, f)
		local atlas, scale = pick(h)
		local r, g, b, a = GetDrawColor()
		-- As the host does: a line per height, each aligned on its own; a colour an escape set
		-- stays set for the lines after it — and for the draws after this one. The host keeps the
		-- colour between calls, and PoB's edit box relies on it: it draws the text behind the caret
		-- without a colour of its own and lets it inherit the one the text in front carried, so a
		-- Chinese character after the caret drew in whatever colour the last drawing had left.
		local first, lineY, set = 1, y
		while true do
			local e = text:find("\n", first, true)
			local last = e and e - 1 or #text
			local lineW = lineWidth(atlas, scale, text:sub(first, last), h, f)
			-- as the host draws them: CENTER and RIGHT align within the virtual screen with x as
			-- an offset; the _X variants align at x itself
			local lineX = x
			if align == "CENTER" then
				lineX = math.floor((GetScreenSize() - lineW) / 2 + x)
			elseif align == "CENTER_X" then
				lineX = x - math.floor(lineW / 2)
			elseif align == "RIGHT" then
				lineX = math.floor(GetScreenSize() - lineW - x)
			elseif align == "RIGHT_X" then
				lineX = x - lineW
			end
			local lineSet = drawText(atlas, scale, text, first, last, lineX, lineY, h, f)
			set = lineSet or set
			if not e then
				break
			end
			first, lineY = e + 1, lineY + h
		end
		if not set then
			SetDrawColor(r, g, b, a)
		end
	end

	function font.wrap(text, h, f, maxWidth)
		local atlas, scale = pick(h)
		local n = #text
		local lines = { }
		local lineStart, x, i = 1, 0, 1
		while i <= n do
			local b = text:byte(i)
			local next, w
			if b == 10 or b == 13 then -- newline: always breaks
				lines[#lines + 1] = text:sub(lineStart, i - 1)
				lineStart, x, i = i + 1, 0, i + 1
			else
				local kind
				if b >= 128 then
					local cp
					cp, next = utf8Next(text, i)
					w, kind = math.ceil(glyphWidth(atlas, scale, cp, h)), "wide"  -- the drawing rounds its position up after every glyph, and the breaks are to agree with what it will draw
				elseif b == 32 or b == 9 then
					next = i + 1
					while next <= n and (text:byte(next) == 32 or text:byte(next) == 9) do
						next = next + 1
					end
					kind = "space"
				else
					next = i + 1
					while next <= n do
						local c = text:byte(next)
						if c >= 128 or c == 32 or c <= 13 then
							break
						end
						next = next + 1
					end
					kind = "word"
				end
				w = w or hostDrawStringWidth(h, f, text:sub(i, next - 1))
				if kind ~= "space" and x + w > maxWidth and i > lineStart then
					lines[#lines + 1] = text:sub(lineStart, i - 1)
					lineStart, x = i, 0
				end
				x, i = x + w, next
			end
		end
		if lineStart <= n or #lines == 0 then
			lines[#lines + 1] = text:sub(lineStart)
		end
		return lines
	end

	return font
end
