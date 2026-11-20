local parser = Cranki.deckparser

describe("deckparser basic", function()
	it("parses name/description metadata and simple rows", function()
		local d = parser.parseString([[
# name: Capitals
# description: Countries and capitals
France	Paris	geo europe
Japan	Tokyo	geo asia
]])
		eq(d.name, "Capitals")
		eq(d.description, "Countries and capitals")
		eq(#d.cards, 2)
		eq(d.cards[1].front, "France")
		eq(d.cards[1].back, "Paris")
		eq(d.cards[1].tags, "geo europe")
		eq(d.cards[2].id, 2)
	end)

	it("skips blank lines and rows with empty front", function()
		local d = parser.parseString("a\tb\n\n\tonly back\nc\td\n")
		eq(#d.cards, 2)
	end)

	it("uses default name when none given", function()
		local d = parser.parseString("a\tb", "fallback")
		eq(d.name, "fallback")
	end)

	it("reads optional scheduling columns", function()
		local d = parser.parseString("q\ta\t\t\t12.5\t4.2\t1700000000\t7\t1\treview")
		local s = d.cards[1].sched
		truthy(s)
		near(s.stability, 12.5)
		near(s.difficulty, 4.2)
		eq(s.due, 1700000000)
		eq(s.reps, 7)
		eq(s.lapses, 1)
		eq(s.state, "review")
	end)
end)

describe("deckparser anki export headers", function()
	it("honours #html:true and strips tags", function()
		local d = parser.parseString([[
#separator:tab
#html:true
#tags column:3
<b>Hola</b><br>mundo	Hello&nbsp;world<div>again</div>	spanish
]])
		eq(#d.cards, 1)
		eq(d.cards[1].front, "Hola\nmundo")
		eq(d.cards[1].back, "Hello world\nagain")
		eq(d.cards[1].tags, "spanish")
	end)

	it("handles quoted fields", function()
		local d = parser.parseString('"say ""hi"""\tgreeting')
		eq(d.cards[1].front, 'say "hi"')
	end)
end)

describe("deckparser html", function()
	it("converts images to tokens and decodes entities", function()
		eq(parser.stripHtml('<img src="cat.png"> &amp; &#233;'), "[img:cat.png] & é")
	end)
	it("turns list items into dashes", function()
		eq(parser.stripHtml("<ul><li>one</li><li>two</li></ul>"), "- one\n- two")
	end)
end)

describe("deckparser cloze", function()
	it("renders the targeted cloze as a blank and reveals on back", function()
		local f, b = parser.renderCloze("The {{c1::mitochondria}} is the {{c2::powerhouse}}", 1)
		eq(f, "The [...] is the powerhouse")
		eq(b, "The [mitochondria] is the powerhouse")
	end)

	it("shows hints", function()
		local f = parser.renderCloze("{{c1::Paris::city}} is in France", 1)
		eq(f, "[city] is in France")
	end)

	it("expands a multi-cloze note into one card per cloze index", function()
		local d = parser.parseString("{{c1::A}} and {{c2::B}} and {{c3::C}}\textra")
		eq(#d.cards, 3)
		local seen = {}
		for _, c in ipairs(d.cards) do seen[c.cloze] = true end
		truthy(seen[1] and seen[2] and seen[3])
	end)

	it("respects an explicit cloze column", function()
		local d = parser.parseString("{{c1::A}} and {{c2::B}}\textra\t\t2")
		eq(#d.cards, 1)
		eq(d.cards[1].cloze, 2)
	end)
end)

describe("deckparser media", function()
	it("splits text and image tokens into blocks", function()
		local b = parser.splitMedia("What is this?[img:cat.png]\nA hint")
		eq(#b, 3)
		eq(b[1].text, "What is this?")
		eq(b[2].image, "cat")
		eq(b[3].text, "A hint")
	end)

	it("returns a single text block when there are no images", function()
		local b = parser.splitMedia("plain")
		eq(#b, 1)
		eq(b[1].text, "plain")
	end)

	it("normalises awkward filenames the same way as the converter", function()
		eq(parser.mediaKey("my%20cat (1).jpg"), "my_cat_1_")
		eq(parser.mediaKey("paste-abc123.png"), "paste-abc123")
	end)
end)
