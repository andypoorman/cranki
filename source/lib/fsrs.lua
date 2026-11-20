-- FSRS-6 scheduler, pure Lua (no Playdate dependencies so it runs under
-- desktop Lua for tests). Reference: open-spaced-repetition/awesome-fsrs wiki.
--
-- Grades: 1 = Again, 2 = Hard, 3 = Good, 4 = Easy
-- Time is in seconds since epoch; the algorithm itself works in days.

Cranki = Cranki or {}

local fsrs = {}
Cranki.fsrs = fsrs

fsrs.AGAIN, fsrs.HARD, fsrs.GOOD, fsrs.EASY = 1, 2, 3, 4

-- Default FSRS-6 weights (21 params). Users who have optimized params in Anki
-- can paste them into settings; indices here are 1-based so w[1] == w_0.
fsrs.DEFAULT_W = {
	0.212, 1.2931, 2.3065, 8.2956, 6.4133, 0.8334, 3.0194, 0.001, 1.8722,
	0.1666, 0.796, 1.4835, 0.0614, 0.2629, 1.6483, 0.6014, 1.8729, 0.5425,
	0.0912, 0.0658, 0.1542,
}

local DAY = 86400
local MAX_INTERVAL_DAYS = 36500
local RELEARN_MINUTES = 10
local LEARN_AGAIN_MINUTES = 1

local function clamp(x, lo, hi)
	if x < lo then return lo end
	if x > hi then return hi end
	return x
end

local function w(p, i) return p.w[i + 1] end -- paper-style 0-based accessor

-- Decay factor so that R(S, S) == desired... FSRS-6 makes decay learnable (w20).
local function factor(p)
	return 0.9 ^ (-1 / w(p, 20)) - 1
end

function fsrs.newParams(opts)
	opts = opts or {}
	local p = {
		w = opts.w or fsrs.DEFAULT_W,
		requestRetention = opts.requestRetention or 0.9,
		maxIntervalDays = opts.maxIntervalDays or MAX_INTERVAL_DAYS,
	}
	assert(#p.w == 21, "FSRS-6 needs 21 weights, got " .. #p.w)
	return p
end

-- Probability of recall after t days with stability S.
function fsrs.retrievability(p, tDays, S)
	if S <= 0 then return 0 end
	return (1 + factor(p) * tDays / S) ^ (-w(p, 20))
end

-- Interval (days) at which R drops to requestRetention.
function fsrs.intervalDays(p, S)
	local r = p.requestRetention
	local I = S / factor(p) * (r ^ (-1 / w(p, 20)) - 1)
	return clamp(I, 1, p.maxIntervalDays)
end

function fsrs.initStability(p, G) return math.max(w(p, G - 1), 0.1) end

function fsrs.initDifficulty(p, G)
	return clamp(w(p, 4) - math.exp(w(p, 5) * (G - 1)) + 1, 1, 10)
end

function fsrs.nextDifficulty(p, D, G)
	local delta = -w(p, 6) * (G - 3)
	local Dp = D + delta * (10 - D) / 9 -- linear damping
	local D0easy = fsrs.initDifficulty(p, 4)
	local Dpp = w(p, 7) * D0easy + (1 - w(p, 7)) * Dp -- mean reversion
	return clamp(Dpp, 1, 10)
end

function fsrs.stabilityAfterRecall(p, D, S, R, G)
	local hard = (G == 2) and w(p, 15) or 1
	local easy = (G == 4) and w(p, 16) or 1
	local growth = math.exp(w(p, 8)) * (11 - D) * S ^ (-w(p, 9))
		* (math.exp(w(p, 10) * (1 - R)) - 1) * hard * easy
	return S * (growth + 1)
end

function fsrs.stabilityAfterForget(p, D, S, R)
	local Sf = w(p, 11) * D ^ (-w(p, 12)) * ((S + 1) ^ w(p, 13) - 1)
		* math.exp(w(p, 14) * (1 - R))
	return math.min(Sf, S)
end

-- Same-day review (learning / relearning steps).
function fsrs.stabilityShortTerm(p, S, G)
	return S * math.exp(w(p, 17) * (G - 3 + w(p, 18))) * S ^ (-w(p, 19))
end

-- Card scheduling record. Fields:
--   state: "new" | "learning" | "review" | "relearning"
--   stability, difficulty, due (epoch s), lastReview (epoch s), reps, lapses
function fsrs.newCard()
	return {
		state = "new", stability = 0, difficulty = 0, due = 0, lastReview = 0,
		reps = 0, lapses = 0,
	}
end

local function copy(c)
	local n = {}
	for k, v in pairs(c) do n[k] = v end
	return n
end

local function scheduleDays(p, c, now, S)
	local days = fsrs.intervalDays(p, S)
	days = math.floor(days + 0.5)
	if days < 1 then days = 1 end
	c.due = now + days * DAY
	c.state = "review"
	return days
end

local function scheduleMinutes(c, now, minutes, state)
	c.due = now + minutes * 60
	c.state = state
end

-- Apply a grade at time `now`. Returns the updated card (a copy) and the
-- scheduled interval in seconds, for UI display.
function fsrs.review(p, card, G, now)
	assert(G >= 1 and G <= 4, "grade must be 1..4")
	local c = copy(card)
	c.reps = c.reps + 1

	if c.state == "new" then
		c.stability = fsrs.initStability(p, G)
		c.difficulty = fsrs.initDifficulty(p, G)
		if G == fsrs.AGAIN then
			scheduleMinutes(c, now, LEARN_AGAIN_MINUTES, "learning")
		elseif G == fsrs.HARD then
			scheduleMinutes(c, now, RELEARN_MINUTES, "learning")
		else
			scheduleDays(p, c, now, c.stability)
		end

	elseif c.state == "learning" or c.state == "relearning" then
		c.stability = fsrs.stabilityShortTerm(p, c.stability, G)
		c.difficulty = fsrs.nextDifficulty(p, c.difficulty, G)
		if G == fsrs.AGAIN then
			scheduleMinutes(c, now, LEARN_AGAIN_MINUTES, c.state)
		elseif G == fsrs.HARD then
			scheduleMinutes(c, now, RELEARN_MINUTES, c.state)
		else
			scheduleDays(p, c, now, c.stability)
		end

	else -- review
		local elapsed = math.max(0, (now - c.lastReview) / DAY)
		local R = fsrs.retrievability(p, elapsed, c.stability)
		if G == fsrs.AGAIN then
			c.lapses = c.lapses + 1
			c.stability = fsrs.stabilityAfterForget(p, c.difficulty, c.stability, R)
			c.difficulty = fsrs.nextDifficulty(p, c.difficulty, G)
			scheduleMinutes(c, now, RELEARN_MINUTES, "relearning")
		else
			c.stability = fsrs.stabilityAfterRecall(p, c.difficulty, c.stability, R, G)
			c.difficulty = fsrs.nextDifficulty(p, c.difficulty, G)
			scheduleDays(p, c, now, c.stability)
		end
	end

	c.lastReview = now
	return c, c.due - now
end

-- Preview the interval each grade would give, for the grade buttons.
function fsrs.previewIntervals(p, card, now)
	local out = {}
	for G = 1, 4 do
		local _, secs = fsrs.review(p, card, G, now)
		out[G] = secs
	end
	return out
end

function fsrs.formatInterval(secs)
	if secs < 3600 then return string.format("%dm", math.max(1, math.floor(secs / 60 + 0.5))) end
	if secs < DAY then return string.format("%dh", math.floor(secs / 3600 + 0.5)) end
	local d = secs / DAY
	if d < 30 then return string.format("%dd", math.floor(d + 0.5)) end
	if d < 365 then return string.format("%.1fmo", d / 30) end
	return string.format("%.1fy", d / 365)
end

return fsrs
