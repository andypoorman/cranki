# Cranki

Spaced-repetition flashcards for the [Playdate](https://play.date). Import your
Anki decks and study them with the crank.

<p>
  <img src="images/card.png" alt="Reviewing a NATO alphabet card, with Again/Hard/Good/Easy intervals" width="400">
  <img src="images/menu.png" alt="Deck list showing due and new counts per deck" width="400">
</p>

- FSRS-6 scheduling, the same algorithm modern Anki uses, with adjustable
  desired retention.
- Anki import: convert `.apkg` files with the bundled `apkg2cranki` tool, or
  copy Anki's "Notes in Plain Text" export straight onto the device. Cloze
  deletions, basic HTML, and images (dithered to 1-bit) all work.
- `--progress` carries over your Anki intervals and FSRS memory state, so you
  don't start from zero.
- Decks live on the device. Cranki works offline and needs no account.

## Controls

| Action | Input |
|---|---|
| Flip card | crank (≈¼ turn) or Ⓐ |
| Again / Hard / Good / Easy | Ⓑ / ⬅ / Ⓐ / ➡ |
| Scroll long card | ▲ ▼ or crank (after flip) |
| Back to decks | Ⓑ (before flip) |
| Deck stats | Ⓑ on the deck list |
| Import / Settings | system menu |

## Getting decks onto the Playdate

1. Convert an Anki deck: `cd tools/apkg2cranki && uv run main.py ~/Downloads/MyDeck.apkg -o out --progress`
   Or, in Anki, choose *File → Export → Notes in Plain Text* and tick
   *Include HTML*. That file works as-is.
2. Put the Playdate in Data Disk mode (*Settings → System → Reboot to Data Disk*).
3. Copy the `.tsv` files (and `media/` if present) into
   `Data/com.andypoorman.cranki/import/`.
4. Eject, open Cranki, and choose **import decks** from the system menu.
   If you re-import a deck with the same name, Cranki merges the cards and
   keeps your progress.

In the Simulator, the Data folder is `<SDK>/Disk/Data/com.andypoorman.cranki/`.

### Deck file format

Decks are tab-separated text. Lines starting with `#` hold metadata:

```
# name: Capitals
# description: optional
front<TAB>back<TAB>tags<TAB>cloze<TAB>stability<TAB>difficulty<TAB>due<TAB>reps<TAB>lapses<TAB>state
```

Only `front` and `back` are required. Cranki also reads Anki's export headers
(`#separator:tab`, `#html:true`, `#tags column:N`). It renders
`{{c1::answer::hint}}` cloze markers on the device, and a note with several
cloze indices becomes one card per index unless `cloze` is set.

## Development

```
make fonts   # copy Roobert fonts from the SDK into source/fonts (once)
make build   # pdc -> build/Cranki.pdx
make run     # open in the Playdate Simulator
make device  # pdutil install over USB
make shots   # walk the Simulator through each scene, save PNGs to build/shots
make test    # pure-Lua unit tests for the scheduler and parser (needs `lua`)
```

You need the [Playdate SDK](https://play.date/dev/) (set `PLAYDATE_SDK_PATH`
or install it to `~/Developer/PlaydateSDK`) and `uv` for the converter.

Layout:

```
source/            Playdate app (Lua)
  lib/fsrs.lua     FSRS-6, pure Lua, no SDK deps
  lib/deckparser.lua  TSV / Anki-export / cloze / HTML-strip, pure Lua
  store.lua        persistence, import, queue building
  scenes/          decklist, review, settings
  decks/           starter decks bundled in the .pdx
tests/             `lua tests/run.lua`
tools/apkg2cranki/ Python converter (uv project)
```

## Roadmap

### v1 (Catalog launch)
- [x] FSRS-6 scheduling with retention setting
- [x] TSV / Anki plain-text import over USB
- [x] Cloze rendering, HTML stripping
- [x] `apkg2cranki` converter incl. legacy + zstd/protobuf formats, progress carry-over
- [x] Images on cards (converter writes 1-bit `.pdi` files into `media/`)
- [x] Stats screen (card states, reviews per day, recall rate, due forecast)
- [ ] Flip animation + sounds
- [ ] Paste optimized FSRS parameters from Anki
- [ ] Launcher card / icon art, Catalog assets, itch.io page

### v2 (Wi-Fi)
- [ ] AnkiConnect sync over LAN: pull due cards from desktop Anki and push
      review results back with `playdate.network.http` (OS 2.7+).
- [ ] Import a deck from a user-entered URL (raw TSV).
- [ ] Curated public-domain starter deck pack.

### TODO: parse `.apkg` directly on the device
For now `.apkg` files go through the desktop converter. An `.apkg` is a ZIP
holding a SQLite database (`collection.anki21`, or zstd-compressed
`collection.anki21b` since Anki 2.1.50) plus protobuf-encoded note-type
configs. Reading one on the device would take a C extension that bundles:

1. A small DEFLATE decoder (miniz or tinfl) to unzip the archive.
2. The zstd decompressor only (`ZSTD_decompress` or the single-file
   `zstddeclib.c`), for `.anki21b` and its media files.
3. SQLite, compiled with `SQLITE_OMIT_*` to shrink it, with a custom VFS
   over `playdate->file` (or `SQLITE_OS_OTHER=1` with an in-memory image).
   Nobody has reported a working port yet. The 10 KB stack is the main
   hazard: avoid the stack-heavy `SQLITE_DEFAULT_...` paths and use
   `sqlite3_config(SQLITE_CONFIG_HEAP)` to allocate from the 16 MB external heap.
4. A protobuf reader for `CardTemplateConfig` / `NotetypeConfig` /
   `MediaEntries`, mirroring `tools/apkg2cranki/main.py:pb_fields`.

The Lua side already takes parsed decks through `Cranki.store.addParsedDeck`,
so the extension only has to produce the same `{name, cards={front, back,
tags, cloze}}` shape. AnkiWeb is out of scope: it has no API for shared decks,
and scraping it would break Catalog's "known-safe sources" rule.

## License

Cranki is released under the [MIT License](LICENSE).

Built apps bundle the Roobert fonts from the Playdate SDK, © Panic Inc.,
licensed under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/).
The fonts are copied from the SDK at build time and are not part of this
repository. Cranki is not affiliated with Anki or Panic.
