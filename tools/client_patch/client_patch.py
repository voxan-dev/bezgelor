#!/usr/bin/env python3
"""Change texts and tables inside your own WildStar client.

    client_patch.py inspect     --client-dir <install>/Patch
    client_patch.py show-quest  --client-dir DIR --quest ID
    client_patch.py find-quest  --client-dir DIR --search "word"
    client_patch.py show-title  --client-dir DIR --title ID
    client_patch.py quest-title --client-dir DIR --quest ID --text-en "..." --text-de "..." --text-fr "..."
    client_patch.py set-text    --client-dir DIR --text-id ID --text-en "..." --text-de "..." --text-fr "..."
    client_patch.py add-title   --client-dir DIR --like ID [--id N]
                                --name-en "..." --name-de "..." --name-fr "..."
                                --title-en "..." --title-de "..." --title-fr "..."

Every installed language (ClientDataEN/DE/FR) needs its own text.
    client_patch.py server-data --client-dir DIR [--out <BEZGELOR_DATA_DIR>]
    client_patch.py fix-times   --client-dir DIR
    client_patch.py restore     --client-dir DIR

Every command that writes takes --dry-run (write the changed files to --out
instead of the archives) and --backup-dir (default: a folder
"bezgelor-patch-backup" next to the Patch folder). Before the first change to an
archive pair the patcher saves what it overwrites there; `restore` undoes every
change since. See README.md in this folder. Python 3 standard library only.
"""

import argparse
import json
import os
import shutil
import subprocess
import sys
import tempfile
import time

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import pack_patch  # noqa: E402
import tblpatch  # noqa: E402
import textbin  # noqa: E402

LANGUAGES = {"EN": "en-US.bin", "DE": "de-DE.bin", "FR": "fr-FR.bin"}
DATA = "ClientData"
TABLE_PATH = "DB/%s.tbl"
LOG = "patches.json"


class Client:
    def __init__(self, args):
        self.dir = args.client_dir
        if not os.path.exists(os.path.join(self.dir, DATA + ".index")):
            raise SystemExit("error: %s has no %s.index (give the Patch folder of your install)"
                             % (self.dir, DATA))
        self.backup = args.backup_dir or os.path.join(os.path.dirname(os.path.abspath(self.dir)),
                                                      "bezgelor-patch-backup")
        self.dry = getattr(args, "dry_run", False)
        self.out = getattr(args, "out", None) or os.path.join(self.backup, "dry-run")
        if self.dry:  # start from the archives, not from an earlier dry run
            for pair in [DATA] + [DATA + code for code in LANGUAGES]:
                shutil.rmtree(os.path.join(self.out, pair), ignore_errors=True)
        self.langs = [code for code in LANGUAGES
                      if os.path.exists(self.index(DATA + code))
                      and os.path.exists(self.archive(DATA + code))]

    def index(self, pair):
        return os.path.join(self.dir, pair + ".index")

    def archive(self, pair):
        return os.path.join(self.dir, pair + ".archive")

    def read(self, pair, inner):
        if self.dry:  # a dry run reads back its own earlier output, so changes add up
            done = os.path.join(self.out, pair, inner)
            if os.path.exists(done):
                return open(done, "rb").read()
        return pack_patch.read_file(self.index(pair), inner)

    def write(self, pair, inner, content):
        if self.dry:
            dest = os.path.join(self.out, pair, inner)
            os.makedirs(os.path.dirname(dest), exist_ok=True)
            with open(dest, "wb") as fh:
                fh.write(content)
            print("  dry run: wrote %s" % dest)
            return
        report = pack_patch.replace_file(self.index(pair), inner, content, self.backup)
        print("  %s/%s: %d bytes written, read back and verified" % (pair, inner, report["bytes"]))

    def table(self, name):
        return tblpatch.Tbl(self.read(DATA, TABLE_PATH % name))

    def texts(self):
        return {code: textbin.TextBin(self.read(DATA + code, LANGUAGES[code])) for code in self.langs}

    def log(self, entry):
        if self.dry:
            return
        os.makedirs(self.backup, exist_ok=True)
        path = os.path.join(self.backup, LOG)
        done = json.load(open(path)) if os.path.exists(path) else []
        entry["time"] = time.strftime("%Y-%m-%d %H:%M:%S")
        done.append(entry)
        with open(path, "w") as fh:
            json.dump(done, fh, indent=2, ensure_ascii=False)


def per_language(args, prefix, langs):
    """One text per installed language, from --<prefix>-en, --<prefix>-de, --<prefix>-fr.

    Every installed language needs its own text: a language without one would
    otherwise show another language's words."""
    out = {code: getattr(args, "%s_%s" % (prefix, code.lower()), None) for code in langs}
    missing = ["--%s-%s" % (prefix, code.lower()) for code, text in out.items() if text is None]
    if missing:
        raise SystemExit("error: installed languages %s need a text each; missing %s"
                         % (", ".join(langs), " ".join(missing)))
    return out


def show_texts(texts, text_id, label):
    for code, tb in texts.items():
        print("  %-6s %s: %r" % (label, code, tb.get(text_id)))


def cmd_inspect(args):
    c = Client(args)
    print("Patch folder: %s" % c.dir)
    print("Language archives: %s" % (", ".join(c.langs) or "none"))
    print("Backup folder: %s%s" % (c.backup, " (journals present)" if os.path.isdir(c.backup) else ""))
    for pair in [DATA] + [DATA + code for code in c.langs]:
        facts = pack_patch.inspect_archive(c.archive(pair))
        print("\n%s.archive" % pair)
        for k, v in facts.items():
            print("  %-32s %s" % (k, v))
    for code, tb in c.texts().items():
        print("\n%s: tag %r, %d texts, max id %d, store padding %d, entry offset 0x%x"
              % (LANGUAGES[code], tb.language_tag, len(tb.entries), tb.max_id(), tb.align, tb.entry_off))
        # re-serialising unchanged must give the same bytes
        same = tb.to_bytes() == tb.data
        print("  rewrite unchanged gives identical bytes: %s" % same)
    for name in ("CharacterTitle", "Quest2"):
        t = c.table(name)
        print("\n%s.tbl: %d rows, record size %d, max id %d, fields: %s"
              % (name, len(t.records), t.record_size, t.max_id, ", ".join(f[0] for f in t.fields)))
        print("  rewrite unchanged gives identical bytes: %s" % (t.to_bytes() == t.data))
    return 0


def cmd_diagnose(args):
    c = Client(args)
    patch_index = os.path.join(c.dir, "Patch.index")
    if os.path.exists(patch_index):
        print("Patch.index entries against the files on disk:")
        idx = pack_patch.unpack.Index(patch_index)
        for e in idx.entries:
            path = os.path.join(c.dir, e.path)
            if os.path.exists(path):
                real = pack_patch.sha1_of_file(path)
                print("  %-22s flags %d size %d/%d sha1 %s %s" % (
                    e.path, e.flags, e.size, os.path.getsize(path), e.sha1.hex()[:12],
                    "MATCHES the file" if real == e.sha1 else "differs (file %s)" % real.hex()[:12]))
            else:
                print("  %-22s not on disk" % e.path)
    pairs = args.pairs or ["ClientDataEN"]
    for pair in pairs:
        for ext in (".index", ".archive"):
            print("\n%s%s" % (pair, ext))
            pack_patch.diagnose_pack(os.path.join(c.dir, pair + ext))
    return 0


def cmd_show_quest(args):
    c = Client(args)
    row = c.table("Quest2").row_by_id(args.quest)
    if row is None:
        raise SystemExit("error: no quest %d" % args.quest)
    texts = c.texts()
    print("Quest %d: title text id %d" % (args.quest, row["localizedTextIdTitle"]))
    show_texts(texts, row["localizedTextIdTitle"], "title")
    return 0


def cmd_find_quest(args):
    c = Client(args)
    texts = c.texts()
    needle = args.search.lower()
    quests = c.table("Quest2")
    hits = 0
    for i in range(len(quests.records)):
        row = quests.row(i)
        names = {code: tb.get(row["localizedTextIdTitle"]) or "" for code, tb in texts.items()}
        if any(needle in n.lower() for n in names.values()):
            print("%6d  %s" % (row["ID"], "  |  ".join("%s: %s" % kv for kv in names.items())))
            hits += 1
            if hits >= 50:
                print("... (first 50 shown)")
                break
    return 0 if hits else 1


def cmd_show_title(args):
    c = Client(args)
    row = c.table("CharacterTitle").row_by_id(args.title)
    if row is None:
        raise SystemExit("error: no title %d" % args.title)
    print("CharacterTitle %d: %s" % (args.title, json.dumps(row)))
    texts = c.texts()
    show_texts(texts, row["localizedTextIdName"], "name")
    show_texts(texts, row["localizedTextIdTitle"], "title")
    return 0


def set_texts(c, changes, texts=None):
    """changes: {text id: {lang code: text}}. Each language file is read and written once."""
    texts = texts or c.texts()
    for code, tb in texts.items():
        wanted = {tid: per_lang[code] for tid, per_lang in changes.items() if per_lang.get(code) is not None}
        if not wanted:
            continue
        for tid, text in sorted(wanted.items()):
            old = tb.get(tid)
            result = tb.set(tid, text)
            print("  %s text %d %s: %r -> %r" % (code, tid, result, old, text))
        new_bytes = tb.to_bytes()
        again = textbin.TextBin(new_bytes)
        for tid, text in wanted.items():
            if again.get(tid) != text:
                raise SystemExit("error: %s does not read back text %d" % (LANGUAGES[code], tid))
        c.write(DATA + code, LANGUAGES[code], new_bytes)


def cmd_set_text(args):
    c = Client(args)
    values = per_language(args, "text", c.langs)
    set_texts(c, {args.text_id: values})
    c.log({"command": "set-text", "text_id": args.text_id, "texts": values})
    return 0


def quest_title(c, quest_id, values, quests=None, texts=None):
    """Change a quest's title; values = {lang code: text}. Returns the title's text id."""
    quests = quests or c.table("Quest2")
    row = quests.row_by_id(quest_id)
    if row is None:
        raise SystemExit("error: no quest %d" % quest_id)
    text_id = row["localizedTextIdTitle"]
    print("Quest %d, title text id %d" % (quest_id, text_id))
    set_texts(c, {text_id: values}, texts)
    c.log({"command": "quest-title", "quest": quest_id, "text_id": text_id, "texts": values})
    return text_id


def cmd_quest_title(args):
    c = Client(args)
    quest_title(c, args.quest, per_language(args, "text", c.langs))
    return 0


def add_title(c, like, names, titles, new_id=None, first_text=None, extra=None, table=None, texts=None):
    """Add a CharacterTitle copied from `like` with new texts ({lang code: text} each).

    Returns (new id, the new table as a Tbl). `table` and `texts`, when given, are
    the already loaded objects; the texts are updated in place."""
    table = table or c.table("CharacterTitle")
    template = table.row_by_id(like)
    if template is None:
        raise SystemExit("error: no CharacterTitle %d to copy" % like)
    texts = texts or c.texts()
    print("Template %d: %s" % (like, json.dumps(template)))
    show_texts(texts, template["localizedTextIdName"], "name")
    show_texts(texts, template["localizedTextIdTitle"], "title")

    new_id = new_id or max(table.ids()) + 1
    if new_id >= 1 << 14:  # title ids travel in 14 bits (ServerTitles, ServerTitleSet, ServerTitleUpdate)
        raise SystemExit("error: title id %d does not fit the 14 bits the packets carry" % new_id)
    first_text = first_text or max(tb.max_id() for tb in texts.values()) + 1
    name_id, title_id = first_text, first_text + 1
    for tb in texts.values():
        for tid in (name_id, title_id):
            if tb.get(tid) is not None:
                raise SystemExit("error: text id %d is already used" % tid)

    values = {"localizedTextIdName": name_id, "localizedTextIdTitle": title_id}
    values.update(extra or {})
    pos = table.add_row(new_id, like, values)
    print("New CharacterTitle %d (row %d): name text %d, title text %d" % (new_id, pos, name_id, title_id))
    new_table = table.to_bytes()
    result = tblpatch.Tbl(new_table)
    print("  reads back as: %s" % json.dumps(result.row_by_id(new_id)))

    set_texts(c, {name_id: names, title_id: titles}, texts)
    c.write(DATA, TABLE_PATH % "CharacterTitle", new_table)
    c.log({"command": "add-title", "title_id": new_id, "like": like, "name_text_id": name_id,
           "title_text_id": title_id, "names": names, "titles": titles})
    print("\nOn the server: extract CharacterTitle.tbl and texts again, restart, then in game:")
    print("  /c title add %d" % new_id)
    return new_id, result


def next_text_id(texts, taken=()):
    """The first text id above every language's highest one (and above `taken`)."""
    return max([tb.max_id() for tb in texts.values()] + list(taken) + [0]) + 1


def list_tables(c):
    """Names of every game table in ClientData (DB/<name>.tbl)."""
    index = pack_patch.parse_index(c.index(DATA))
    out = []
    for e in index.entries:
        path = e.path.replace("\\", "/")
        if path.lower().startswith("db/") and path.lower().endswith(".tbl") and path.count("/") == 1:
            out.append(path[3:-4])
    return sorted(out, key=str.lower)


def apply_changes(c, plan, tables=None, texts=None):
    """Apply several changes at once; each table and each language file is written once.

    plan = {"tables": {name: {"remove": [id], "add": [{"id", "like", "values"}],
                              "set": {id: {field: value}}}},
            "texts": {text id: {lang code: text}}}
    `tables` ({name: Tbl}) and `texts` are already loaded objects, when given; the texts
    are updated in place. Returns {name: Tbl} of the written tables, read back."""
    tables = dict(tables or {})
    texts = texts if texts is not None else c.texts()
    new_bytes = {}
    for name, ch in sorted(plan.get("tables", {}).items()):
        t = tables.get(name) or c.table(name)
        for rid in ch.get("remove", []):
            t.remove_row(int(rid))
            print("  %s %d removed" % (name, int(rid)))
        for a in ch.get("add", []):
            pos = t.add_row(int(a["id"]), int(a["like"]), a.get("values", {}))
            print("  %s %d added as a copy of %d (row %d)" % (name, int(a["id"]), int(a["like"]), pos))
        for rid, values in sorted(ch.get("set", {}).items(), key=lambda kv: int(kv[0])):
            if values:
                t.set_fields(int(rid), values)
                print("  %s %d: %s" % (name, int(rid), json.dumps(values, ensure_ascii=False)))
        data = t.to_bytes()
        again = tblpatch.Tbl(data)
        for rid, values in ch.get("set", {}).items():
            row = again.row_by_id(int(rid))
            for k, v in values.items():
                want = t.row_by_id(int(rid))[k]
                if row[k] != want:
                    raise SystemExit("error: %s %s field %s does not read back" % (name, rid, k))
        new_bytes[name] = data
    if plan.get("texts"):
        set_texts(c, {int(k): v for k, v in plan["texts"].items()}, texts)
    out = {}
    for name, data in sorted(new_bytes.items()):
        c.write(DATA, TABLE_PATH % name, data)
        out[name] = tblpatch.Tbl(data)
    c.log({"command": "edit", "tables": sorted(new_bytes), "plan": plan})
    return out


def logged_tables(c):
    """Every table the patch log says this tool changed (for server-data)."""
    path = os.path.join(c.backup, LOG)
    if not os.path.exists(path):
        return []
    names = set()
    for e in json.load(open(path)):
        names.update(e.get("tables", []))
        if e.get("command") == "add-title":
            names.add("CharacterTitle")
    return sorted(names)


def cmd_add_title(args):
    c = Client(args)
    names = per_language(args, "name", c.langs)
    titles = per_language(args, "title", c.langs)
    extra = {}
    for item in args.set or []:
        key, _, val = item.partition("=")
        extra[key] = val
    add_title(c, args.like, names, titles, args.id, args.text_id, extra)
    return 0


def default_data_dir():
    """Where the server reads extracted tables (BezgelorData.DataDir)."""
    xdg = os.environ.get("XDG_DATA_HOME") or os.path.join(os.path.expanduser("~"), ".local", "share")
    return os.environ.get("BEZGELOR_DATA_DIR") or os.path.join(xdg, "bezgelor", "data")


def run_tool(argv):
    """Run one of the repository's Python tools; its output goes to our stdout (the GUI's log too)."""
    done = subprocess.run([sys.executable, "-I"] + argv, capture_output=True, text=True)
    sys.stdout.write(done.stdout + done.stderr)
    if done.returncode:
        raise SystemExit("error: %s failed" % os.path.basename(argv[0]))


def cmd_server_data(args):
    """Refresh the server's copies of the patched tables and the English texts."""
    c = Client(args)
    out = args.out or default_data_dir()
    if not os.path.isdir(out):
        raise SystemExit("error: %s does not exist (pass --out <your BEZGELOR_DATA_DIR>)" % out)
    tools = os.path.join(HERE, "..", "tbl_extractor")
    with tempfile.TemporaryDirectory() as tmp:
        names = args.tables or logged_tables(c) or ["CharacterTitle"]
        print("Tables: %s" % ", ".join(names))
        tables = [t if t.endswith(".tbl") else t + ".tbl" for t in names]
        for t in tables:
            with open(os.path.join(tmp, t), "wb") as fh:
                fh.write(c.read(DATA, TABLE_PATH % t[:-4]))
        run_tool([os.path.join(tools, "extract_game_data.py"), tmp, out, "--only"] + tables)
        if "EN" in c.langs:
            lang = os.path.join(tmp, "en-US.bin")
            with open(lang, "wb") as fh:
                fh.write(c.read(DATA + "EN", LANGUAGES["EN"]))
            run_tool([os.path.join(tools, "language_extractor.py"), lang, os.path.join(out, "texts.json")])
    print("Restart the server so that it loads the new data.")
    return 0


def cmd_fix_times(args):
    """Set every .index's time to its Patch.index entry, where size and SHA-1 match."""
    c = Client(args)
    for e in pack_patch.unpack.Index(os.path.join(c.dir, pack_patch.PATCH_INDEX)).entries:
        path = os.path.join(c.dir, e.path)
        if not os.path.exists(path):
            continue
        if os.path.getsize(path) != e.size or pack_patch.sha1_of_file(path) != e.sha1:
            print("  %-22s size or SHA-1 differ from Patch.index: left alone" % e.path)
            continue
        pack_patch.sync_index_time(c.dir, path)
        print("  %-22s time set to its Patch.index entry" % e.path)
    return 0


def cmd_restore(args):
    c = Client(args)
    done = pack_patch.restore(c.backup, c.dir)
    log = os.path.join(c.backup, LOG)
    if done and os.path.exists(log):
        os.replace(log, log + ".restored-" + time.strftime("%Y%m%d-%H%M%S"))
    print("restored: %s" % ", ".join(sorted(done)) if done else "nothing to restore")
    return 0


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(dest="cmd", required=True)

    def command(name, fn, writes=False, help=None):
        p = sub.add_parser(name, help=help)
        p.add_argument("--client-dir", required=True, help="the Patch folder of your install")
        p.add_argument("--backup-dir", help="default: bezgelor-patch-backup next to the Patch folder")
        if writes:
            p.add_argument("--dry-run", action="store_true", help="write changed files to --out instead")
            p.add_argument("--out", help="output folder for --dry-run")
        p.set_defaults(fn=fn)
        return p

    def lang_texts(p, name):
        for code in LANGUAGES:
            p.add_argument("--%s-%s" % (name, code.lower()),
                           help="text for %s (needed when that language is installed)" % LANGUAGES[code])

    command("inspect", cmd_inspect, help="read-only: check that the files are as the patcher expects")
    p = command("diagnose", cmd_diagnose, help="read-only: raw layout facts of the archives")
    p.add_argument("--pairs", nargs="+", help="archive pairs to look at (default: ClientDataEN)")
    p = command("show-quest", cmd_show_quest, help="print a quest's title in every language")
    p.add_argument("--quest", type=int, required=True)
    p = command("find-quest", cmd_find_quest, help="list quests whose title contains a word")
    p.add_argument("--search", required=True)
    p = command("show-title", cmd_show_title, help="print a CharacterTitle row and its texts")
    p.add_argument("--title", type=int, required=True)
    p = command("quest-title", cmd_quest_title, writes=True, help="change the title of a quest")
    p.add_argument("--quest", type=int, required=True)
    lang_texts(p, "text")
    p = command("set-text", cmd_set_text, writes=True, help="change or add one text by id")
    p.add_argument("--text-id", type=int, required=True)
    lang_texts(p, "text")
    p = command("add-title", cmd_add_title, writes=True, help="add a new player title")
    p.add_argument("--like", type=int, required=True, help="existing CharacterTitle id to copy")
    p.add_argument("--id", type=int, help="new title id (default: highest + 1)")
    p.add_argument("--text-id", type=int, help="first new text id (default: highest + 1)")
    p.add_argument("--set", action="append", metavar="FIELD=VALUE", help="other fields of the new row")
    lang_texts(p, "name")
    lang_texts(p, "title")
    p = command("server-data", cmd_server_data, help="write the patched tables and texts for the server")
    p.add_argument("--out", help="the server's data folder (default: BEZGELOR_DATA_DIR or "
                                 "~/.local/share/bezgelor/data)")
    p.add_argument("--tables", nargs="+", help="tables to refresh (default: every table this tool changed, from its log)")
    command("fix-times", cmd_fix_times, help="set each .index's time to its entry in Patch.index")
    command("restore", cmd_restore, help="undo every patch (needs the backup folder)")

    args = ap.parse_args(argv)
    try:
        return args.fn(args)
    except (pack_patch.PatchError, tblpatch.TblError, textbin.TextBinError, OSError) as err:
        print("error: %s" % err, file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
