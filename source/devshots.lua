-- Simulator-only: walks through the scenes and writes PNG screenshots.
-- Enable by creating Data/<bundleID>/devshots containing an absolute output
-- directory on the host. `make shots` does this.

Cranki = Cranki or {}
local devshots = {}
Cranki.devshots = devshots

local gfx <const> = playdate.graphics
local outDir = nil
local frame = 0

local function shot(name)
	playdate.simulator.writeToFile(gfx.getDisplayImage(), outDir .. "/" .. name .. ".png")
end

local steps = {
	[5] = function() shot("1-decklist") end,
	[6] = function()
		local deck = Cranki.store.loadDeck(Cranki.store.listDecks()[1].slug)
		devshots.review = Cranki.scenes.Review(deck)
		Cranki.setScene(devshots.review)
	end,
	[10] = function() shot("2-front") end,
	[11] = function() devshots.review.revealed = true end,
	[15] = function() shot("3-back") end,
	[16] = function() devshots.review:grade(Cranki.fsrs.GOOD) end,
	[20] = function() shot("4-next") end,
	[21] = function() Cranki.setScene(Cranki.scenes.Settings()) end,
	[25] = function() shot("5-settings") end,
	-- If any deck has an image card, show it revealed.
	[26] = function()
		for _, d in ipairs(Cranki.store.listDecks()) do
			local deck = Cranki.store.loadDeck(d.slug)
			for _, card in ipairs(deck.cards) do
				if card.front:find("[img:", 1, true) then
					local r = Cranki.scenes.Review(deck)
					r.queue = { card }
					r:prepareCard()
					r.revealed = true
					Cranki.setScene(r)
					return
				end
			end
		end
	end,
	[30] = function() shot("6-image") end,
	[31] = function()
		local deck = Cranki.store.loadDeck(Cranki.store.listDecks()[1].slug)
		Cranki.setScene(Cranki.scenes.Stats(deck))
	end,
	[35] = function() shot("7-stats") end,
	[36] = function()
		print("devshots done")
		Cranki.setScene(Cranki.scenes.DeckList())
	end,
}

function devshots.init()
	if not playdate.isSimulator then return end
	local f = playdate.file.open("devshots", playdate.file.kFileRead)
	if not f then return end
	outDir = f:readline()
	f:close()
	if outDir == nil or outDir == "" then outDir = nil end
end

-- Called at the end of every frame, after drawing.
function devshots.tick()
	if not outDir then return end
	frame = frame + 1
	local step = steps[frame]
	if step then
		local ok, err = pcall(step)
		if not ok then print("devshots step " .. frame .. " failed: " .. tostring(err)) end
	end
end
