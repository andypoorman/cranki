-- Persistence: decks live in Data/<bundleID>/ as JSON via playdate.datastore.
-- Import drops: Data/<bundleID>/import/*.tsv  (copied over USB in Data Disk mode)

Cranki = Cranki or {}
local store = {}
Cranki.store = store

local pdf <const> = playdate.file
local IMPORT_DIR <const> = "import"
local DONE_DIR <const> = "import/done"
local INDEX <const> = "index"
local MEDIA_IN <const> = "import/media"
local MEDIA_DIR <const> = "media"

local dirty = {} -- slug -> deck awaiting write

local function slugify(name)
	local s = name:lower():gsub("[^%w]+", "-"):gsub("^%-+", ""):gsub("%-+$", "")
	if s == "" then s = "deck" end
	return s
end

function store.ensureDirs()
	if not pdf.exists(IMPORT_DIR) then pdf.mkdir(IMPORT_DIR) end
	if not pdf.exists(DONE_DIR) then pdf.mkdir(DONE_DIR) end
	if not pdf.exists(MEDIA_DIR) then pdf.mkdir(MEDIA_DIR) end
end

-- Images converted by apkg2cranki arrive in import/media/ as .pdi files.
local function importMedia()
	if not pdf.isdir(MEDIA_IN) then return end
	for _, name in ipairs(pdf.listFiles(MEDIA_IN) or {}) do
		if name:match("%.pdi$") then
			pdf.rename(MEDIA_IN .. "/" .. name, MEDIA_DIR .. "/" .. name)
		end
	end
end

local imageCache = setmetatable({}, { __mode = "v" })
function store.loadImage(key)
	local img = imageCache[key]
	if img == nil then
		img = playdate.graphics.image.new(MEDIA_DIR .. "/" .. key) or false
		imageCache[key] = img
	end
	return img or nil
end

-- ---- settings -------------------------------------------------------------

local DEFAULT_SETTINGS = {
	retention = 0.9,
	maxInterval = 36500,
	newPerDay = 20,
	fontSize = 2, -- 1 small, 2 medium, 3 large
	crankFlip = true,
}

function store.loadSettings()
	local s = playdate.datastore.read("settings") or {}
	for k, v in pairs(DEFAULT_SETTINGS) do
		if s[k] == nil then s[k] = v end
	end
	return s
end

function store.saveSettings(s) playdate.datastore.write(s, "settings") end

-- ---- deck index -----------------------------------------------------------

function store.loadIndex()
	return playdate.datastore.read(INDEX) or { decks = {} }
end

local function saveIndex(idx) playdate.datastore.write(idx, INDEX) end

function store.listDecks()
	local idx = store.loadIndex()
	table.sort(idx.decks, function(a, b) return a.name:lower() < b.name:lower() end)
	return idx.decks
end

function store.loadDeck(slug)
	return playdate.datastore.read("deck_" .. slug)
end

function store.saveDeck(deck)
	dirty[deck.slug] = deck
end

-- Write any dirty decks. Called after each review and on pause/sleep/quit.
function store.flush()
	for slug, deck in pairs(dirty) do
		playdate.datastore.write(deck, "deck_" .. slug)
		dirty[slug] = nil
	end
end

function store.deleteDeck(slug)
	playdate.datastore.delete("deck_" .. slug)
	local idx = store.loadIndex()
	for i = #idx.decks, 1, -1 do
		if idx.decks[i].slug == slug then table.remove(idx.decks, i) end
	end
	saveIndex(idx)
end

local function uniqueSlug(idx, base)
	local slug, n = base, 1
	local taken = {}
	for _, d in ipairs(idx.decks) do taken[d.slug] = true end
	while taken[slug] do
		n = n + 1
		slug = base .. "-" .. n
	end
	return slug
end

-- Convert a parsed deck into the stored shape and register it.
-- If a deck with the same name exists, cards are merged by front text so
-- re-importing an updated TSV keeps progress.
function store.addParsedDeck(parsed)
	local idx = store.loadIndex()
	local existing
	for _, d in ipairs(idx.decks) do
		if d.name == parsed.name then existing = d end
	end

	local deck
	if existing then
		deck = store.loadDeck(existing.slug)
	end
	if not deck then
		deck = {
			slug = existing and existing.slug or uniqueSlug(idx, slugify(parsed.name)),
			name = parsed.name,
			description = parsed.description,
			cards = {},
			newToday = { date = "", count = 0 },
			days = {}, -- "YYYY-MM-DD" -> { reviews=, again= }
		}
	end

	local byKey = {}
	for _, c in ipairs(deck.cards) do byKey[c.front .. "\31" .. tostring(c.cloze or "")] = c end

	local nextId = 0
	for _, c in ipairs(deck.cards) do if c.id > nextId then nextId = c.id end end

	for _, pc in ipairs(parsed.cards) do
		local key = pc.front .. "\31" .. tostring(pc.cloze or "")
		local c = byKey[key]
		if c then
			c.back, c.tags = pc.back, pc.tags
		else
			nextId = nextId + 1
			c = {
				id = nextId, front = pc.front, back = pc.back, tags = pc.tags, cloze = pc.cloze,
				sched = Cranki.fsrs.newCard(),
			}
			if pc.sched then
				for k, v in pairs(pc.sched) do c.sched[k] = v end
			end
			deck.cards[#deck.cards + 1] = c
			byKey[key] = c
		end
	end

	playdate.datastore.write(deck, "deck_" .. deck.slug)

	if existing then
		existing.cardCount = #deck.cards
	else
		idx.decks[#idx.decks + 1] = { slug = deck.slug, name = deck.name, cardCount = #deck.cards }
	end
	saveIndex(idx)
	return deck
end

-- ---- importing ------------------------------------------------------------

local function isDeckFile(name)
	return name:match("%.tsv$") or name:match("%.txt$")
end

local function fileLines(path)
	local f = pdf.open(path, pdf.kFileRead)
	if not f then return nil end
	return function()
		local line = f:readline()
		if line == nil then
			f:close()
			return nil
		end
		return line
	end
end

function store.importFile(path, defaultName)
	local lines = fileLines(path)
	if not lines then return nil, "cannot open " .. path end
	local ok, parsed = pcall(Cranki.deckparser.parse, lines, defaultName)
	if not ok then return nil, tostring(parsed) end
	if #parsed.cards == 0 then return nil, "no cards in " .. path end
	return store.addParsedDeck(parsed)
end

-- Import every deck file in Data/import/, then move it to import/done/.
function store.importPending()
	store.ensureDirs()
	importMedia()
	local count = 0
	for _, name in ipairs(pdf.listFiles(IMPORT_DIR) or {}) do
		if isDeckFile(name) then
			local base = name:gsub("%.%w+$", "")
			local deck, err = store.importFile(IMPORT_DIR .. "/" .. name, base)
			if deck then
				count = count + 1
				pdf.rename(IMPORT_DIR .. "/" .. name, DONE_DIR .. "/" .. name)
			else
				print("import failed: " .. tostring(err))
			end
		end
	end
	return count
end

-- Starter decks ship inside the .pdx under decks/. Load them on first run.
function store.importBundledIfEmpty()
	if #store.loadIndex().decks > 0 then return end
	for _, name in ipairs(pdf.listFiles("decks") or {}) do
		if isDeckFile(name) then
			store.importFile("decks/" .. name, (name:gsub("%.%w+$", "")))
		end
	end
end

-- ---- queue building -------------------------------------------------------

local function dayKey(deck)
	local today = Cranki.today()
	if deck.newToday.date ~= today then
		deck.newToday = { date = today, count = 0 }
	end
	return today
end

function store.counts(deck)
	local now = Cranki.now()
	dayKey(deck)
	local c = { total = #deck.cards, new = 0, due = 0, learning = 0 }
	for _, card in ipairs(deck.cards) do
		local s = card.sched
		if s.state == "new" then
			c.new = c.new + 1
		elseif s.due <= now then
			c.due = c.due + 1
		end
		if s.state == "learning" or s.state == "relearning" then c.learning = c.learning + 1 end
	end
	c.newAvailable = math.max(0, math.min(c.new, Cranki.settings.newPerDay - deck.newToday.count))
	return c
end

-- Returns an ordered list of cards to study right now.
-- Learning cards within `learnAhead` seconds are pulled early when nothing
-- else is due, like Anki's learn-ahead limit.
function store.buildQueue(deck, learnAhead)
	learnAhead = learnAhead or 1200
	local now = Cranki.now()
	dayKey(deck)
	local due, new, soon = {}, {}, {}
	for _, card in ipairs(deck.cards) do
		local s = card.sched
		if s.state == "new" then
			new[#new + 1] = card
		elseif s.due <= now then
			due[#due + 1] = card
		elseif (s.state == "learning" or s.state == "relearning") and s.due <= now + learnAhead then
			soon[#soon + 1] = card
		end
	end
	table.sort(due, function(a, b) return a.sched.due < b.sched.due end)
	table.sort(soon, function(a, b) return a.sched.due < b.sched.due end)
	table.sort(new, function(a, b) return a.id < b.id end)

	local allow = math.max(0, Cranki.settings.newPerDay - deck.newToday.count)
	local queue = {}
	for _, c in ipairs(due) do queue[#queue + 1] = c end
	for i = 1, math.min(allow, #new) do queue[#queue + 1] = new[i] end
	if #queue == 0 then
		for _, c in ipairs(soon) do queue[#queue + 1] = c end
	end
	return queue
end

function store.recordReview(deck, card, grade, now)
	local wasNew = card.sched.state == "new"
	local updated, secs = Cranki.fsrs.review(Cranki.params, card.sched, grade, now)
	card.sched = updated
	local today = dayKey(deck)
	if wasNew then deck.newToday.count = deck.newToday.count + 1 end
	local d = deck.days[today] or { reviews = 0, again = 0 }
	d.reviews = d.reviews + 1
	if grade == Cranki.fsrs.AGAIN then d.again = d.again + 1 end
	deck.days[today] = d
	store.saveDeck(deck)
	store.flush()
	return secs
end

-- Consecutive days (ending today or yesterday) with at least one review.
function store.streak(deck)
	local days = {}
	for k in pairs(deck.days) do days[#days + 1] = k end
	if #days == 0 then return 0 end
	table.sort(days, function(a, b) return a > b end)
	local set = {}
	for _, k in ipairs(days) do set[k] = true end
	local t = playdate.getTime()
	local epoch = playdate.epochFromTime(t)
	local streak = 0
	-- Allow the streak to start yesterday if nothing was studied yet today.
	if not set[Cranki.today()] then epoch = epoch - 86400 end
	while true do
		local d = playdate.timeFromEpoch(epoch, 0)
		local key = string.format("%04d-%02d-%02d", d.year, d.month, d.day)
		if not set[key] then break end
		streak = streak + 1
		epoch = epoch - 86400
	end
	return streak
end
