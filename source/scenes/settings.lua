Cranki = Cranki or {}
Cranki.scenes = Cranki.scenes or {}

local gfx <const> = playdate.graphics
local ui = Cranki.ui

class("Settings", nil, Cranki.scenes).extends()

local RETENTIONS <const> = { 0.7, 0.75, 0.8, 0.85, 0.9, 0.95 }
local FONT_NAMES <const> = { "small", "medium", "large" }

local function indexOf(t, v)
	for i, x in ipairs(t) do if math.abs(x - v) < 1e-9 then return i end end
	return 1
end

function Cranki.scenes.Settings:init()
	self.selected = 1
	self.items = {
		{
			title = "Desired retention",
			get = function() return string.format("%d%%", Cranki.settings.retention * 100) end,
			step = function(d)
				local i = indexOf(RETENTIONS, Cranki.settings.retention) + d
				i = math.max(1, math.min(#RETENTIONS, i))
				Cranki.settings.retention = RETENTIONS[i]
			end,
		},
		{
			title = "New cards per day",
			get = function() return tostring(Cranki.settings.newPerDay) end,
			step = function(d)
				Cranki.settings.newPerDay = math.max(0, math.min(200, Cranki.settings.newPerDay + d * 5))
			end,
		},
		{
			title = "Card text size",
			get = function() return FONT_NAMES[Cranki.settings.fontSize] end,
			step = function(d)
				Cranki.settings.fontSize = math.max(1, math.min(3, Cranki.settings.fontSize + d))
			end,
		},
		{
			title = "Crank flips card",
			get = function() return Cranki.settings.crankFlip and "on" or "off" end,
			step = function() Cranki.settings.crankFlip = not Cranki.settings.crankFlip end,
		},
	}
end

function Cranki.scenes.Settings:save()
	Cranki.store.saveSettings(Cranki.settings)
	Cranki.params = Cranki.fsrs.newParams({
		requestRetention = Cranki.settings.retention,
		maxIntervalDays = Cranki.settings.maxInterval,
	})
end

function Cranki.scenes.Settings:update()
	ui.header("Settings")

	if playdate.buttonJustPressed(playdate.kButtonUp) then
		self.selected = math.max(1, self.selected - 1)
	elseif playdate.buttonJustPressed(playdate.kButtonDown) then
		self.selected = math.min(#self.items, self.selected + 1)
	elseif playdate.buttonJustPressed(playdate.kButtonLeft) then
		self.items[self.selected].step(-1)
	elseif playdate.buttonJustPressed(playdate.kButtonRight) or playdate.buttonJustPressed(playdate.kButtonA) then
		self.items[self.selected].step(1)
	elseif playdate.buttonJustPressed(playdate.kButtonB) then
		self:save()
		Cranki.setScene(Cranki.scenes.DeckList())
		return
	end

	local rows = {}
	for i, item in ipairs(self.items) do
		rows[i] = { title = item.title, detail = "◀ " .. item.get() .. " ▶" }
	end
	ui.list(rows, self.selected)
	ui.footer("◀ ▶ change   Ⓑ save & back")
end
