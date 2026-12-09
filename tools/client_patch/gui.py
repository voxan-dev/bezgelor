#!/usr/bin/env python3
"""A window for client_patch.py: edit quests and any client table, add player titles, undo.

    python3 tools/client_patch/gui.py            (Windows: py tools\\client_patch\\gui.py)

Python 3 standard library only (Tkinter). Every action runs the same code as the
command line tool, in the background, and writes its output to the log at the
bottom. Close the game before you apply a change.
"""

import argparse
import contextlib
import json
import os
import queue
import sys
import threading
import tkinter as tk
from tkinter import filedialog, messagebox, ttk

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import client_patch  # noqa: E402
import editors  # noqa: E402
import pack_patch  # noqa: E402
import tblpatch  # noqa: E402
import textbin  # noqa: E402

CONFIG = os.path.join(os.path.expanduser("~"), ".bezgelor-editor.json")  # profiles: client, repo, data
LANG_NAMES = {"EN": "English", "DE": "Deutsch", "FR": "Français"}
NAME = "$(self.name)"
PLACES = {"Title before the name": "{t} " + NAME, "Title after the name": NAME + " {t}",
          "Name, title": NAME + ", {t}"}


class QueueWriter:
    """File-like object that hands each line to the GUI thread."""

    def __init__(self, q):
        self.q = q
        self.buf = ""

    def write(self, s):
        self.buf += s
        while "\n" in self.buf:
            line, self.buf = self.buf.split("\n", 1)
            self.q.put(("log", line))
        return len(s)

    def flush(self):
        if self.buf:
            self.q.put(("log", self.buf))
            self.buf = ""


def gendered(male, female):
    """WildStar's gender switch: $?g/male/female/neutral; plain text when both are equal."""
    if not female or female == male:
        return male
    for part in (male, female):
        if "/" in part:
            raise SystemExit("error: a gendered text cannot contain '/'")
    return "$?g/%s/%s/%s" % (male, female, male)


def compose_title(male, female, place):
    """(name text, title text) for one language, the shape the client's titles have."""
    pattern = PLACES[place]
    if not female or female == male:
        return pattern.format(t=male), male
    return gendered(pattern.format(t=male), pattern.format(t=female)), gendered(male, female)


class App:
    def __init__(self, root):
        self.root = root
        root.title("Bezgelor editor")
        root.geometry("1200x900")
        self.q = queue.Queue()
        self.busy = False
        self.client = None
        self.texts = {}
        self.work = {}  # working copies of the loaded tables, with the pending changes in them
        self.pending = editors.Pending(self.update_pending)
        self.title_rows = []
        self.lang_widgets = []
        self._build()
        root.after(100, self._poll)

    # ------------------------------------------------------------ layout

    def _build(self):
        top = ttk.Frame(self.root, padding=8)
        top.pack(fill="x")
        top.columnconfigure(1, weight=1)
        bar = ttk.Frame(top)
        bar.grid(row=0, column=0, columnspan=3, sticky="we", pady=(0, 4))
        ttk.Label(bar, text="Profile:").pack(side="left")
        self.profile = tk.StringVar()
        self.profile_box = ttk.Combobox(bar, textvariable=self.profile, width=30)
        self.profile_box.pack(side="left", padx=4)
        self.profile_box.bind("<<ComboboxSelected>>", lambda _e: self.use_profile(self.profile.get()))
        ttk.Button(bar, text="Save profile", command=self.save_profile).pack(side="left")
        ttk.Button(bar, text="Delete profile", command=self.delete_profile).pack(side="left", padx=4)
        self.folder = tk.StringVar()
        self.repo_dir = tk.StringVar()
        self.data_dir = tk.StringVar()
        for row, (label, var) in enumerate((("Client Patch folder:", self.folder),
                                            ("Repository checkout:", self.repo_dir),
                                            ("Local data folder:", self.data_dir)), 1):
            ttk.Label(top, text=label).grid(row=row, column=0, sticky="w")
            ttk.Entry(top, textvariable=var).grid(row=row, column=1, sticky="we", padx=4, pady=1)
            ttk.Button(top, text="Browse…", command=lambda v=var: self._browse_into(v)).grid(row=row, column=2)
        self.load_btn = ttk.Button(top, text="Load client", command=self.load)
        self.load_btn.grid(row=1, column=3, padx=4)
        self.load_profiles()
        self.status = tk.StringVar(value="Choose the Patch folder of your WildStar install and press Load.")
        ttk.Label(self.root, textvariable=self.status, padding=(8, 0)).pack(fill="x")

        paned = ttk.PanedWindow(self.root, orient="vertical")
        paned.pack(fill="both", expand=True, padx=8, pady=8)
        self.tabs = ttk.Notebook(paned)
        paned.add(self.tabs, weight=4)
        self.quest_editor = editors.QuestEditor(self.tabs, self)
        self.tabs.add(self.quest_editor, text="Quests")
        self.table_editor = editors.TableEditor(self.tabs, self)
        self.tabs.add(self.table_editor, text="All tables")
        self.spawn_editor = editors.SpawnEditor(self.tabs, self)
        self.tabs.add(self.spawn_editor, text="NPCs and objects")
        self._title_tab()
        self._server_tab()
        self._tools_tab()

        logf = ttk.Frame(paned)
        paned.add(logf, weight=1)
        applybar = ttk.Frame(logf)
        applybar.pack(fill="x", pady=(0, 4))
        self.pending_label = tk.StringVar(value="No pending changes")
        ttk.Label(applybar, textvariable=self.pending_label).pack(side="left")
        ttk.Button(applybar, text="Apply to the client", command=self.apply_pending).pack(side="right")
        ttk.Button(applybar, text="Discard changes", command=self.discard_pending).pack(side="right", padx=4)
        self.with_server = tk.BooleanVar(value=True)
        ttk.Checkbutton(applybar, text="also write the server data (local data folder)",
                        variable=self.with_server).pack(side="right", padx=8)
        ttk.Button(applybar, text="Load names (creatures, items, zones)",
                   command=self.load_names).pack(side="right", padx=8)
        self.progress = ttk.Progressbar(logf, mode="indeterminate")
        self.progress.pack(fill="x")
        self.log = tk.Text(logf, height=7, wrap="word", state="disabled")
        sb = ttk.Scrollbar(logf, command=self.log.yview)
        self.log.configure(yscrollcommand=sb.set)
        sb.pack(side="right", fill="y")
        self.log.pack(fill="both", expand=True)

    def _lang_entries(self, parent, row, label, store):
        """One line per language (EN, DE, FR under each other, so none is cut off)."""
        ttk.Label(parent, text=label).grid(row=row, column=0, sticky="nw", pady=2)
        box = ttk.Frame(parent)
        box.grid(row=row, column=1, columnspan=3, sticky="we", padx=2)
        for i, code in enumerate(("EN", "DE", "FR")):
            var = tk.StringVar()
            store[code] = var
            ttk.Label(box, text=code, width=4).grid(row=i, column=0, sticky="w")
            entry = ttk.Entry(box, textvariable=var)
            entry.grid(row=i, column=1, sticky="we", pady=1)
            self.lang_widgets.append((code, entry))
        box.columnconfigure(1, weight=1)

    def _title_tab(self):
        tab = ttk.Frame(self.tabs, padding=8)
        self.tabs.add(tab, text="Player titles")
        ttk.Label(tab, text="Existing titles (the selected one is the template for a new title):").pack(anchor="w")
        form = ttk.LabelFrame(tab, text="New title", padding=8)
        form.pack(side="bottom", fill="x", pady=6)
        self.title_info = tk.StringVar(value="")
        ttk.Label(tab, textvariable=self.title_info, wraplength=900, justify="left").pack(side="bottom", anchor="w")
        self.title_list = tk.Listbox(tab, height=6)
        self.title_list.pack(fill="both", expand=True, pady=4)
        self.title_list.bind("<<ListboxSelect>>", lambda _e: self.pick_title())
        for i in range(1, 4):
            form.columnconfigure(i, weight=1)
        self.title_male = {}
        self.title_female = {}
        self._lang_entries(form, 0, "Title:", self.title_male)
        self._lang_entries(form, 1, "Female form (optional):", self.title_female)
        ttk.Label(form, text="Shown as:").grid(row=2, column=0, sticky="w")
        self.title_place = tk.StringVar(value=list(PLACES)[0])
        ttk.Combobox(form, textvariable=self.title_place, values=list(PLACES), state="readonly",
                     width=26).grid(row=2, column=1, sticky="w", padx=2)
        ttk.Label(form, text="New id (empty: next free):").grid(row=3, column=0, sticky="w")
        self.title_id = tk.StringVar()
        ttk.Entry(form, textvariable=self.title_id, width=10).grid(row=3, column=1, sticky="w", padx=2)
        self.title_timed = tk.StringVar(value="0")
        ttk.Label(form, text="Lifetime in seconds (0: permanent):").grid(row=4, column=0, sticky="w")
        ttk.Entry(form, textvariable=self.title_timed, width=10).grid(row=4, column=1, sticky="w", padx=2)
        ttk.Button(form, text="Add to the client", command=self.apply_title).grid(row=4, column=3, sticky="e")

    def _server_tab(self):
        tab = ttk.Frame(self.tabs, padding=8)
        self.tabs.add(tab, text="Server")
        ttk.Label(tab, wraplength=900, justify="left", text=(
            "The server needs the same titles as the client. This writes CharacterTitle.json and "
            "texts.json from the patched client into the server's data folder (BEZGELOR_DATA_DIR, "
            "normally ~/.local/share/bezgelor/data; from Windows a WSL folder is "
            "\\\\wsl$\\<distribution>\\home\\<user>\\.local\\share\\bezgelor\\data). Restart the server "
            "afterwards. In game, /c title add <id> grants a title and /c title set <id> wears it.")).pack(anchor="w")
        ttk.Label(tab, text="It writes into the profile's local data folder (top of the window).").pack(
            anchor="w", pady=8)
        ttk.Button(tab, text="Write server data", command=self.server_data).pack(anchor="e")

    def _tools_tab(self):
        tab = ttk.Frame(self.tabs, padding=8)
        self.tabs.add(tab, text="Check and undo")
        for label, text, fn in (
                ("Check files", "Read-only: checks that the files are as the patcher expects.", self.inspect),
                ("Fix file times", "Sets each .index's time to its entry in Patch.index. Use it when the "
                                   "launcher says 'Failed to start WildStar.exe'.", self.fix_times),
                ("Undo all changes", "Returns every patched file to its state before the first change "
                                     "(from the bezgelor-patch-backup folder).", self.restore)):
            f = ttk.Frame(tab)
            f.pack(fill="x", pady=6)
            ttk.Button(f, text=label, command=fn, width=20).pack(side="left")
            ttk.Label(f, text=text, wraplength=700, justify="left").pack(side="left", padx=8)

    # ------------------------------------------------------------ helpers

    # ------------------------------------------------------------ profiles

    def load_profiles(self):
        try:
            with open(CONFIG, encoding="utf-8") as fh:
                self.config = json.load(fh)
        except (OSError, ValueError):
            self.config = {"profiles": {}, "last": None}
        names = sorted(self.config["profiles"])
        self.profile_box["values"] = names
        last = self.config.get("last")
        if last in self.config["profiles"]:
            self.use_profile(last)
        else:
            self.profile.set("Default")
            self.folder.set(self._guess_folder())
            self.data_dir.set(client_patch.default_data_dir())

    def use_profile(self, name):
        p = self.config["profiles"].get(name)
        if not p:
            return
        self.profile.set(name)
        self.folder.set(p.get("patch", ""))
        self.repo_dir.set(p.get("repo", ""))
        self.data_dir.set(p.get("data", ""))
        self.client = None
        self.status.set("Profile %s. Press Load client to read the client files." % name) if hasattr(
            self, "status") else None

    def _write_config(self):
        tmp = CONFIG + ".tmp"
        with open(tmp, "w", encoding="utf-8") as fh:
            json.dump(self.config, fh, indent=2)
        os.replace(tmp, CONFIG)

    def save_profile(self):
        name = self.profile.get().strip() or "Default"
        self.config["profiles"][name] = {"patch": self.folder.get().strip(), "repo": self.repo_dir.get().strip(),
                                         "data": self.data_dir.get().strip()}
        self.config["last"] = name
        self._write_config()
        self.profile_box["values"] = sorted(self.config["profiles"])
        self.write_log("Profile %s saved (%s)" % (name, CONFIG))

    def delete_profile(self):
        name = self.profile.get().strip()
        if name in self.config["profiles"] and messagebox.askyesno("Delete", "Delete profile %s?" % name):
            del self.config["profiles"][name]
            if self.config.get("last") == name:
                self.config["last"] = None
            self._write_config()
            self.profile_box["values"] = sorted(self.config["profiles"])

    def _guess_folder(self):
        for p in (r"C:\Program Files (x86)\NCSOFT\WildStar\Patch", os.path.expanduser("~/WildStar/Patch")):
            if os.path.exists(os.path.join(p, "ClientData.index")):
                return p
        return ""

    def _browse_into(self, var):
        d = filedialog.askdirectory(initialdir=var.get() or None)
        if d:
            var.set(os.path.normpath(d))

    def _args(self):
        return argparse.Namespace(client_dir=self.folder.get().strip(), backup_dir=None, dry_run=False, out=None)

    def write_log(self, line):
        self.log.configure(state="normal")
        self.log.insert("end", line + "\n")
        self.log.see("end")
        self.log.configure(state="disabled")

    def run(self, title, fn, done=None):
        """Run fn() in the background with its output in the log; then done(result) in the GUI."""
        if self.busy:
            messagebox.showinfo("Busy", "Wait until the current action has finished.")
            return
        self.busy = True
        self.progress.start(12)
        self.write_log("— %s —" % title)

        def work():
            out = QueueWriter(self.q)
            result, ok = None, False
            with contextlib.redirect_stdout(out), contextlib.redirect_stderr(out):
                try:
                    result = fn()
                    ok = True
                except SystemExit as e:
                    if e.code not in (0, None):
                        print(e.code if isinstance(e.code, str) else "error (exit %s)" % e.code)
                except (pack_patch.PatchError, tblpatch.TblError, textbin.TextBinError, OSError) as e:
                    print("error: %s" % e)
                except Exception as e:  # show anything unexpected instead of dying silently
                    print("unexpected error: %r" % e)
            out.flush()
            self.q.put(("done", (ok, result, done)))

        threading.Thread(target=work, daemon=True).start()

    def _poll(self):
        try:
            while True:
                kind, payload = self.q.get_nowait()
                if kind == "log":
                    self.write_log(payload)
                else:
                    ok, result, done = payload
                    self.busy = False
                    self.progress.stop()
                    self.write_log("— %s —" % ("done" if ok else "failed"))
                    if ok and done:
                        done(result)
        except queue.Empty:
            pass
        self.root.after(100, self._poll)

    def need_loaded(self):
        if self.client is None:
            messagebox.showinfo("Not loaded", "Choose the Patch folder and press Load first.")
            return False
        return True

    def lang_values(self, store):
        values = {code: store[code].get().strip() for code in self.client.langs}
        missing = [LANG_NAMES[c] for c, v in values.items() if not v]
        if missing:
            messagebox.showwarning("Text missing", "Every installed language needs a text: " + ", ".join(missing))
            return None
        return values

    # ------------------------------------------------------------ actions

    def load(self):
        args = self._args()
        if self.config.get("last") != self.profile.get() and self.profile.get() in self.config["profiles"]:
            self.config["last"] = self.profile.get()
            self._write_config()

        def fn():
            c = client_patch.Client(args)
            print("Languages: %s" % ", ".join(c.langs))
            print("Reading language files and tables…")
            texts = c.texts()
            work = {}
            for name in ("Quest2", "QuestObjective", "Quest2Reward", "CharacterTitle"):
                try:
                    work[name] = c.table(name)
                except pack_patch.PatchError as e:
                    print("  %s: %s" % (name, e))
            names = client_patch.list_tables(c)
            print("%d quests, %d titles, %d tables in the client" % (
                len(work["Quest2"].records), len(work["CharacterTitle"].records), len(names)))
            return c, texts, work, names

        def done(result):
            self.client, self.texts, self.work, names = result
            self.pending.clear()
            self.update_pending()
            self.table_editor.set_names(names)
            for code, entry in self.lang_widgets:
                entry.configure(state="normal" if code in self.client.langs else "disabled")
            for store in (self.title_male, self.title_female):
                for var in store.values():
                    var.set("")
            self.status.set("Loaded: %s — languages %s — backup folder %s" % (
                self.client.dir, ", ".join(self.client.langs), self.client.backup))
            self.fill_titles()
            self.quest_editor.loaded()

        self.run("Load", fn, done)

    def text(self, code, tid):
        tb = self.texts.get(code)
        return (tb.get(tid) if tb else None) or ""

    # ------------------------------------------------------------ editing support

    def text_of(self, code, tid):
        """A text as it will be after the pending changes; code None: the first language."""
        if not self.client or not tid:
            return ""
        code = code or self.client.langs[0]
        new = self.pending.text(tid, code)
        return new if new is not None else self.text(code, tid)

    def text_users(self, tid):
        n = 0
        for tbl in self.work.values():
            fields = [f for f, _t, _o in tbl.fields if editors.is_text(f)]
            if not fields or len(tbl.records) > 30000:  # big tables (Creature2) would take seconds
                continue
            for i in range(len(tbl.records)):
                row = tbl.row(i)
                n += sum(1 for f in fields if row[f] == tid)
        return n

    def new_text_id(self):
        return client_patch.next_text_id(self.texts, self.pending.text_ids())

    def note(self, field, value):
        if not value:
            return ""
        if editors.is_text(field):
            return self.text_of(None, value)
        table = editors.ref_table(field)
        tbl = self.work.get(table) if table else None
        if tbl is None:
            return ""
        row = tbl.row_by_id(value)
        if row is None:
            return "(no %s %d)" % (table, value)
        nf = editors.name_field(tbl)
        return "%s: %s" % (table, self.text_of(None, row[nf]) if nf else "")

    def ref_hint(self, field):
        table = editors.ref_table(field)
        if editors.is_text(field):
            return "A text id: change the text itself in the Text box below the fields."
        if table:
            return "An id of %s (the All tables tab finds one)." % table
        return ""

    def load_tables(self, names, done=None):
        """Load tables into the working copies in the background (those not loaded yet)."""
        missing = [n for n in names if n not in self.work]
        if not missing:
            if done:
                done(None)
            return
        client = self.client

        def fn():
            out = {}
            for n in missing:
                print("Reading %s…" % n)
                out[n] = client.table(n)
                print("  %d rows" % len(out[n].records))
            return out

        def finish(result):
            self.work.update(result)
            self.refresh_views()
            if done:
                done(result)

        self.run("Load " + ", ".join(missing), fn, finish)

    def load_names(self):
        if self.need_loaded():
            self.load_tables(["Creature2", "Item2", "WorldZone"])

    def update_pending(self):
        n = self.pending.count()
        self.pending_label.set("%d pending change%s (marked yellow / *)" % (n, "" if n == 1 else "s")
                               if n else "No pending changes")

    def refresh_views(self):
        self.quest_editor.refresh()
        self.table_editor.refresh()

    def discard_pending(self):
        if not self.pending.count() or not messagebox.askyesno("Discard", "Forget every pending change?"):
            return
        names = list(self.pending.plan["tables"])
        for n in names:
            self.work[n] = tblpatch.Tbl(self.work[n].data)  # .data: the bytes as loaded
        self.pending.clear()
        self.update_pending()
        self.refresh_views()

    def apply_pending(self):
        if not self.need_loaded() or not self.pending.count():
            return
        plan = self.pending.plan
        tables = ", ".join(sorted(plan["tables"])) or "none"
        if not messagebox.askyesno("Apply", "Write %d change(s) to the client?\nTables: %s; texts: %d\n\n"
                                            "Close the game first." % (self.pending.count(), tables,
                                                                      len(plan["texts"]))):
            return
        client, data = self.client, self.data_dir.get().strip()
        server = self.with_server.get() and data

        def fn():
            written = client_patch.apply_changes(client, plan)
            texts = client.texts()
            if server:
                print("Server data → %s" % data)
                if not os.path.isdir(data):
                    raise SystemExit("error: the local data folder %s does not exist" % data)
                code = client_patch.main(["server-data", "--client-dir", client.dir, "--out", data])
                if code:
                    raise SystemExit("error: server-data failed")
            return written, texts

        def done(result):
            written, self.texts = result
            self.work.update(written)
            self.pending.clear()
            self.update_pending()
            self.refresh_views()
            self.fill_titles()
            self.write_log("Written. Restart the server so that it reads the new data.")

        self.run("Apply changes", fn, done)

    def fill_titles(self):
        self.title_list.delete(0, "end")
        self.title_rows = []
        first = self.client.langs[0]
        for i in range(len(self.work["CharacterTitle"].records)):
            row = self.work["CharacterTitle"].row(i)
            self.title_rows.append(row)
            self.title_list.insert("end", "%5d   %s" % (row["ID"], self.text(first, row["localizedTextIdTitle"])))

    def pick_title(self):
        sel = self.title_list.curselection()
        if not sel:
            return
        row = self.title_rows[sel[0]]
        lines = ["Template %d: category %d, flags %d, lifetime %d s" % (
            row["ID"], row["characterTitleCategoryId"], row["playerTitleFlagsEnum"], row["lifeTimeSeconds"])]
        for code in self.client.langs:
            lines.append("%s  list: %s    shown: %s" % (code, self.text(code, row["localizedTextIdTitle"]),
                                                      self.text(code, row["localizedTextIdName"])))
        self.title_info.set("\n".join(lines))

    def apply_title(self):
        if not self.need_loaded():
            return
        if self.pending.count():
            messagebox.showinfo("Pending", "Apply or discard the pending changes first.")
            return
        sel = self.title_list.curselection()
        if not sel:
            messagebox.showinfo("Template", "Select an existing title as the template first.")
            return
        like = self.title_rows[sel[0]]["ID"]
        males = self.lang_values(self.title_male)
        if males is None:
            return
        try:
            new_id = int(self.title_id.get()) if self.title_id.get().strip() else None
            lifetime = int(self.title_timed.get() or 0)
        except ValueError:
            messagebox.showwarning("Number", "Id and lifetime must be whole numbers.")
            return
        names, titles = {}, {}
        try:
            for code in self.client.langs:
                names[code], titles[code] = compose_title(males[code], self.title_female[code].get().strip(),
                                                          self.title_place.get())
        except SystemExit as e:
            messagebox.showwarning("Text", str(e.code))
            return
        preview = "\n".join("%s: %s  /  %s" % (c, titles[c], names[c]) for c in self.client.langs)
        if not messagebox.askyesno("Add title", "Add this title (copy of %d) to the client?\n\n%s\n\n"
                                                "Close the game first." % (like, preview)):
            return

        def done(result):
            nid, table = result
            self.work["CharacterTitle"] = table
            self.fill_titles()
            self.write_log("Next: Server tab → Write server data, restart the server, then /c title add %d" % nid)

        self.run("New title", lambda: client_patch.add_title(
            self.client, like, names, titles, new_id, None, {"lifeTimeSeconds": lifetime},
            self.work["CharacterTitle"], self.texts), done)

    def _cli(self, title, argv, done=None):
        def fn():
            code = client_patch.main(argv)
            if code:
                raise SystemExit("error: exit status %s" % code)
        self.run(title, fn, done)

    def server_data(self):
        if not self.folder.get().strip() or not self.data_dir.get().strip():
            messagebox.showinfo("Folders", "Set the client Patch folder and the local data folder first.")
            return
        self._cli("Server data", ["server-data", "--client-dir", self.folder.get().strip(),
                                  "--out", self.data_dir.get().strip()])

    def inspect(self):
        self._cli("Check files", ["inspect", "--client-dir", self.folder.get().strip()])

    def fix_times(self):
        self._cli("Fix file times", ["fix-times", "--client-dir", self.folder.get().strip()])

    def restore(self):
        if not messagebox.askyesno("Undo", "Undo every change made with this tool?\nClose the game first."):
            return
        self._cli("Undo", ["restore", "--client-dir", self.folder.get().strip()],
                  lambda _r: self.load() if self.client else None)


def main():
    root = tk.Tk()
    App(root)
    root.mainloop()


if __name__ == "__main__":
    main()
