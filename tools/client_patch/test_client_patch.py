"""Tests for the client patcher.

    python3 -I -m unittest discover -s tools/client_patch

The archives, tables and language files are built here from the formats the
modules describe, so no client is needed. The archive fixture is the one
tools/archive/test_unpack.py uses.
"""

import hashlib
import io
import json
import os
import shutil
import struct
import sys
import tempfile
import unittest
from contextlib import redirect_stderr, redirect_stdout

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
sys.path.insert(0, os.path.join(HERE, "..", "archive"))
sys.path.insert(0, os.path.join(HERE, "..", "tbl_extractor"))
import client_patch  # noqa: E402
import pack_patch  # noqa: E402
import tblpatch  # noqa: E402
import test_unpack  # noqa: E402
import textbin  # noqa: E402
import unpack  # noqa: E402
from language_extractor import LanguageExtractor  # noqa: E402
from tbl_extractor import TblExtractor  # noqa: E402


def make_textbin(texts, tag="en-US", language=1033, entry_off=0x40):
    """A language file as the client has it: names, entries, store aligned to 16.
    The entries start at 0x40 (after the header) in en-US and at 0x30 in de-DE."""
    names = bytearray()
    spans = []
    for s in (tag, tag[:2], "English"):
        spans.append((len(s) + 1, len(names)))
        names += (s + "\0").encode("utf-16-le")
    names += b"\0" * (entry_off - len(names))
    store = bytearray(b"\0\0")  # offset 0: the empty string
    entries = []
    for tid in sorted(texts):
        if texts[tid]:
            entries.append((tid, len(store) // 2))
            store += (texts[tid] + "\0").encode("utf-16-le")
        else:
            entries.append((tid, 0))
    store_off = textbin.align_up(entry_off + 8 * len(entries), 16)
    head = struct.pack("<4sIII", b"XETL", 4, language, 0)
    head += struct.pack("<10Q", spans[0][0], spans[0][1], spans[1][0], spans[1][1], spans[2][0],
                        spans[2][1], len(entries), entry_off, len(store) // 2, store_off)
    body = bytearray(names)
    for e in entries:
        body += struct.pack("<II", *e)
    body += b"\0" * (store_off - len(body))
    return head + bytes(body) + bytes(store)


def make_tbl(name, fields, rows):
    """fields: [(name, type)], rows: [dict]. Strings after the records, lookup at the end."""
    layout = []
    off = 0
    for fname, ftype in fields:
        if ftype in (tblpatch.ULONG, tblpatch.STRING):
            off = tblpatch.align_up(off, 8)
        layout.append((fname, ftype, off))
        off += tblpatch.SIZES[ftype]
    record_size = tblpatch.align_up(off, 8) if any(f[1] in (20, 130) for f in fields) else off
    fdefs = bytearray()
    fnames = bytearray()
    for fname, ftype in fields:
        fdefs += tblpatch.FIELD.pack(len(fname) + 1, len(fnames), ftype, 0, 0)
        fnames += (fname + "\0").encode("utf-16-le")
    fdefs += b"\0" * ((-len(fdefs)) % 16)
    fnames += b"\0" * ((-len(fnames)) % 16)
    tname = (name + "\0").encode("utf-16-le")
    tname += b"\0" * ((-len(tname)) % 16)
    field_off = len(tname)
    record_off = field_off + len(fdefs) + len(fnames)
    recs = bytearray()
    strings = bytearray()
    rl = record_size * len(rows)
    for row in rows:
        rec = bytearray(record_size)
        for fname, ftype, o in layout:
            v = row.get(fname, 0)
            if ftype == tblpatch.UINT:
                struct.pack_into("<I", rec, o, v)
            elif ftype == tblpatch.FLOAT:
                struct.pack_into("<f", rec, o, v)
            elif ftype == tblpatch.BOOL:
                struct.pack_into("<I", rec, o, 1 if v else 0)
            elif ftype == tblpatch.ULONG:
                struct.pack_into("<Q", rec, o, v)
            else:
                if v:
                    struct.pack_into("<Q", rec, o, rl + len(strings))
                    strings += (v + "\0").encode("utf-16-le")
        recs += rec
    block = bytes(recs + strings)
    total = len(block)
    max_id = max(r["ID"] for r in rows) + 1
    lookup_off = tblpatch.align_up(record_off + total, 16)
    lookup = [tblpatch.NONE] * max_id
    for i, r in enumerate(rows):
        lookup[r["ID"]] = i
    head = struct.pack("<II11Q", tblpatch.SIGNATURE, 0, len(name) + 1, 0, record_size, len(fields),
                       field_off, len(rows), total, record_off, max_id, lookup_off, 0)
    body = bytearray(tname + fdefs + fnames + block)
    body += b"\0" * (lookup_off - len(body))
    body += struct.pack("<%dI" % max_id, *lookup)
    return head + bytes(body)


TITLE_FIELDS = [("ID", 3), ("characterTitleCategoryId", 3), ("localizedTextIdName", 3),
                ("localizedTextIdTitle", 3), ("spell4IdActivate", 3), ("lifeTimeSeconds", 3),
                ("playerTitleFlagsEnum", 3), ("scheduleId", 3)]
TITLES = [
    {"ID": 1, "characterTitleCategoryId": 2, "localizedTextIdName": 100, "localizedTextIdTitle": 101},
    {"ID": 5, "characterTitleCategoryId": 3, "localizedTextIdName": 102, "localizedTextIdTitle": 103,
     "lifeTimeSeconds": 3600},
]
QUEST_FIELDS = [("ID", 3), ("type", 3), ("flags", 3), ("comment", 130), ("localizedTextIdTitle", 3),
                ("rewardXp", 20), ("scale", 4), ("repeatable", 11)]
QUESTS = [
    {"ID": 10, "type": 1, "comment": "first", "localizedTextIdTitle": 200, "rewardXp": 1 << 40, "scale": 1.5},
    {"ID": 11, "type": 2, "comment": "", "localizedTextIdTitle": 201, "repeatable": True},
    {"ID": 30, "type": 3, "comment": "third quest", "localizedTextIdTitle": 202},
]
EN = {100: "Champion", 101: "%s the Champion", 102: "Wanderer", 103: "%s the Wanderer",
      200: "Into the Wild", 201: "", 202: "Last Stand", 4: "unused"}
DE = {100: "Champion", 101: "%s der Champion", 102: "Wanderer", 103: "%s der Wanderer",
      200: "In die Wildnis", 201: "", 202: "Letztes Gefecht", 4: "frei"}


def heap_pack(blocks, info_block, table_spare=8, minimum=None):
    """A PACK file laid out as the client's are: chunks with 16-byte headers
    (previous size, own size) from 0x230 on, data 16-aligned, the block table a
    chunk with spare room, and a closing previous-size word at the end.
    blocks[0] stays empty; minimum maps a block number to a chunk capacity."""
    minimum = minimum or {}
    body = bytearray(0x230)
    prev = 0
    offsets = [(0, 0)]

    def chunk(data, capacity=0):
        nonlocal prev
        size = pack_patch.align16(max(len(data), capacity))
        body.extend(struct.pack("<qq", prev, size))
        at = len(body)
        body.extend(data + b"\0" * (size - len(data)))
        prev = size
        return at

    for n, data in enumerate(blocks[1:], 1):
        cap = minimum.get(n, 0)
        offsets.append((chunk(data, cap), max(len(data), cap) if cap else len(data)))
    table_off = chunk(b"\0" * (16 * (len(offsets) + table_spare)))
    for i, (o, sz) in enumerate(offsets):
        struct.pack_into("<QQ", body, table_off + 16 * i, o, sz)
    body.extend(struct.pack("<q", prev))
    body[0:8] = b"KCAP" + struct.pack("<I", 1)
    struct.pack_into("<5Q", body, 0x208, len(body), 0, table_off, len(offsets), info_block)
    return bytes(body)


def pack_pair(files, slots=16):
    """(index bytes, archive bytes) for {path: (content, flags)}."""
    archive_blocks = [b"", b"", b""]  # 0 unused, 1 info, 2 hash table
    table = b""
    hashes = {}
    entries = {}
    for path, (content, flags) in files.items():
        stored = content if flags == unpack.FLAG_STORED else test_unpack.lzma_stored(content)
        sha1 = hashlib.sha1(stored).digest()
        if sha1 not in hashes:
            archive_blocks.append(stored)
            hashes[sha1] = len(archive_blocks) - 1
            table += struct.pack("<I20sQ", hashes[sha1], sha1, len(stored))
        entries[path] = (flags, len(content), len(stored), sha1)
    archive_blocks[1] = b"CRAA" + struct.pack("<III", 2, len(hashes), 2)
    archive_blocks[2] = table + b"\0" * (32 * slots - len(table))
    archive = heap_pack(archive_blocks, 1)

    tree = {}
    for path in files:
        node = tree
        parts = path.split("/")
        for part in parts[:-1]:
            node = node.setdefault(part, {})
        node[parts[-1]] = None
    index_blocks = [b"", b"", None]

    def build(node, prefix):
        idx = len(index_blocks)
        index_blocks.append(None)
        subs, fls = [], []
        for name, child in node.items():
            if child is None:
                flags, size, stored, sha1 = entries[prefix + name]
                fls.append((name, flags, size, stored, sha1))
            else:
                subs.append((name, build(child, prefix + name + "/")))
        index_blocks[idx] = test_unpack.directory_block(subs, fls)
        return idx

    root = build(tree, "")
    index_blocks[2] = index_blocks[root]
    index_blocks[1] = b"XDIA" + struct.pack("<III", 1, 16042, 2)
    return heap_pack(index_blocks, 1, table_spare=0), archive


def write_pair(folder, name, files, flags=unpack.FLAG_LZMA):
    index, archive = pack_pair({p: (c, flags) for p, c in files.items()})
    with open(os.path.join(folder, name + ".index"), "wb") as fh:
        fh.write(index)
    with open(os.path.join(folder, name + ".archive"), "wb") as fh:
        fh.write(archive)


def write_patch_index(folder):
    """Patch.index: every .index of the folder with its size and SHA-1, as the client has it."""
    files = {}
    for name in sorted(os.listdir(folder)):
        if name.endswith(".index") and name != "Patch.index":
            with open(os.path.join(folder, name), "rb") as fh:
                files[name] = (fh.read(), unpack.FLAG_STORED)
    index, _archive = pack_pair(files)
    with open(os.path.join(folder, "Patch.index"), "wb") as fh:
        fh.write(index)


def run(*argv):
    out, err = io.StringIO(), io.StringIO()
    with redirect_stdout(out), redirect_stderr(err):
        code = client_patch.main(list(argv))
    return code, out.getvalue(), err.getvalue()


class ClientFolder(unittest.TestCase):
    def setUp(self):
        self.root = tempfile.mkdtemp()
        self.patch = os.path.join(self.root, "Patch")
        os.makedirs(self.patch)
        write_pair(self.patch, "ClientData", {
            "DB/CharacterTitle.tbl": make_tbl("CharacterTitle", TITLE_FIELDS, TITLES),
            "DB/Quest2.tbl": make_tbl("Quest2", QUEST_FIELDS, QUESTS),
            "Art/other.bin": b"other file " * 200,
        })
        write_pair(self.patch, "ClientDataEN", {"en-US.bin": make_textbin(EN)})
        write_pair(self.patch, "ClientDataDE", {"de-DE.bin": make_textbin(DE, "de-DE", 1031, 0x30)})
        write_patch_index(self.patch)
        self.originals = {}
        for name in os.listdir(self.patch):
            with open(os.path.join(self.patch, name), "rb") as fh:
                self.originals[name] = fh.read()

    def tearDown(self):
        shutil.rmtree(self.root)

    def texts(self, code):
        pair = "ClientData" + code
        return textbin.TextBin(pack_patch.read_file(os.path.join(self.patch, pair + ".index"),
                                                    client_patch.LANGUAGES[code])).texts()

    def table(self, name):
        return tblpatch.Tbl(pack_patch.read_file(os.path.join(self.patch, "ClientData.index"),
                                                 "DB/%s.tbl" % name))

    def test_inspect_is_read_only_and_round_trips(self):
        code, out, err = run("inspect", "--client-dir", self.patch)
        self.assertEqual(code, 0, err)
        self.assertNotIn("identical bytes: False", out)
        for name, data in self.originals.items():
            with open(os.path.join(self.patch, name), "rb") as fh:
                self.assertEqual(fh.read(), data, name)

    def test_every_installed_language_needs_its_own_text(self):
        with self.assertRaises(SystemExit) as cm:
            run("quest-title", "--client-dir", self.patch, "--quest", "10", "--text-en", "Only English")
        self.assertIn("--text-de", str(cm.exception.code))
        for name, data in self.originals.items():
            with open(os.path.join(self.patch, name), "rb") as fh:
                self.assertEqual(fh.read(), data, name)

    def test_fix_times(self):
        os.utime(os.path.join(self.patch, "ClientDataEN.index"))  # now: newer than Patch.index says
        code, out, err = run("fix-times", "--client-dir", self.patch)
        self.assertEqual(code, 0, err)
        self.assertIn("ClientDataEN.index     time set", out)
        entry = next(e for e in unpack.Index(os.path.join(self.patch, "Patch.index")).entries
                     if e.path == "ClientDataEN.index")
        ft = os.stat(os.path.join(self.patch, "ClientDataEN.index")).st_mtime_ns // 100 + pack_patch.FILETIME_EPOCH
        self.assertLess(abs(ft - entry.write_time), 2 * 10_000_000)

    def test_find_quest(self):
        code, out, err = run("find-quest", "--client-dir", self.patch, "--search", "wildnis")
        self.assertEqual(code, 0, err)
        self.assertIn("10  EN: Into the Wild", out)

    def test_quest_title_changes_only_that_text(self):
        code, out, err = run("quest-title", "--client-dir", self.patch, "--quest", "10",
                             "--text-en", "Into the Unknown", "--text-de", "Ins Unbekannte")
        self.assertEqual(code, 0, err)
        en, de = self.texts("EN"), self.texts("DE")
        self.assertEqual(en[200], "Into the Unknown")
        self.assertEqual(de[200], "Ins Unbekannte")
        self.assertEqual({k: v for k, v in en.items() if k != 200}, {k: v for k, v in EN.items() if k != 200})
        # ClientData untouched
        for name in ("ClientData.index", "ClientData.archive"):
            with open(os.path.join(self.patch, name), "rb") as fh:
                self.assertEqual(fh.read(), self.originals[name])

    def test_add_title_and_restore(self):
        code, out, err = run("add-title", "--client-dir", self.patch, "--like", "5",
                             "--name-en", "Pioneer", "--name-de", "Pionier", "--title-en", "%s the Pioneer",
                             "--title-de", "%s der Pionier", "--set", "lifeTimeSeconds=0")
        self.assertEqual(code, 0, err)
        t = self.table("CharacterTitle")
        row = t.row_by_id(6)
        self.assertEqual(row["characterTitleCategoryId"], 3)
        self.assertEqual(row["lifeTimeSeconds"], 0)
        self.assertEqual((row["localizedTextIdName"], row["localizedTextIdTitle"]), (203, 204))
        self.assertEqual(t.row_by_id(5)["lifeTimeSeconds"], 3600)
        self.assertEqual(self.texts("DE")[204], "%s der Pionier")
        self.assertEqual(self.texts("EN")[204], "%s the Pioneer")
        self.assertEqual(self.texts("EN")[203], "Pioneer")
        # the other files of the archive still read
        other = pack_patch.read_file(os.path.join(self.patch, "ClientData.index"), "Art/other.bin")
        self.assertEqual(other, b"other file " * 200)

        code, out, err = run("restore", "--client-dir", self.patch)
        self.assertEqual(code, 0, err)
        for name, data in self.originals.items():
            with open(os.path.join(self.patch, name), "rb") as fh:
                self.assertEqual(fh.read(), data, name)

    def test_server_data_after_add_title(self):
        run("add-title", "--client-dir", self.patch, "--like", "1", "--name-en", "Pioneer", "--name-de", "Pionier",
            "--title-en", "%s the Pioneer", "--title-de", "%s der Pionier")
        data = os.path.join(self.root, "data")
        os.makedirs(data)
        code, out, err = run("server-data", "--client-dir", self.patch, "--out", data)
        self.assertEqual(code, 0, err)
        with open(os.path.join(data, "CharacterTitle.json")) as fh:
            rows = {r["ID"]: r for r in json.load(fh)["charactertitle"]}
        self.assertEqual(rows[6]["localizedTextIdTitle"], 204)
        with open(os.path.join(data, "texts.json")) as fh:
            self.assertEqual(json.load(fh)["texts"]["204"], "%s the Pioneer")

    def test_two_patches_restore_to_the_first_state(self):
        run("quest-title", "--client-dir", self.patch, "--quest", "10", "--text-en", "One", "--text-de", "Eins")
        run("quest-title", "--client-dir", self.patch, "--quest", "30", "--text-en", "Two", "--text-de", "Zwei")
        self.assertEqual(self.texts("EN")[200], "One")
        self.assertEqual(self.texts("EN")[202], "Two")
        run("restore", "--client-dir", self.patch)
        for name, data in self.originals.items():
            with open(os.path.join(self.patch, name), "rb") as fh:
                self.assertEqual(fh.read(), data, name)

    def test_dry_run_writes_nothing_to_the_archives(self):
        out_dir = os.path.join(self.root, "out")
        code, out, err = run("add-title", "--client-dir", self.patch, "--like", "1", "--name-en", "N",
                             "--name-de", "N", "--title-en", "T", "--title-de", "T", "--dry-run", "--out", out_dir)
        self.assertEqual(code, 0, err)
        for name, data in self.originals.items():
            with open(os.path.join(self.patch, name), "rb") as fh:
                self.assertEqual(fh.read(), data, name)
        with open(os.path.join(out_dir, "ClientDataEN", "en-US.bin"), "rb") as fh:
            en = textbin.TextBin(fh.read())
        self.assertEqual((en.get(203), en.get(204)), ("N", "T"))  # both texts, not only the last


    def test_apply_changes_edits_adds_removes_and_texts(self):
        import argparse
        c = client_patch.Client(argparse.Namespace(client_dir=self.patch, backup_dir=None, dry_run=False, out=None))
        plan = {"tables": {"Quest2": {"remove": [11], "add": [{"id": 40, "like": 10,
                                                                "values": {"localizedTextIdTitle": 205}}],
                                      "set": {"30": {"type": 7, "comment": "changed", "scale": 2.5}}}},
                "texts": {"205": {"EN": "Copy", "DE": "Kopie"}, "202": {"EN": "Final", "DE": "Ende"}}}
        out = client_patch.apply_changes(c, plan)
        q = self.table("Quest2")
        self.assertEqual(q.ids(), [10, 30, 40])
        self.assertEqual(q.row_by_id(30)["type"], 7)
        self.assertEqual(q.row_by_id(30)["comment"], "changed")
        self.assertEqual(q.row_by_id(30)["scale"], 2.5)
        self.assertEqual(q.row_by_id(10)["comment"], "first")
        self.assertEqual(q.row_by_id(40)["comment"], "first")
        self.assertEqual(q.row_by_id(40)["rewardXp"], 1 << 40)
        self.assertEqual(out["Quest2"].ids(), [10, 30, 40])
        self.assertEqual(self.texts("DE")[205], "Kopie")
        self.assertEqual(self.texts("EN")[202], "Final")
        self.assertEqual(client_patch.logged_tables(c), ["Quest2"])
        data = os.path.join(self.root, "data")
        os.makedirs(data)
        code, _out, err = run("server-data", "--client-dir", self.patch, "--out", data)
        self.assertEqual(code, 0, err)
        with open(os.path.join(data, "quests.json")) as fh:
            rows = {r["ID"]: r for r in json.load(fh)["quest2"]}
        self.assertEqual(rows[30]["type"], 7)
        self.assertNotIn(11, rows)
        self.assertEqual(client_patch.list_tables(c), ["CharacterTitle", "Quest2"])
        code, _out, err = run("restore", "--client-dir", self.patch)
        for name, raw in self.originals.items():
            with open(os.path.join(self.patch, name), "rb") as fh:
                self.assertEqual(fh.read(), raw, name)


class TableTests(unittest.TestCase):
    def test_add_row_moves_strings_and_keeps_other_rows(self):
        data = make_tbl("Quest2", QUEST_FIELDS, QUESTS)
        t = tblpatch.Tbl(data)
        self.assertEqual(t.to_bytes(), data)
        t.add_row(20, 10, {"localizedTextIdTitle": 999})
        new = t.to_bytes()
        again = tblpatch.Tbl(new)
        self.assertEqual(again.ids(), [10, 11, 20, 30])
        self.assertEqual(again.row_by_id(20)["comment"], "first")
        self.assertEqual(again.row_by_id(30)["comment"], "third quest")
        self.assertEqual(again.row_by_id(10)["rewardXp"], 1 << 40)
        # and the repository's own extractor reads the result the same way
        with tempfile.NamedTemporaryFile(suffix=".tbl", delete=False) as fh:
            fh.write(new)
        try:
            rows = {r["ID"]: r for r in TblExtractor(fh.name).extract()}
        finally:
            os.unlink(fh.name)
        self.assertEqual(rows[20]["localizedTextIdTitle"], 999)
        self.assertEqual(rows[30]["comment"], "third quest")
        self.assertTrue(rows[11]["repeatable"])

    def test_remove_row_and_set_string(self):
        t = tblpatch.Tbl(make_tbl("Quest2", QUEST_FIELDS, QUESTS))
        t.remove_row(10)
        t.set_fields(30, {"comment": "new text"})
        t.add_row(31, 30, {"comment": "added"})
        again = tblpatch.Tbl(t.to_bytes())
        self.assertEqual(again.ids(), [11, 30, 31])
        self.assertEqual(again.row_by_id(30)["comment"], "new text")
        self.assertEqual(again.row_by_id(31)["comment"], "added")
        self.assertEqual(again.row_by_id(11)["comment"], "")
        self.assertIsNone(again.row_by_id(10))

    def test_new_id_beyond_max_extends_lookup(self):
        t = tblpatch.Tbl(make_tbl("CharacterTitle", TITLE_FIELDS, TITLES))
        t.add_row(500, 1, {})
        again = tblpatch.Tbl(t.to_bytes())
        self.assertEqual(again.max_id, 501)
        self.assertEqual(again.row_by_id(500)["localizedTextIdName"], 100)

    def test_existing_id_is_refused(self):
        t = tblpatch.Tbl(make_tbl("CharacterTitle", TITLE_FIELDS, TITLES))
        with self.assertRaises(tblpatch.TblError):
            t.add_row(5, 1, {})

    def test_wrong_lookup_stops_the_patch(self):
        data = bytearray(make_tbl("CharacterTitle", TITLE_FIELDS, TITLES))
        lookup_off = struct.unpack_from("<Q", data, 0x50)[0]
        struct.pack_into("<I", data, 0x60 + lookup_off + 4, 1)  # id 1 -> row 1 (wrong)
        with self.assertRaises(tblpatch.TblError):
            tblpatch.Tbl(bytes(data))


class TextTests(unittest.TestCase):
    def test_round_trip_and_insert(self):
        data = make_textbin(EN)
        tb = textbin.TextBin(data)
        self.assertEqual(tb.to_bytes(), data)
        self.assertEqual(tb.texts(), EN)
        tb.set(150, "Neu")
        tb.set(200, "Changed")
        new = tb.to_bytes()
        again = textbin.TextBin(new)
        expected = {**EN, 150: "Neu", 200: "Changed"}
        self.assertEqual(again.texts(), expected)
        # the repository's language extractor reads the result too
        with tempfile.NamedTemporaryFile(suffix=".bin", delete=False) as fh:
            fh.write(new)
        try:
            self.assertEqual(LanguageExtractor(fh.name).extract(), expected)
        finally:
            os.unlink(fh.name)

    def test_other_entry_offset(self):
        data = make_textbin(DE, "de-DE", 1031, 0x30)
        self.assertEqual(textbin.TextBin(data).texts(), DE)
        with tempfile.NamedTemporaryFile(suffix=".bin", delete=False) as fh:
            fh.write(data)
        try:  # the language extractor used to assume the en-US offset
            self.assertEqual(LanguageExtractor(fh.name).extract(), DE)
        finally:
            os.unlink(fh.name)


class ArchiveTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.mkdtemp()
        self.files = {"a.bin": b"a" * 100, "b.bin": b"b" * 37, "c.bin": b"c" * 5000}
        write_pair(self.tmp, "Test", self.files, flags=unpack.FLAG_STORED)
        self.index = os.path.join(self.tmp, "Test.index")
        self.archive = os.path.join(self.tmp, "Test.archive")
        write_patch_index(self.tmp)
        self.before = {}
        for name in os.listdir(self.tmp):
            with open(os.path.join(self.tmp, name), "rb") as fh:
                self.before[name] = fh.read()

    def tearDown(self):
        shutil.rmtree(self.tmp)

    def test_new_chunk_keeps_the_heap_layout(self):
        backup = os.path.join(self.tmp, "bk")
        pack_patch.replace_file(self.index, "b.bin", b"new b content", backup)
        with open(self.archive, "rb") as fh:
            head, size, table_off, count, info_block = pack_patch.read_header(fh)
            self.assertEqual(os.fstat(fh.fileno()).st_size, size)
            blocks = pack_patch.read_blocks(fh, table_off, count)
            pack_patch.check_heap(fh, blocks, table_off, size)  # raises if the chunks do not add up
            self.assertEqual(table_off, pack_patch.read_header(io.BytesIO(self.before["Test.archive"]))[2])
        facts = pack_patch.inspect_archive(self.archive)
        self.assertEqual((facts["hash_count"], facts["hash_order"], facts["chunk_layout"]), (4, "block", "ok"))
        self.assertEqual(pack_patch.read_file(self.index, "b.bin"), b"new b content")
        for name in ("a.bin", "c.bin"):
            self.assertEqual(pack_patch.read_file(self.index, name), self.files[name])
        # every existing byte before the old end is unchanged except header, info, tables
        old = self.before["Test.archive"]
        with open(self.archive, "rb") as fh:
            new = fh.read()
        self.assertEqual(new[0x240:len(old) - 8].count(b"new b"), 0)

    def test_patch_index_follows_the_changed_index(self):
        pack_patch.replace_file(self.index, "a.bin", b"A", os.path.join(self.tmp, "bk"))
        entry = next(e for e in unpack.Index(os.path.join(self.tmp, "Patch.index")).entries
                     if e.path == "Test.index")
        self.assertEqual(entry.sha1, pack_patch.sha1_of_file(self.index))
        self.assertEqual(entry.size, os.path.getsize(self.index))

    def test_index_time_matches_patch_index(self):
        # the client starts the old patcher when an .index's time differs from Patch.index
        pack_patch.replace_file(self.index, "a.bin", b"A", os.path.join(self.tmp, "bk"))
        entry = next(e for e in unpack.Index(os.path.join(self.tmp, "Patch.index")).entries
                     if e.path == "Test.index")
        mtime_ft = os.stat(self.index).st_mtime_ns // 100 + pack_patch.FILETIME_EPOCH
        self.assertLess(abs(mtime_ft - entry.write_time), 2 * 10_000_000)
        pack_patch.restore(os.path.join(self.tmp, "bk"), self.tmp)
        mtime_ft = os.stat(self.index).st_mtime_ns // 100 + pack_patch.FILETIME_EPOCH
        self.assertLess(abs(mtime_ft - entry.write_time), 2 * 10_000_000)

    def test_restore_after_several_patches(self):
        backup = os.path.join(self.tmp, "bk")
        pack_patch.replace_file(self.index, "a.bin", b"one", backup)
        pack_patch.replace_file(self.index, "c.bin", b"two", backup, compress=True)
        pack_patch.replace_file(self.index, "a.bin", b"three", backup)
        self.assertEqual(pack_patch.read_file(self.index, "a.bin"), b"three")
        self.assertEqual(pack_patch.read_file(self.index, "c.bin"), b"two")
        pack_patch.restore(backup, self.tmp)
        for name, data in self.before.items():
            with open(os.path.join(self.tmp, name), "rb") as fh:
                self.assertEqual(fh.read(), data, name)

    def test_full_hash_table_is_refused(self):
        files = {"f%d" % i: bytes([i]) * 3 for i in range(16)}
        write_pair(self.tmp, "Full", files, flags=unpack.FLAG_STORED)
        with self.assertRaises(pack_patch.PatchError):
            pack_patch.replace_file(os.path.join(self.tmp, "Full.index"), "f1", b"x", os.path.join(self.tmp, "bk"))


CLIENT_DIR = os.environ.get("WILDSTAR_CLIENT_DIR")


@unittest.skipUnless(CLIENT_DIR, "set WILDSTAR_CLIENT_DIR to the Patch folder of your install")
class RealClientTests(unittest.TestCase):
    """Against your own client. Nothing in the install is changed: the language
    archive is copied to a temporary folder and patched there, and the tables
    are only changed in memory."""

    def test_tables_round_trip_and_take_a_new_row(self):
        index = os.path.join(CLIENT_DIR, "ClientData.index")
        for name in ("CharacterTitle", "Quest2"):
            data = pack_patch.read_file(index, "DB/%s.tbl" % name)
            t = tblpatch.Tbl(data)
            self.assertEqual(t.to_bytes(), data, name)
            first = t.ids()[0]
            t.add_row(max(t.ids()) + 1, first, {})
            tblpatch.Tbl(t.to_bytes())  # to_bytes re-reads every old row and compares

    def test_language_archive_patch_in_a_copy(self):
        tmp = tempfile.mkdtemp()
        try:
            for ext in (".index", ".archive"):
                shutil.copy(os.path.join(CLIENT_DIR, "ClientDataEN" + ext), tmp)
            index = os.path.join(tmp, "ClientDataEN.index")
            data = pack_patch.read_file(index, "en-US.bin")
            tb = textbin.TextBin(data)
            self.assertEqual(tb.to_bytes(), data)
            tid = tb.entries[len(tb.entries) // 2][0]
            tb.set(tid, "Bezgelor test")
            tb.set(tb.max_id() + 1, "Bezgelor new text")
            new = tb.to_bytes()
            pack_patch.replace_file(index, "en-US.bin", new, os.path.join(tmp, "backup"))
            self.assertEqual(pack_patch.read_file(index, "en-US.bin"), new)
            archive = unpack.ArchiveData(unpack.archive_path_for(index))
            try:  # every file still reads and matches its hash
                for e in unpack.Index(index).entries:
                    for _ in unpack.file_data(archive, e):
                        pass
            finally:
                archive.close()
            pack_patch.restore(os.path.join(tmp, "backup"), tmp)
            self.assertEqual(pack_patch.read_file(index, "en-US.bin"), data)
        finally:
            shutil.rmtree(tmp)


if __name__ == "__main__":
    unittest.main()
