-- Feeds a TSV produced by tools/apkg2cranki through the Lua parser.
-- Fixture generated from tests/fixtures/sample.apkg (genanki; legacy format).
local parser = Cranki.deckparser

describe("converter output round-trips through the parser", function()
	local f = io.open("tests/fixtures/sample.tsv", "r")
	if not f then
		it("fixture present", function() error("missing tests/fixtures/sample.tsv") end)
		return
	end
	local d = parser.parse(f:lines(), "x")

	it("reads deck metadata", function()
		eq(d.name, "Sample::Biology")
	end)

	it("produces one card per Anki card including reversed and cloze", function()
		eq(#d.cards, 6)
	end)

	it("decodes <br> and entities from #html:true cells", function()
		eq(d.cards[1].front, "Mitochondria function?")
		eq(d.cards[1].back, "Powerhouse of the cell\nATP synthesis")
		eq(d.cards[1].tags, "bio cell")
	end)

	it("keeps image tokens", function()
		eq(d.cards[2].front, "Cat picture[img:cat.png]")
	end)

	it("keeps cloze indices and extra text", function()
		eq(d.cards[5].cloze, 1)
		eq(d.cards[6].cloze, 2)
		eq(d.cards[5].back, "Extra info")
		local front = parser.renderCloze(d.cards[6].front, 2)
		eq(front, "The heart pumps [...].")
	end)
end)
