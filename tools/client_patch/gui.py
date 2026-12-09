#!/usr/bin/env python3
"""A window for client_patch.py: rename quests, add player titles, undo.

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
        root.title("Bezgelor client patcher")
        root.geometry("1000x780")
        self.q = queue.Queue()
        self.busy = False
        self.client = None
        self.texts = {}
        self.quests = None
        self.titles = None
        self.quest_rows = []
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
        self._quest_tab()
        self._title_tab()
        self._server_tab()
        self._tools_tab()

        logf = ttk.Frame(paned)
        paned.add(logf, weight=1)
        self.progress = ttk.Progressbar(logf, mode="indeterminate")
        self.progress.pack(fill="x")
        self.log = tk.Text(logf, height=7, wrap="word", state="disabled")
        sb = ttk.Scrollbar(logf, command=self.log.yview)
        self.log.configure(yscrollcommand=sb.set)
        sb.pack(side="right", fill="y")
        self.log.pack(fill="both", expand=True)

    def _lang_entries(self, parent, row, label, store):
        ttk.Label(parent, text=label).grid(row=row, column=0, sticky="w", pady=2)
        for i, code in enumerate(("EN", "DE", "FR")):
            var = tk.StringVar()
            store[code] = var
            f = ttk.Frame(parent)
            f.grid(row=row, column=1 + i, sticky="we", padx=2)
            ttk.Label(f, text=code).pack(side="left")
            entry = ttk.Entry(f, textvariable=var, width=24)
            entry.pack(side="left", fill="x", expand=True)
            self.lang_widgets.append((code, entry))

    def _quest_tab(self):
        tab = ttk.Frame(self.tabs, padding=8)
        self.tabs.add(tab, text="Quest titles")
        bar = ttk.Frame(tab)
        bar.pack(fill="x")
        ttk.Label(bar, text="Search title or id:").pack(side="left")
        self.quest_search = tk.StringVar()
        e = ttk.Entry(bar, textvariable=self.quest_search, width=40)
        e.pack(side="left", padx=4)
        e.bind("<Return>", lambda _e: self.search_quests())
        ttk.Button(bar, text="Search", command=self.search_quests).pack(side="left")

        form = ttk.Frame(tab)
        form.pack(side="bottom", fill="x")
        self.quest_list = tk.Listbox(tab, height=8)
        self.quest_list.pack(fill="both", expand=True, pady=6)
        self.quest_list.bind("<<ListboxSelect>>", lambda _e: self.pick_quest())
        for i in range(1, 4):
            form.columnconfigure(i, weight=1)
        self.quest_label = tk.StringVar(value="No quest selected")
        ttk.Label(form, textvariable=self.quest_label).grid(row=0, column=0, columnspan=4, sticky="w")
        self.quest_new = {}
        self._lang_entries(form, 1, "New title:", self.quest_new)
        ttk.Button(form, text="Apply to the client", command=self.apply_quest).grid(
            row=2, column=3, sticky="e", pady=6)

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
            quests = c.table("Quest2")
            titles = c.table("CharacterTitle")
            print("%d quests, %d titles" % (len(quests.records), len(titles.records)))
            return c, texts, quests, titles

        def done(result):
            self.client, self.texts, self.quests, self.titles = result
            for code, entry in self.lang_widgets:
                entry.configure(state="normal" if code in self.client.langs else "disabled")
            for store in (self.quest_new, self.title_male, self.title_female):
                for var in store.values():
                    var.set("")
            self.status.set("Loaded: %s — languages %s — backup folder %s" % (
                self.client.dir, ", ".join(self.client.langs), self.client.backup))
            self.fill_titles()
            self.search_quests()

        self.run("Load", fn, done)

    def text(self, code, tid):
        tb = self.texts.get(code)
        return (tb.get(tid) if tb else None) or ""

    def search_quests(self):
        if self.quests is None:
            return
        needle = self.quest_search.get().strip().lower()
        self.quest_list.delete(0, "end")
        self.quest_rows = []
        first = self.client.langs[0]
        for i in range(len(self.quests.records)):
            row = self.quests.row(i)
            tid = row["localizedTextIdTitle"]
            names = [self.text(code, tid) for code in self.client.langs]
            if needle and needle != str(row["ID"]) and not any(needle in n.lower() for n in names):
                continue
            self.quest_rows.append(row)
            self.quest_list.insert("end", "%6d   %s" % (row["ID"], self.text(first, tid)))
            if len(self.quest_rows) >= 500:
                self.quest_list.insert("end", "… more than 500 matches, refine the search")
                break

    def pick_quest(self):
        sel = self.quest_list.curselection()
        if not sel or sel[0] >= len(self.quest_rows):
            return
        row = self.quest_rows[sel[0]]
        tid = row["localizedTextIdTitle"]
        self.quest_label.set("Quest %d (title text %d)" % (row["ID"], tid))
        for code in self.client.langs:
            self.quest_new[code].set(self.text(code, tid))
        self.current_quest = row["ID"]

    def apply_quest(self):
        if not self.need_loaded() or not getattr(self, "current_quest", None):
            return
        values = self.lang_values(self.quest_new)
        if values is None:
            return
        quest = self.current_quest
        if not messagebox.askyesno("Apply", "Change the title of quest %d in the client?\n"
                                            "Close the game first." % quest):
            return
        self.run("Quest %d" % quest,
                 lambda: client_patch.quest_title(self.client, quest, values, self.quests, self.texts),
                 lambda _r: self.search_quests())

    def fill_titles(self):
        self.title_list.delete(0, "end")
        self.title_rows = []
        first = self.client.langs[0]
        for i in range(len(self.titles.records)):
            row = self.titles.row(i)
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
            self.titles = table
            self.fill_titles()
            self.write_log("Next: Server tab → Write server data, restart the server, then /c title add %d" % nid)

        self.run("New title", lambda: client_patch.add_title(
            self.client, like, names, titles, new_id, None, {"lifeTimeSeconds": lifetime},
            self.titles, self.texts), done)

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
