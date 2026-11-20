local fsrs = Cranki.fsrs
local DAY = 86400
local p = fsrs.newParams()
local T0 = 1700000000

describe("fsrs core formulas", function()
	it("R(S, S) == 0.9 by construction", function()
		near(fsrs.retrievability(p, 10, 10), 0.9, 1e-9)
		near(fsrs.retrievability(p, 100, 100), 0.9, 1e-9)
	end)

	it("retrievability decreases with time", function()
		local a = fsrs.retrievability(p, 1, 10)
		local b = fsrs.retrievability(p, 5, 10)
		local c = fsrs.retrievability(p, 50, 10)
		truthy(a > b and b > c)
		near(fsrs.retrievability(p, 0, 10), 1.0, 1e-9)
	end)

	it("interval at 0.9 retention equals stability", function()
		near(fsrs.intervalDays(p, 10), 10, 1e-6)
		near(fsrs.intervalDays(p, 42.5), 42.5, 1e-6)
	end)

	it("lower requested retention gives longer intervals", function()
		local p8 = fsrs.newParams({ requestRetention = 0.8 })
		truthy(fsrs.intervalDays(p8, 10) > fsrs.intervalDays(p, 10))
	end)

	it("initial stability is monotonic in grade", function()
		local s = {}
		for G = 1, 4 do s[G] = fsrs.initStability(p, G) end
		truthy(s[1] < s[2] and s[2] < s[3] and s[3] < s[4])
	end)

	it("initial difficulty decreases with grade and stays in [1,10]", function()
		local prev = 11
		for G = 1, 4 do
			local d = fsrs.initDifficulty(p, G)
			truthy(d >= 1 and d <= 10, "range")
			truthy(d < prev, "monotonic")
			prev = d
		end
	end)

	it("difficulty rises on Again and falls on Easy, clamped", function()
		local d = 5
		truthy(fsrs.nextDifficulty(p, d, fsrs.AGAIN) > d)
		truthy(fsrs.nextDifficulty(p, d, fsrs.EASY) < d)
		truthy(fsrs.nextDifficulty(p, 10, fsrs.AGAIN) <= 10)
		truthy(fsrs.nextDifficulty(p, 1, fsrs.EASY) >= 1)
	end)

	it("recall grows stability; Easy > Good > Hard", function()
		local D, S, R = 5, 10, 0.9
		local h = fsrs.stabilityAfterRecall(p, D, S, R, fsrs.HARD)
		local g = fsrs.stabilityAfterRecall(p, D, S, R, fsrs.GOOD)
		local e = fsrs.stabilityAfterRecall(p, D, S, R, fsrs.EASY)
		truthy(h > S and g > h and e > g)
	end)

	it("forgetting shrinks stability and never exceeds previous", function()
		local Sf = fsrs.stabilityAfterForget(p, 5, 100, 0.9)
		truthy(Sf < 100 and Sf > 0)
		truthy(fsrs.stabilityAfterForget(p, 1, 0.5, 0.99) <= 0.5)
	end)
end)

describe("fsrs card lifecycle", function()
	it("new card graded Good becomes review with >=1 day interval", function()
		local c, secs = fsrs.review(p, fsrs.newCard(), fsrs.GOOD, T0)
		eq(c.state, "review")
		truthy(secs >= DAY)
		eq(c.reps, 1)
		eq(c.lastReview, T0)
		near(c.stability, fsrs.initStability(p, 3))
	end)

	it("new card graded Again enters learning due in ~1 minute", function()
		local c, secs = fsrs.review(p, fsrs.newCard(), fsrs.AGAIN, T0)
		eq(c.state, "learning")
		eq(secs, 60)
	end)

	it("learning card graded Good graduates to review", function()
		local c = fsrs.review(p, fsrs.newCard(), fsrs.AGAIN, T0)
		local c2, secs = fsrs.review(p, c, fsrs.GOOD, T0 + 60)
		eq(c2.state, "review")
		truthy(secs >= DAY)
	end)

	it("review card lapsing enters relearning and counts a lapse", function()
		local c = fsrs.review(p, fsrs.newCard(), fsrs.GOOD, T0)
		local later = c.due + DAY
		local c2, secs = fsrs.review(p, c, fsrs.AGAIN, later)
		eq(c2.state, "relearning")
		eq(c2.lapses, 1)
		eq(secs, 600)
		truthy(c2.stability < c.stability)
		truthy(c2.difficulty > c.difficulty)
	end)

	it("successive Good reviews produce expanding intervals", function()
		local c = fsrs.newCard()
		local now = T0
		local prev = 0
		for _ = 1, 6 do
			local secs
			c, secs = fsrs.review(p, c, fsrs.GOOD, now)
			truthy(secs > prev, "interval should grow")
			prev = secs
			now = c.due
		end
		truthy(c.stability > 30, "after six Goods stability should be weeks+")
	end)

	it("review never mutates the input card", function()
		local c = fsrs.newCard()
		fsrs.review(p, c, fsrs.GOOD, T0)
		eq(c.state, "new")
		eq(c.reps, 0)
	end)

	it("previewIntervals returns 4 increasing-ish values for a review card", function()
		local c = fsrs.review(p, fsrs.newCard(), fsrs.GOOD, T0)
		local iv = fsrs.previewIntervals(p, c, c.due)
		eq(#iv, 4)
		truthy(iv[1] < iv[2] and iv[2] < iv[3] and iv[3] < iv[4])
	end)

	it("intervals are capped at maxIntervalDays", function()
		local pc = fsrs.newParams({ maxIntervalDays = 30 })
		local c = fsrs.newCard()
		c.state, c.stability, c.difficulty, c.lastReview = "review", 5000, 1, T0
		local _, secs = fsrs.review(pc, c, fsrs.EASY, T0 + 100 * DAY)
		truthy(secs <= 30 * DAY)
	end)
end)

describe("fsrs formatting", function()
	it("formats intervals humanely", function()
		eq(fsrs.formatInterval(60), "1m")
		eq(fsrs.formatInterval(600), "10m")
		eq(fsrs.formatInterval(3 * 3600), "3h")
		eq(fsrs.formatInterval(DAY), "1d")
		eq(fsrs.formatInterval(12 * DAY), "12d")
		eq(fsrs.formatInterval(60 * DAY), "2.0mo")
		eq(fsrs.formatInterval(730 * DAY), "2.0y")
	end)
end)
