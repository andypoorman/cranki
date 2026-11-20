#!/usr/bin/env python3
"""apkg2cranki — convert Anki .apkg / .colpkg decks into Cranki .tsv decks.

Usage:
    uv run main.py deck.apkg [-o OUTDIR] [--progress] [--no-media]

Outputs one <deck>.tsv per Anki deck plus a media/ folder of 1-bit Playdate images.
Copy the .tsv files (and media/) into Data/com.andypoorman.cranki/import/ on
the Playdate (Data Disk mode) and pick "import decks" from the system menu.

Handles both the legacy (collection.anki21, JSON config in `col`) and the
current (collection.anki21b, zstd + protobuf tables) package formats.
"""
from __future__ import annotations

import argparse
import html
import io
import json
import re
import sqlite3
import sys
import tempfile
import zipfile
from dataclasses import dataclass, field
from pathlib import Path

FIELD_SEP = "\x1f"


# --------------------------------------------------------------------------
# Tiny protobuf wire decoder: enough for Anki's template/notetype/media
# configs without pulling in the generated schema.
# --------------------------------------------------------------------------
def _varint(buf: bytes, i: int) -> tuple[int, int]:
    shift = result = 0
    while True:
        b = buf[i]
        i += 1
        result |= (b & 0x7F) << shift
        if not b & 0x80:
            return result, i
        shift += 7


def pb_fields(buf: bytes) -> dict[int, list]:
    """Return {field_number: [raw values]} for one protobuf message."""
    out: dict[int, list] = {}
    i = 0
    while i < len(buf):
        key, i = _varint(buf, i)
        fnum, wt = key >> 3, key & 7
        if wt == 0:
            v, i = _varint(buf, i)
        elif wt == 1:
            v, i = buf[i:i + 8], i + 8
        elif wt == 2:
            ln, i = _varint(buf, i)
            v, i = buf[i:i + ln], i + ln
        elif wt == 5:
            v, i = buf[i:i + 4], i + 4
        else:
            raise ValueError(f"unsupported wire type {wt}")
        out.setdefault(fnum, []).append(v)
    return out


def pb_str(fields: dict, n: int, default: str = "") -> str:
    v = fields.get(n)
    return v[0].decode("utf-8", "replace") if v else default


def pb_int(fields: dict, n: int, default: int = 0) -> int:
    v = fields.get(n)
    return v[0] if v else default


def maybe_zstd(data: bytes) -> bytes:
    if data[:4] == b"\x28\xb5\x2f\xfd":
        import zstandard

        return zstandard.ZstdDecompressor().stream_reader(io.BytesIO(data)).read()
    return data


# --------------------------------------------------------------------------
# Collection model
# --------------------------------------------------------------------------
@dataclass
class Template:
    ord: int
    name: str
    qfmt: str
    afmt: str


@dataclass
class Notetype:
    id: int
    name: str
    cloze: bool
    fields: list[str]
    templates: list[Template] = field(default_factory=list)


@dataclass
class Collection:
    crt: int
    decks: dict[int, str]
    notetypes: dict[int, Notetype]
    media: dict[str, str]  # archive member name -> original filename
    db: sqlite3.Connection


def open_collection(apkg: Path, workdir: Path) -> Collection:
    zf = zipfile.ZipFile(apkg)
    names = set(zf.namelist())
    if "collection.anki21b" in names:
        raw = maybe_zstd(zf.read("collection.anki21b"))
    elif "collection.anki21" in names:
        raw = zf.read("collection.anki21")
    elif "collection.anki2" in names:
        raw = zf.read("collection.anki2")
    else:
        sys.exit("no collection database found in archive")

    dbpath = workdir / "collection.sqlite"
    dbpath.write_bytes(raw)
    db = sqlite3.connect(dbpath)
    db.row_factory = sqlite3.Row

    crt = db.execute("select crt from col").fetchone()["crt"]
    tables = {r[0] for r in db.execute("select name from sqlite_master where type='table'")}

    decks: dict[int, str] = {}
    notetypes: dict[int, Notetype] = {}

    if "notetypes" in tables and db.execute("select count(*) from notetypes").fetchone()[0]:
        for r in db.execute("select id, name from decks"):
            decks[r["id"]] = r["name"].replace(FIELD_SEP, "::")
        for r in db.execute("select id, name, config from notetypes"):
            cfg = pb_fields(r["config"])
            nt = Notetype(r["id"], r["name"], pb_int(cfg, 1) == 1, [])
            for f in db.execute("select ord, name from fields where ntid=? order by ord", (r["id"],)):
                nt.fields.append(f["name"])
            for t in db.execute("select ord, name, config from templates where ntid=? order by ord", (r["id"],)):
                tc = pb_fields(t["config"])
                nt.templates.append(Template(t["ord"], t["name"], pb_str(tc, 1), pb_str(tc, 2)))
            notetypes[nt.id] = nt
    else:
        col = db.execute("select models, decks from col").fetchone()
        for did, d in json.loads(col["decks"]).items():
            decks[int(did)] = d["name"]
        for mid, m in json.loads(col["models"]).items():
            nt = Notetype(int(mid), m["name"], m.get("type") == 1,
                          [f["name"] for f in sorted(m["flds"], key=lambda f: f["ord"])])
            for t in sorted(m["tmpls"], key=lambda t: t["ord"]):
                nt.templates.append(Template(t["ord"], t["name"], t["qfmt"], t["afmt"]))
            notetypes[nt.id] = nt

    media: dict[str, str] = {}
    if "media" in names:
        mraw = zf.read("media")
        try:
            media = {k: v for k, v in json.loads(mraw.decode("utf-8")).items()}
        except (UnicodeDecodeError, json.JSONDecodeError):
            entries = pb_fields(maybe_zstd(mraw)).get(1, [])
            for idx, e in enumerate(entries):
                media[str(idx)] = pb_str(pb_fields(e), 1)

    return Collection(crt, decks, notetypes, media, db), zf


# --------------------------------------------------------------------------
# Template rendering -> plain text
# --------------------------------------------------------------------------
_COND = re.compile(r"\{\{([#^])([^}]+)\}\}(.*?)\{\{/\2\}\}", re.S)
_TAG = re.compile(r"\{\{([^}]+)\}\}")


def render(fmt: str, fields: dict[str, str], extra: dict[str, str]) -> str:
    def cond(m: re.Match) -> str:
        kind, name, body = m.group(1), m.group(2).strip(), m.group(3)
        present = bool(strip_html(fields.get(name, "")).strip())
        return body if (present if kind == "#" else not present) else ""

    prev = None
    while prev != fmt:
        prev, fmt = fmt, _COND.sub(cond, fmt)

    def tag(m: re.Match) -> str:
        spec = m.group(1).strip()
        if spec in extra:
            return extra[spec]
        *filters, name = spec.split(":")
        val = fields.get(name.strip(), "")
        for f in reversed(filters):
            f = f.strip()
            if f == "cloze":
                pass  # keep {{cN::}} markers; Cranki renders them on-device
            elif f == "kanji":
                val = re.sub(r" ?([^ \[]+)\[[^\]]*\]", r"\1", val)
            elif f == "kana":
                val = re.sub(r" ?[^ \[]+\[([^\]]*)\]", r"\1", val)
            elif f == "furigana":
                val = re.sub(r" ?([^ \[]+)\[([^\]]*)\]", r"\1(\2)", val)
            elif f in ("hint", "type", "text", "tts", "tts-voices"):
                if f == "text":
                    val = strip_html(val)
            # unknown filters: pass the field through
        return val

    return _TAG.sub(tag, fmt)


def media_key(filename: str) -> str:
    """Device-safe image name: Anki filenames can be URL-encoded or unicode."""
    from urllib.parse import unquote

    stem = Path(unquote(filename)).stem
    return re.sub(r"[^A-Za-z0-9_-]+", "_", stem) or "img"


_IMG = re.compile(r'<img[^>]*?src=["\']?([^"\'> ]+)["\']?[^>]*>', re.I)


def strip_html(s: str) -> str:
    s = re.sub(r"\[sound:[^\]]+\]", "", s)
    s = re.sub(r"<br\s*/?>", "\n", s, flags=re.I)
    s = re.sub(r"</?(div|p|tr|h[1-6])[^>]*>", "\n", s, flags=re.I)
    s = re.sub(r"<li[^>]*>", "\n- ", s, flags=re.I)
    s = re.sub(r"<hr[^>]*>", "\n---\n", s, flags=re.I)
    s = re.sub(r"<td[^>]*>", "  ", s, flags=re.I)
    s = _IMG.sub(lambda m: f"[img:{media_key(m.group(1))}]", s)
    s = re.sub(r"<style.*?</style>", "", s, flags=re.S | re.I)
    s = re.sub(r"<script.*?</script>", "", s, flags=re.S | re.I)
    s = re.sub(r"<[^>]+>", "", s)
    s = html.unescape(s)
    s = s.replace("\xa0", " ").replace("\r", "")
    s = re.sub(r"[ \t]+\n", "\n", s)
    s = re.sub(r"\n{3,}", "\n\n", s)
    return s.strip()


def tsv_cell(s: str) -> str:
    """Plain text -> single-line cell, with #html:true on the Cranki side."""
    s = s.replace("&", "&amp;").replace("<", "&lt;")
    s = s.replace("\t", "    ").replace("\n", "<br>")
    return s


# --------------------------------------------------------------------------
# Scheduling import (approximate)
# --------------------------------------------------------------------------
def sched_columns(card: sqlite3.Row, crt: int) -> list[str]:
    """Map Anki card state onto Cranki/FSRS columns.

    Prefers FSRS memory state Anki stores in cards.data ({"s":..,"d":..});
    otherwise approximates stability from the interval and difficulty from the
    SM-2 ease factor.
    """
    ctype, queue = card["type"], card["queue"]
    if ctype == 0 or queue < 0:
        return []  # new or suspended/buried: start fresh
    data = {}
    try:
        data = json.loads(card["data"] or "{}")
    except json.JSONDecodeError:
        pass
    ivl = max(1, card["ivl"]) if card["ivl"] > 0 else 1
    stability = float(data.get("s", ivl))
    if "d" in data:
        difficulty = float(data["d"])
    else:
        ease = (card["factor"] or 2500) / 1000.0
        difficulty = max(1.0, min(10.0, 1 + 9 * (2.5 - ease) / (2.5 - 1.3) * 0.5 + 4.5 - 4.5 * (ease - 2.5) / 1.5))
    if ctype == 2 and queue == 2:
        due = crt + card["due"] * 86400
        state = "review"
    elif queue == 1:
        due, state = card["due"], "learning" if ctype == 1 else "relearning"
    elif queue == 3:
        due, state = crt + card["due"] * 86400, "learning"
    else:
        due, state = crt + card["due"] * 86400, "review"
    return [f"{stability:.4f}", f"{difficulty:.4f}", str(int(due)),
            str(card["reps"]), str(card["lapses"]), state]


# --------------------------------------------------------------------------
# Media
# --------------------------------------------------------------------------
def write_pdi(im, dest: Path) -> None:
    """Write a 1-bit PIL image as a Playdate .pdi, the only image format the
    device can load at runtime (PNGs are normally compiled by pdc)."""
    import struct
    import zlib

    w, h = im.size
    stride = (w + 7) // 8
    rows = im.tobytes()  # mode "1": MSB first, rows padded to a byte, 1 = white
    cell = struct.pack("<8H", w, h, stride, 0, 0, 0, 0, 0) + rows
    cell += b"\0" * (-len(cell) % 4)
    header = b"Playdate IMG" + struct.pack("<I", 0x80000000)
    header += struct.pack("<4I", len(cell), w, h, 0)
    dest.write_bytes(header + zlib.compress(cell))


def convert_image(data: bytes, dest: Path) -> bool:
    try:
        from PIL import Image
    except ImportError:
        return False
    try:
        im = Image.open(io.BytesIO(data))
        im = im.convert("RGBA")
        bg = Image.new("RGBA", im.size, (255, 255, 255, 255))
        im = Image.alpha_composite(bg, im).convert("L")
        im.thumbnail((372, 160))
        im = im.convert("1")  # Floyd–Steinberg dither to 1-bit
        dest.parent.mkdir(parents=True, exist_ok=True)
        write_pdi(im, dest)
        return True
    except Exception as e:  # noqa: BLE001
        print(f"  skip image {dest.name}: {e}", file=sys.stderr)
        return False


# --------------------------------------------------------------------------
def safe_name(s: str) -> str:
    s = re.sub(r"[^\w\- ]+", "", s.replace("::", " - ")).strip()
    return s or "deck"


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("apkg", type=Path)
    ap.add_argument("-o", "--out", type=Path, default=Path("out"))
    ap.add_argument("--progress", action="store_true", help="carry over review scheduling from Anki")
    ap.add_argument("--no-media", action="store_true", help="skip image conversion")
    ap.add_argument("--merge-subdecks", action="store_true", help="one TSV per top-level deck")
    args = ap.parse_args()

    args.out.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory() as tmp:
        col, zf = open_collection(args.apkg, Path(tmp))
        db = col.db

        rows_by_deck: dict[str, list[list[str]]] = {}
        used_media: set[str] = set()
        skipped = 0

        q = """select c.id, c.nid, c.did, c.ord, c.type, c.queue, c.due, c.ivl, c.factor,
                      c.reps, c.lapses, c.data, n.mid, n.flds, n.tags
               from cards c join notes n on n.id = c.nid order by c.did, n.id, c.ord"""
        for card in db.execute(q):
            nt = col.notetypes.get(card["mid"])
            if not nt:
                skipped += 1
                continue
            values = card["flds"].split(FIELD_SEP)
            fields = {name: values[i] if i < len(values) else "" for i, name in enumerate(nt.fields)}
            deck_name = col.decks.get(card["did"], "Unknown")
            if args.merge_subdecks:
                deck_name = deck_name.split("::")[0]
            tags = " ".join(t for t in card["tags"].split() if t)

            if nt.cloze:
                tmpl = nt.templates[0] if nt.templates else Template(0, "", "{{cloze:Text}}", "{{Back Extra}}")
                extra = {"FrontSide": ""}
                front = strip_html(render(tmpl.qfmt, fields, extra))
                # The device re-renders the cloze text on the back, so only keep
                # whatever else the answer template shows (e.g. Back Extra).
                back_fmt = re.sub(r"\{\{cloze:[^}]+\}\}", "", tmpl.afmt)
                back = re.sub(r"^---\n", "", strip_html(render(back_fmt, fields, extra))).strip()
                cloze = str(card["ord"] + 1)
            else:
                if card["ord"] >= len(nt.templates):
                    skipped += 1
                    continue
                tmpl = nt.templates[card["ord"]]
                front_html = render(tmpl.qfmt, fields, {"FrontSide": ""})
                front = strip_html(front_html)
                back = strip_html(render(tmpl.afmt, fields, {"FrontSide": ""}))
                back = re.sub(r"^---\n", "", back).strip()
                cloze = ""
            if not front:
                skipped += 1
                continue

            for m in re.finditer(r"\[img:([^\]]+)\]", front + back):
                used_media.add(m.group(1))

            row = [tsv_cell(front), tsv_cell(back), tags, cloze]
            if args.progress:
                row += sched_columns(card, col.crt)
            rows_by_deck.setdefault(deck_name, []).append(row)

        for deck_name, rows in rows_by_deck.items():
            path = args.out / f"{safe_name(deck_name)}.tsv"
            with path.open("w", encoding="utf-8", newline="\n") as f:
                f.write(f"# name: {deck_name}\n")
                f.write(f"# description: Imported from {args.apkg.name}\n")
                f.write("#html:true\n#tags column:3\n")
                for r in rows:
                    f.write("\t".join(r) + "\n")
            print(f"{path}  ({len(rows)} cards)")

        if not args.no_media and used_media:
            by_key = {media_key(v): k for k, v in col.media.items()}
            converted = 0
            for key in sorted(used_media):
                member = by_key.get(key)
                if member is None or member not in zf.namelist():
                    continue
                data = maybe_zstd(zf.read(member))
                if convert_image(data, args.out / "media" / f"{key}.pdi"):
                    converted += 1
            print(f"media/  ({converted}/{len(used_media)} images converted to 1-bit .pdi)")

        if skipped:
            print(f"skipped {skipped} card(s) with empty fronts or unknown note types", file=sys.stderr)

        db.close()


if __name__ == "__main__":
    main()
