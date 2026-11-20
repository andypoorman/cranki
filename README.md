# Cranki

Spaced-repetition flashcards for the [Playdate](https://play.date). Import your
Anki decks, study them with the crank.

- **FSRS-6 scheduler** — the same algorithm modern Anki uses, with adjustable
  desired retention.
- **Anki import** — convert `.apkg` files with the bundled `apkg2cranki` tool,
  or drop Anki's "Notes in Plain Text" export straight onto the device.
  Cloze deletions, basic HTML, and images (dithered to 1-bit) are supported.
- **Carry over progress** — `--progress` maps your existing Anki intervals /
  FSRS memory state so you don't start from zero.
- **Offline, distraction-free** — decks live on the device; no account.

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

1. **From Anki:** `cd tools/apkg2cranki && uv run main.py ~/Downloads/MyDeck.apkg -o out --progress`
   Or in Anki: *File → Export → Notes in Plain Text*, tick *Include HTML* — that
   file works as-is.
2. Put the Playdate in Data Disk mode (*Settings → System → Reboot to Data Disk*).
3. Copy the `.tsv` files (and `media/` if present) into
   `Data/com.andypoorman.cranki/import/`.
4. Eject, open Cranki, choose **import decks** from the system menu.
   Re-importing a deck with the same name merges cards and keeps your progress.

Simulator: the Data folder is `<SDK>/Disk/Data/com.andypoorman.cranki/`.

### Deck file format

Tab-separated, `#` lines are metadata:

```
# name: Capitals
# description: optional
front<TAB>back<TAB>tags<TAB>cloze<TAB>stability<TAB>difficulty<TAB>due<TAB>reps<TAB>lapses<TAB>state
```

Only `front` and `back` are required. Anki export headers
(`#separator:tab`, `#html:true`, `#tags column:N`) are honoured.
`{{c1::answer::hint}}` cloze markers are rendered on-device; a note with
several cloze indices becomes one card per index unless `cloze` is set.

## Development

```
make fonts   # copy Roobert fonts from the SDK into source/fonts (once)
make build   # pdc -> build/Cranki.pdx
make run     # open in the Playdate Simulator
make device  # pdutil install over USB
make shots   # walk the Simulator through each scene, save PNGs to build/shots
make test    # pure-Lua unit tests for the scheduler and parser (needs `lua`)
```

Requires the [Playdate SDK](https://play.date/dev/) (set `PLAYDATE_SDK_PATH`
or install to `~/Developer/PlaydateSDK`) and `uv` for the converter.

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
- [ ] **AnkiConnect sync over LAN** — pull due cards from desktop Anki and push
      review results back using `playdate.network.http` (OS 2.7+).
- [ ] Import a deck from a user-entered URL (raw TSV).
- [ ] Curated public-domain starter deck pack.

### TODO: parse `.apkg` directly on the device
Today `.apkg` goes through the desktop converter because an `.apkg` is a ZIP
containing a SQLite database (`collection.anki21`, or zstd-compressed
`collection.anki21b` since Anki 2.1.50) plus protobuf-encoded note-type
configs. Reading that on-device means a C extension that bundles:

1. **inflate** — a small DEFLATE decoder (miniz / tinfl) to unzip the archive.
2. **zstd** — the decompressor only (`ZSTD_decompress` or the single-file
   `zstddeclib.c`), for `.anki21b` and its media files.
3. **SQLite** — compiled with `SQLITE_OMIT_*` to shrink it and a custom VFS
   over `playdate->file` (or `SQLITE_OS_OTHER=1` with an in-memory image).
   Nobody has reported a working port yet; the 10 KB stack is the main hazard
   (`SQLITE_DEFAULT_...` stack-heavy paths, `sqlite3_config(SQLITE_CONFIG_HEAP)`
   to use the 16 MB external heap).
4. A **protobuf** reader for `CardTemplateConfig` / `NotetypeConfig` /
   `MediaEntries`, mirroring `tools/apkg2cranki/main.py:pb_fields`.

The Lua side already consumes parsed decks via `Cranki.store.addParsedDeck`,
so the extension only needs to produce the same `{name, cards={front, back,
tags, cloze}}` shape. Anything AnkiWeb-related is out of scope: there is no
API for shared decks and scraping it would breach Catalog's "known-safe
sources" rule.

## Selling

Non-exclusive, so both:
- **Playdate Catalog** — [submission form](https://help.play.date/developer/submit-to-catalog/);
  75% revenue share minus Stripe fees; 1-bit 400×240 screenshots + animated
  GIF, seven art assets, signed sales agreement, Stripe Connect + tax interview.
  Apps/utilities are explicitly welcome; no generative-AI art or copy.
- **itch.io** — ship the beta here first, pay-what-you-want with a floor.
