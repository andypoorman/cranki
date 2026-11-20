-- Minimal test runner: `lua tests/run.lua` from the repo root.
package.path = "./source/?.lua;./source/lib/?.lua;" .. package.path

local passed, failed = 0, 0
local current = ""

function describe(name, fn)
	current = name
	fn()
end

function it(name, fn)
	local ok, err = pcall(fn)
	if ok then
		passed = passed + 1
	else
		failed = failed + 1
		io.write(string.format("FAIL %s / %s\n  %s\n", current, name, tostring(err)))
	end
end

function eq(a, b, msg)
	if a ~= b then
		error(string.format("%sexpected %s, got %s", msg and (msg .. ": ") or "", tostring(b), tostring(a)), 2)
	end
end

function near(a, b, eps, msg)
	if math.abs(a - b) > (eps or 1e-6) then
		error(string.format("%sexpected ~%s, got %s", msg and (msg .. ": ") or "", tostring(b), tostring(a)), 2)
	end
end

function truthy(v, msg) if not v then error(msg or "expected truthy", 2) end end

dofile("source/lib/fsrs.lua")
dofile("source/lib/deckparser.lua")

dofile("tests/test_fsrs.lua")
dofile("tests/test_deckparser.lua")
dofile("tests/test_integration.lua")

io.write(string.format("\n%d passed, %d failed\n", passed, failed))
os.exit(failed == 0 and 0 or 1)
