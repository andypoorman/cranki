import "CoreLibs/object"
import "CoreLibs/graphics"
import "CoreLibs/timer"
import "CoreLibs/crank"

import "lib/fsrs"
import "lib/deckparser"
import "store"
import "ui"
import "scenes/decklist"
import "scenes/review"
import "scenes/settings"
import "scenes/stats"
import "devshots"

local gfx <const> = playdate.graphics

-- Playdate's epoch is 2000-01-01; everything persisted uses Unix time so the
-- desktop converter and the device agree.
local PD_EPOCH_OFFSET <const> = 946684800
function Cranki.now()
	return playdate.getSecondsSinceEpoch() + PD_EPOCH_OFFSET
end

function Cranki.today()
	local t = playdate.getTime()
	return string.format("%04d-%02d-%02d", t.year, t.month, t.day)
end

Cranki.settings = Cranki.store.loadSettings()
Cranki.params = Cranki.fsrs.newParams({
	requestRetention = Cranki.settings.retention,
	maxIntervalDays = Cranki.settings.maxInterval,
})

local scene = nil
function Cranki.setScene(s)
	scene = s
	if scene.enter then scene:enter() end
end

local menu = playdate.getSystemMenu()
menu:addMenuItem("import decks", function()
	local n = Cranki.store.importPending()
	Cranki.ui.toast(n > 0 and (n .. " deck(s) imported") or "nothing in import/")
	Cranki.setScene(Cranki.scenes.DeckList())
end)
menu:addMenuItem("settings", function()
	Cranki.setScene(Cranki.scenes.Settings())
end)

Cranki.store.ensureDirs()
Cranki.store.importPending()
Cranki.store.importBundledIfEmpty()

gfx.setBackgroundColor(gfx.kColorWhite)
Cranki.setScene(Cranki.scenes.DeckList())
Cranki.devshots.init()

function playdate.update()
	gfx.clear()
	scene:update()
	Cranki.ui.drawToast()
	playdate.timer.updateTimers()
	Cranki.devshots.tick()
end

function playdate.gameWillTerminate() Cranki.store.flush() end
function playdate.deviceWillSleep() Cranki.store.flush() end
function playdate.gameWillPause() Cranki.store.flush() end
