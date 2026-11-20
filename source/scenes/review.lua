-- The study loop. Controls:
--   crank / Ⓐ      reveal answer
--   Ⓑ Again   ◀ Hard   Ⓐ Good   ▶ Easy       (after reveal)
--   ▲ ▼ or crank   scroll long cards
--   Menu           back to deck list (system menu)

Cranki = Cranki or {}
Cranki.scenes = Cranki.scenes or {}

local gfx <const> = playdate.graphics
local ui = Cranki.ui
local fsrs = Cranki.fsrs
local parser = Cranki.deckparser

local GRADE_LABELS <const> = { "Ⓑ Again", "◀ Hard", "Ⓐ Good", "▶ Easy" }
local FLIP_DEGREES <const> = 70
local MARGIN <const> = 14

class("Review", nil, Cranki.scenes).extends()

function Cranki.scenes.Review:init(deck)
	self.deck = deck
	self.queue = Cranki.store.buildQueue(deck)
	self.revealed = false
	self.scroll = 0
	self.crankAccum = 0
	self.done = 0
	self:prepareCard()
end

function Cranki.scenes.Review:current() return self.queue[1] end

function Cranki.scenes.Review:prepareCard()
	local card = self:current()
	self.revealed, self.scroll, self.crankAccum = false, 0, 0
	if not card then return end
	local front, back = card.front, card.back
	if card.cloze then
		local f, b = parser.renderCloze(card.front, card.cloze)
		front = f
		back = (b ~= "" and b or "") .. ((card.back ~= "" and ("\n\n" .. card.back)) or "")
	end
	self.frontText = ui.escape(front)
	self.backText = ui.escape(back)
	self.previews = fsrs.previewIntervals(Cranki.params, card.sched, Cranki.now())
end

function Cranki.scenes.Review:grade(G)
	local card = self:current()
	if not card then return end
	local secs = Cranki.store.recordReview(self.deck, card, G, Cranki.now())
	table.remove(self.queue, 1)
	self.done = self.done + 1
	-- Cards scheduled within the session come back around.
	if secs < 1200 then self.queue[#self.queue + 1] = card end
	-- A failed card in a short queue could show up immediately; push it back a bit.
	if #self.queue > 1 and self.queue[1] == card then
		table.remove(self.queue, 1)
		table.insert(self.queue, math.min(#self.queue + 1, 3), card)
	end
	ui.toast(fsrs.formatInterval(secs))
	self:prepareCard()
end

function Cranki.scenes.Review:handleInput()
	if playdate.buttonJustPressed(playdate.kButtonB) and not self.revealed then
		Cranki.setScene(Cranki.scenes.DeckList())
		return true
	end

	if not self.revealed then
		if playdate.buttonJustPressed(playdate.kButtonA) then
			self.revealed = true
			self.scroll = 0
		elseif Cranki.settings.crankFlip then
			local change = playdate.getCrankChange()
			self.crankAccum = self.crankAccum + math.abs(change)
			if self.crankAccum >= FLIP_DEGREES then
				self.revealed = true
				self.scroll = 0
			end
		end
	else
		if playdate.buttonJustPressed(playdate.kButtonB) then self:grade(fsrs.AGAIN)
		elseif playdate.buttonJustPressed(playdate.kButtonLeft) then self:grade(fsrs.HARD)
		elseif playdate.buttonJustPressed(playdate.kButtonA) then self:grade(fsrs.GOOD)
		elseif playdate.buttonJustPressed(playdate.kButtonRight) then self:grade(fsrs.EASY)
		else
			local change = playdate.getCrankChange()
			self.scroll = self.scroll + change * 0.6
		end
	end

	if playdate.buttonIsPressed(playdate.kButtonUp) then self.scroll = self.scroll - 4 end
	if playdate.buttonIsPressed(playdate.kButtonDown) then self.scroll = self.scroll + 4 end
	return false
end

function Cranki.scenes.Review:drawCard()
	local font = ui.cardFont()
	local width = ui.W - MARGIN * 2
	local top, bottom = ui.TOP + 8, ui.H - ui.BOTTOM - 8
	local viewH = bottom - top

	local frontH = ui.textHeight(self.frontText, width, font)
	local backH = self.revealed and ui.textHeight(self.backText, width, font) or 0
	local total = frontH + (self.revealed and (backH + 24) or 0)

	-- Center short cards; scroll tall ones.
	local maxScroll = math.max(0, total - viewH)
	self.scroll = math.max(0, math.min(maxScroll, self.scroll))
	local y = top - self.scroll
	if total < viewH then y = top + (viewH - total) / 2 end

	gfx.setClipRect(0, top, ui.W, viewH)
	gfx.setFont(font)
	gfx.drawTextInRect(self.frontText, MARGIN, y, width, frontH + 4, nil, nil, kTextAlignment.center, font)
	if self.revealed then
		local ly = y + frontH + 12
		gfx.setColor(gfx.kColorBlack)
		gfx.drawLine(ui.W / 3, ly, ui.W * 2 / 3, ly)
		gfx.drawTextInRect(self.backText, MARGIN, ly + 12, width, backH + 4, nil, nil, kTextAlignment.center, font)
	end
	gfx.clearClipRect()

	if maxScroll > 0 then
		local trackH = viewH
		local thumbH = math.max(12, trackH * viewH / total)
		local thumbY = top + (trackH - thumbH) * (self.scroll / maxScroll)
		gfx.fillRect(ui.W - 4, thumbY, 3, thumbH)
	end
end

function Cranki.scenes.Review:update()
	local card = self:current()
	if not card then
		local c = Cranki.store.counts(self.deck)
		ui.header(self.deck.name, "done")
		gfx.setFont(ui.fonts.uiBold)
		gfx.drawTextAligned("All caught up!", ui.W / 2, 80, kTextAlignment.center)
		gfx.setFont(ui.fonts.ui)
		local msg = string.format("%d reviewed this session.\n%d new cards left, %d waiting.",
			self.done, c.new - c.newAvailable, c.learning)
		gfx.drawTextInRect(msg, 40, 110, ui.W - 80, 60, nil, nil, kTextAlignment.center)
		ui.footer("Ⓑ back")
		if playdate.buttonJustPressed(playdate.kButtonB) or playdate.buttonJustPressed(playdate.kButtonA) then
			Cranki.setScene(Cranki.scenes.DeckList())
		end
		return
	end

	if self:handleInput() then return end

	local state = card.sched.state
	local tag = state == "new" and "new" or (state == "review" and "review" or "learn")
	ui.header(self.deck.name, string.format("%d left  [%s]", #self.queue, tag))
	self:drawCard()

	if self.revealed then
		ui.gradeBar(self.previews, GRADE_LABELS)
	else
		ui.footer(Cranki.settings.crankFlip and "crank or Ⓐ to flip   Ⓑ back" or "Ⓐ flip   Ⓑ back")
	end
end
