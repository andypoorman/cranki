-- Per-deck statistics: card states, recent activity, upcoming workload.

Cranki = Cranki or {}
Cranki.scenes = Cranki.scenes or {}

local gfx <const> = playdate.graphics
local ui = Cranki.ui
local DAY <const> = 86400
local DAYS <const> = 14

class("Stats", nil, Cranki.scenes).extends()

local function dateKey(epoch)
	local t = playdate.timeFromEpoch(epoch, 0)
	return string.format("%04d-%02d-%02d", t.year, t.month, t.day), t.day
end

function Cranki.scenes.Stats:init(deck)
	self.deck = deck
end

function Cranki.scenes.Stats:enter()
	local deck = self.deck
	local now = Cranki.now()
	local s = { new = 0, learning = 0, young = 0, mature = 0 }
	local forecast = {}
	for i = 1, DAYS do forecast[i] = 0 end

	for _, card in ipairs(deck.cards) do
		local sc = card.sched
		if sc.state == "new" then
			s.new = s.new + 1
		else
			if sc.state ~= "review" then s.learning = s.learning + 1
			elseif sc.stability >= 21 then s.mature = s.mature + 1
			else s.young = s.young + 1 end
			-- Overdue cards count as due today.
			local slot = math.max(1, math.floor((sc.due - now) / DAY) + 1)
			if slot <= DAYS then forecast[slot] = forecast[slot] + 1 end
		end
	end

	-- Local-time midnight walk for the history chart.
	local todayEpoch = playdate.epochFromTime(playdate.getTime())
	local history, labels = {}, {}
	local reviews, again = 0, 0
	for i = 1, DAYS do
		local key, dom = dateKey(todayEpoch - (DAYS - i) * DAY)
		local d = deck.days[key]
		history[i] = d and d.reviews or 0
		labels[i] = dom
		if d then
			reviews = reviews + d.reviews
			again = again + d.again
		end
	end

	self.states = s
	self.forecast = forecast
	self.history = history
	self.labels = labels
	self.reviews = reviews
	self.retention = reviews > 0 and (1 - again / reviews) or nil
	self.streak = Cranki.store.streak(deck)
end

-- Bar chart in the given rect; the last or first bar can be highlighted.
local function bars(values, x, y, w, h, highlight)
	local max = 1
	for _, v in ipairs(values) do if v > max then max = v end end
	local bw = w / #values
	gfx.setColor(gfx.kColorBlack)
	gfx.drawLine(x, y + h, x + w, y + h)
	for i, v in ipairs(values) do
		local bh = math.floor(v / max * (h - 2))
		if v > 0 and bh < 2 then bh = 2 end
		local bx = math.floor(x + (i - 1) * bw) + 1
		if i == highlight then
			gfx.fillRect(bx, y + h - bh, bw - 2, bh)
		else
			gfx.setDitherPattern(0.5)
			gfx.fillRect(bx, y + h - bh, bw - 2, bh)
			gfx.setColor(gfx.kColorBlack)
		end
	end
	return max
end

function Cranki.scenes.Stats:update()
	if playdate.buttonJustPressed(playdate.kButtonB) or playdate.buttonJustPressed(playdate.kButtonA) then
		Cranki.setScene(Cranki.scenes.DeckList())
		return
	end

	local s = self.states
	ui.header(self.deck.name, #self.deck.cards .. " cards")

	gfx.setFont(ui.fonts.ui)
	local cols = {
		{ "New", s.new }, { "Learning", s.learning }, { "Young", s.young }, { "Mature", s.mature },
	}
	for i, c in ipairs(cols) do
		local x = (i - 0.5) * ui.W / 4
		gfx.setFont(ui.fonts.uiBold)
		gfx.drawTextAligned(tostring(c[2]), x, ui.TOP + 6, kTextAlignment.center)
		gfx.setFont(ui.fonts.ui)
		gfx.drawTextAligned(c[1], x, ui.TOP + 24, kTextAlignment.center)
	end

	local chartY, chartH, chartW = 92, 60, 172
	gfx.drawText("Reviews, last " .. DAYS .. " days", 16, 70)
	local maxR = bars(self.history, 16, chartY, chartW, chartH, DAYS)
	gfx.drawText("Due, next " .. DAYS .. " days", 212, 70)
	local maxD = bars(self.forecast, 212, chartY, chartW, chartH, 1)
	gfx.drawTextAligned("max " .. maxR, 16 + chartW, chartY + chartH + 3, kTextAlignment.right)
	gfx.drawTextAligned("max " .. maxD, 212 + chartW, chartY + chartH + 3, kTextAlignment.right)
	gfx.drawText(self.reviews .. " total", 16, chartY + chartH + 3)
	gfx.drawText("today", 212, chartY + chartH + 3)

	local ret = self.retention and string.format("%d%% recalled", math.floor(self.retention * 100 + 0.5)) or "no reviews yet"
	ui.footer(string.format("%s   streak %dd   Ⓑ back", ret, self.streak))
end
