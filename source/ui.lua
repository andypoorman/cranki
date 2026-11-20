-- Shared drawing helpers: fonts, text escaping, bars, toasts.

Cranki = Cranki or {}
local ui = {}
Cranki.ui = ui

local gfx <const> = playdate.graphics

ui.W, ui.H = 400, 240
ui.TOP, ui.BOTTOM = 22, 30 -- header / footer heights

-- Fonts are copied from the SDK by `make fonts`; fall back to the system font
-- so the app still runs without them.
local function loadFont(path)
	local ok, f = pcall(gfx.font.new, path)
	if ok and f then return f end
	return nil
end

ui.fonts = {
	small = loadFont("fonts/Roobert-11-Medium") or gfx.getSystemFont(),
	medium = loadFont("fonts/Roobert-20-Medium") or gfx.getSystemFont(gfx.font.kVariantBold),
	large = loadFont("fonts/Roobert-24-Medium") or gfx.getSystemFont(gfx.font.kVariantBold),
	ui = gfx.getSystemFont(),
	uiBold = gfx.getSystemFont(gfx.font.kVariantBold),
}

function ui.cardFont()
	local size = Cranki.settings.fontSize
	if size == 1 then return ui.fonts.small end
	if size == 3 then return ui.fonts.large end
	return ui.fonts.medium
end

-- drawText treats * and _ as bold/italic markup; escape literal ones.
function ui.escape(s)
	return (s:gsub("([%*_])", "\\%1"))
end

function ui.textHeight(text, width, font)
	local _, h = gfx.getTextSizeForMaxWidth(text, width, nil, font)
	return h
end

function ui.header(left, right)
	gfx.setColor(gfx.kColorBlack)
	gfx.fillRect(0, 0, ui.W, ui.TOP)
	gfx.setImageDrawMode(gfx.kDrawModeFillWhite)
	gfx.setFont(ui.fonts.uiBold)
	gfx.drawText(ui.escape(left), 6, 4)
	if right then
		gfx.setFont(ui.fonts.ui)
		gfx.drawTextAligned(ui.escape(right), ui.W - 6, 4, kTextAlignment.right)
	end
	gfx.setImageDrawMode(gfx.kDrawModeCopy)
end

function ui.footer(text)
	gfx.setColor(gfx.kColorBlack)
	gfx.drawLine(0, ui.H - ui.BOTTOM, ui.W, ui.H - ui.BOTTOM)
	gfx.setFont(ui.fonts.ui)
	gfx.drawTextAligned(ui.escape(text), ui.W / 2, ui.H - ui.BOTTOM + 8, kTextAlignment.center)
end

-- Four grade buttons across the bottom: bold name, then button glyph and
-- interval preview. Taller than the normal footer. The glyphs only exist in
-- the regular system font, so they go on the second line.
ui.GRADE_H = 40
function ui.gradeBar(previews, labels, glyphs)
	local y = ui.H - ui.GRADE_H
	gfx.setColor(gfx.kColorBlack)
	gfx.drawLine(0, y, ui.W, y)
	local w = ui.W / 4
	for i = 1, 4 do
		local x = (i - 1) * w
		if i > 1 then gfx.drawLine(x, y, x, ui.H) end
		gfx.setFont(ui.fonts.uiBold)
		gfx.drawTextAligned(labels[i], x + w / 2, y + 2, kTextAlignment.center)
		gfx.setFont(ui.fonts.ui)
		gfx.drawTextAligned(glyphs[i] .. " " .. Cranki.fsrs.formatInterval(previews[i]),
			x + w / 2, y + 20, kTextAlignment.center)
	end
end

-- Simple list with a selection cursor. rows = { {title=, detail=}, ... }
function ui.list(rows, selected, y0, rowH)
	y0 = y0 or ui.TOP + 4
	rowH = rowH or 28
	local visible = math.floor((ui.H - y0 - 4) / rowH)
	local first = math.max(1, math.min(selected - math.floor(visible / 2), #rows - visible + 1))
	for i = first, math.min(#rows, first + visible - 1) do
		local y = y0 + (i - first) * rowH
		local row = rows[i]
		if i == selected then
			gfx.setColor(gfx.kColorBlack)
			gfx.fillRoundRect(4, y, ui.W - 8, rowH - 2, 4)
			gfx.setImageDrawMode(gfx.kDrawModeFillWhite)
		end
		gfx.setFont(ui.fonts.uiBold)
		gfx.drawText(ui.escape(row.title), 12, y + 6)
		if row.detail then
			gfx.setFont(ui.fonts.ui)
			gfx.drawTextAligned(ui.escape(row.detail), ui.W - 12, y + 6, kTextAlignment.right)
		end
		gfx.setImageDrawMode(gfx.kDrawModeCopy)
	end
end

-- ---- toast ---------------------------------------------------------------

local toastText, toastUntil = nil, 0
function ui.toast(text, ms)
	toastText = text
	toastUntil = playdate.getCurrentTimeMilliseconds() + (ms or 1800)
end

function ui.drawToast()
	if not toastText then return end
	if playdate.getCurrentTimeMilliseconds() > toastUntil then
		toastText = nil
		return
	end
	gfx.setFont(ui.fonts.uiBold)
	local w = gfx.getTextSize(toastText) + 24
	local x, y = (ui.W - w) / 2, ui.TOP + 6
	gfx.setColor(gfx.kColorWhite)
	gfx.fillRoundRect(x, y, w, 26, 6)
	gfx.setColor(gfx.kColorBlack)
	gfx.drawRoundRect(x, y, w, 26, 6)
	gfx.drawTextAligned(ui.escape(toastText), ui.W / 2, y + 6, kTextAlignment.center)
end
