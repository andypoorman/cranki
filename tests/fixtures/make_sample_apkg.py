"""Regenerate tests/fixtures/sample.apkg (legacy format) with Basic, reversed
and Cloze notes plus one image:

    uv run --with genanki --with pillow python tests/fixtures/make_sample_apkg.py
"""
import os
import tempfile
from pathlib import Path

import genanki
from PIL import Image

out = Path(__file__).resolve().parent / "sample.apkg"

basic = genanki.Model(
    1607392319, "Basic",
    fields=[{"name": "Front"}, {"name": "Back"}],
    templates=[{"name": "Card 1", "qfmt": "{{Front}}", "afmt": "{{FrontSide}}<hr id=answer>{{Back}}"}],
)
reversed_ = genanki.Model(
    1607392320, "Basic (and reversed card)",
    fields=[{"name": "Front"}, {"name": "Back"}],
    templates=[
        {"name": "Card 1", "qfmt": "{{Front}}", "afmt": "{{FrontSide}}<hr id=answer>{{Back}}"},
        {"name": "Card 2", "qfmt": "{{Back}}", "afmt": "{{FrontSide}}<hr id=answer>{{Front}}"},
    ],
)
cloze = genanki.Model(
    998877661, "Cloze", model_type=genanki.Model.CLOZE,
    fields=[{"name": "Text"}, {"name": "Back Extra"}],
    templates=[{"name": "Cloze", "qfmt": "{{cloze:Text}}", "afmt": "{{cloze:Text}}<br>{{Back Extra}}"}],
)

deck = genanki.Deck(2059400110, "Sample::Biology")
deck.add_note(genanki.Note(model=basic, guid="s1", fields=["<b>Mitochondria</b>&nbsp;function?", "Powerhouse of the cell<br>ATP synthesis"], tags=["bio", "cell"]))
deck.add_note(genanki.Note(model=basic, guid="s2", fields=['Cat picture<img src="cat.png">', "A cat"], tags=["img"]))
deck.add_note(genanki.Note(model=reversed_, guid="s3", fields=["perro", "dog"], tags=["es"]))
deck.add_note(genanki.Note(model=cloze, guid="s4", fields=["The {{c1::heart}} pumps {{c2::blood}}.", "Extra info"], tags=["cloze"]))

with tempfile.TemporaryDirectory() as tmp:
    os.chdir(tmp)
    Image.radial_gradient("L").resize((160, 100)).save("cat.png")
    pkg = genanki.Package(deck)
    pkg.media_files = ["cat.png"]
    pkg.write_to_file(out)
print("wrote", out)
