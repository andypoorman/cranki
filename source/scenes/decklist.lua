Cranki = Cranki or {}
Cranki.scenes = Cranki.scenes or {}

local gfx <const> = playdate.graphics
local ui = Cranki.ui

class("DeckList", nil, Cranki.scenes).extends()

function Cranki.scenes.DeckList:init()
	self.selected = 1
end

function Cranki.scenes.DeckList:enter()
	self.decks = Cranki.store.listDecks()
	self.rows = {}
	self.loaded = {}
	for i, d in ipairs(self.decks) do
		local deck = Cranki.store.loadDeck(d.slug)
		self.loaded[i] = deck
		local c = deck and Cranki.store.counts(deck) or { due = 0, newAvailable = 0, total = 0 }
		self.rows[i] = {
			title = d.name,
			detail = string.format("%d due  %d new  /%d", c.due, c.newAvailable, c.total),
		}
	end
	if self.selected > #self.rows then self.selected = math.max(1, #self.rows) end
end

function Cranki.scenes.DeckList:update()
	ui.header("Cranki", #self.decks .. " decks")

	if #self.rows == 0 then
		gfx.setFont(ui.fonts.ui)
		gfx.drawTextInRect(
			"No decks yet.\n\nPlug in via USB (Settings > System > Reboot to Data Disk) and drop .tsv files into\nData/" ..
			playdate.metadata.bundleID .. "/import/\nthen choose *import decks* from the menu.",
			20, 50, ui.W - 40, 150, nil, nil, kTextAlignment.center)
		ui.footer("Menu: import decks")
		return
	end

	if playdate.buttonJustPressed(playdate.kButtonUp) then
		self.selected = math.max(1, self.selected - 1)
	elseif playdate.buttonJustPressed(playdate.kButtonDown) then
		self.selected = math.min(#self.rows, self.selected + 1)
	elseif playdate.buttonJustPressed(playdate.kButtonA) then
		local deck = self.loaded[self.selected]
		if deck then Cranki.setScene(Cranki.scenes.Review(deck)) end
		return
	elseif playdate.buttonJustPressed(playdate.kButtonB) then
		local deck = self.loaded[self.selected]
		if deck then Cranki.setScene(Cranki.scenes.Stats(deck)) end
		return
	end

	local crank = playdate.getCrankTicks(6)
	if crank ~= 0 then
		self.selected = math.max(1, math.min(#self.rows, self.selected + crank))
	end

	ui.list(self.rows, self.selected)

	local deck = self.loaded[self.selected]
	local streak = deck and Cranki.store.streak(deck) or 0
	ui.footer(string.format("Ⓐ study   Ⓑ stats   streak %dd", streak))
end
