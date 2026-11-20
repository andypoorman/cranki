-- Parses Cranki deck files (.tsv) and Anki "Notes in Plain Text" exports.
-- Pure Lua: takes an iterator of lines, returns a deck table.
--
-- File format (tab-separated):
--   # name: My Deck            <- metadata lines start with '#'
--   # description: ...
--   #separator:tab             <- Anki export headers are accepted too
--   #html:true
--   front <TAB> back [<TAB> tags] [<TAB> cloze] [<TAB> stability <TAB> difficulty <TAB> due <TAB> reps <TAB> lapses <TAB> state]
--
-- Cloze: if `front` contains {{cN::answer}} markers and `cloze` is set,
-- the card hides cloze N on the front and reveals it on the back.

Cranki = Cranki or {}

local parser = {}
Cranki.deckparser = parser

local function trim(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end

local function split(s, sep)
	local out, i = {}, 1
	while true do
		local j = s:find(sep, i, true)
		if not j then
			out[#out + 1] = s:sub(i)
			break
		end
		out[#out + 1] = s:sub(i, j - 1)
		i = j + #sep
	end
	return out
end
parser.split = split

local ENTITIES = {
	amp = "&", lt = "<", gt = ">", quot = '"', apos = "'", nbsp = " ",
	hellip = "...", mdash = "-", ndash = "-", lsquo = "'", rsquo = "'",
	ldquo = '"', rdquo = '"',
}

-- Strip HTML down to plain text that Playdate can draw.
function parser.stripHtml(s)
	if not s or s == "" then return "" end
	s = s:gsub("<br%s*/?>", "\n")
	s = s:gsub("</?div[^>]*>", "\n")
	s = s:gsub("</p>", "\n")
	s = s:gsub("<li[^>]*>", "\n- ")
	s = s:gsub("<hr[^>]*>", "\n---\n")
	s = s:gsub('<img[^>]-src="([^"]+)"[^>]*>', "[img:%1]")
	s = s:gsub("<[^>]+>", "")
	s = s:gsub("&(%a+);", function(e) return ENTITIES[e] or ("&" .. e .. ";") end)
	s = s:gsub("&#(%d+);", function(n) return utf8.char(tonumber(n)) end)
	s = s:gsub("\r", "")
	s = s:gsub("\n\n\n+", "\n\n")
	return trim(s)
end

-- Anki exports escape newlines inside fields by quoting; it also writes
-- literal "<br>" when html:true. We handle quoted TSV fields minimally.
local function unquote(field)
	if field:sub(1, 1) == '"' and field:sub(-1) == '"' then
		field = field:sub(2, -2):gsub('""', '"')
	end
	return field
end

-- Render cloze markers. Returns front text (with blank for cloze n) and
-- back text (all clozes revealed, target emphasized with [ ]).
function parser.renderCloze(text, n)
	local front = text:gsub("{{c(%d+)::(.-)}}", function(idx, body)
		local answer, hint = body:match("^(.-)::(.*)$")
		answer = answer or body
		if tonumber(idx) == n then
			return hint and ("[" .. hint .. "]") or "[...]"
		end
		return answer
	end)
	local back = text:gsub("{{c(%d+)::(.-)}}", function(idx, body)
		local answer = body:match("^(.-)::") or body
		if tonumber(idx) == n then return "[" .. answer .. "]" end
		return answer
	end)
	return front, back
end

function parser.hasCloze(text) return text:find("{{c%d+::") ~= nil end

-- Returns deck = { name=, description=, cards = { {front=, back=, tags=, cloze=, sched?}, ... } }
-- `lines` is any iterator yielding strings (file:lines(), or a table iterator).
function parser.parse(lines, defaultName)
	local deck = { name = defaultName or "Untitled", description = "", cards = {} }
	local html = false
	local tagsCol = 3
	local n = 0

	for raw in lines do
		local line = raw:gsub("\r$", "")
		if line:sub(1, 1) == "#" then
			local key, val = line:match("^#%s*([%w_ ]-)%s*:%s*(.*)$")
			if key then
				key = key:lower()
				if key == "name" or key == "deck" then deck.name = trim(val)
				elseif key == "description" then deck.description = trim(val)
				elseif key == "html" then html = (trim(val) == "true")
				elseif key == "tags column" then tagsCol = tonumber(val) or tagsCol
				end
			end
		elseif trim(line) ~= "" then
			local cols = split(line, "\t")
			for i, c in ipairs(cols) do cols[i] = unquote(c) end
			local front, back = cols[1] or "", cols[2] or ""
			if html then
				front, back = parser.stripHtml(front), parser.stripHtml(back)
			else
				front, back = trim(front), trim(back)
			end
			if front ~= "" then
				n = n + 1
				local card = {
					id = n,
					front = front,
					back = back,
					tags = cols[tagsCol] and trim(cols[tagsCol]) or "",
					cloze = tonumber(cols[4] or ""),
				}
				-- Optional pre-existing scheduling state (from the converter).
				if cols[5] and cols[5] ~= "" then
					card.sched = {
						stability = tonumber(cols[5]) or 0,
						difficulty = tonumber(cols[6]) or 0,
						due = tonumber(cols[7]) or 0,
						reps = tonumber(cols[8]) or 0,
						lapses = tonumber(cols[9]) or 0,
						state = cols[10] and trim(cols[10]) or "review",
						lastReview = 0,
					}
				end
				-- Cloze notes with no explicit index: one card per cloze number.
				if not card.cloze and parser.hasCloze(front) then
					local seen = {}
					for idx in front:gmatch("{{c(%d+)::") do seen[tonumber(idx)] = true end
					local first = true
					for idx in pairs(seen) do
						if first then
							card.cloze = idx
							first = false
						else
							n = n + 1
							deck.cards[#deck.cards + 1] = {
								id = n, front = front, back = back, tags = card.tags, cloze = idx,
							}
						end
					end
				end
				deck.cards[#deck.cards + 1] = card
			end
		end
	end
	return deck
end

-- Device-safe media name; must match media_key() in tools/apkg2cranki.
function parser.mediaKey(name)
	name = name:gsub("%%(%x%x)", function(h) return string.char(tonumber(h, 16)) end)
	name = name:gsub("^.*/", ""):gsub("%.%w+$", "")
	name = name:gsub("[^%w_%-]+", "_")
	return name ~= "" and name or "img"
end

-- Split card text on [img:name] tokens.
-- Returns a list of { text = "..." } and { image = "key" } blocks.
function parser.splitMedia(text)
	local blocks, pos = {}, 1
	while true do
		local a, b, name = text:find("%[img:([^%]]+)%]", pos)
		local chunk = trim(text:sub(pos, (a or 0) - 1))
		if chunk ~= "" then blocks[#blocks + 1] = { text = chunk } end
		if not a then break end
		blocks[#blocks + 1] = { image = parser.mediaKey(name) }
		pos = b + 1
	end
	return blocks
end

-- Helper for tests / small strings.
function parser.parseString(s, name)
	local lines = {}
	for l in (s .. "\n"):gmatch("(.-)\n") do lines[#lines + 1] = l end
	local i = 0
	return parser.parse(function()
		i = i + 1
		return lines[i]
	end, name)
end

return parser
