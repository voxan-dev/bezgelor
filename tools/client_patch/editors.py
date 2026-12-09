"""Editing parts of the window (gui.py): any row of any client table, texts per language,
and the quest editor built from them.

Changes are collected first (`Pending`) and shown at once in working copies of the
tables; "Apply to the client" then writes them all in one go (client_patch.apply_changes),
so each table and each language file is written once.
"""

import re
import tkinter as tk
from tkinter import messagebox, ttk

import tblpatch

# The field that names a row, per table (first match wins), for the notes beside ids.
NAME_FIELDS = ("localizedTextIdName", "localizedTextIdTitle", "localizedTextIdFull", "localizedTextIdShort")
OBJECTIVE = re.compile(r"^objective\d+$", re.I)


def ref_table(field):
    """The table an id field points at, guessed from its name (None: not a reference)."""
    f = field.lower()
    if OBJECTIVE.match(f):
        return "QuestObjective"
    for key, table in (("creature2id", "Creature2"), ("item2id", "Item2"), ("quest2id", "Quest2"),
                       ("worldzoneid", "WorldZone"), ("charactertitleid", "CharacterTitle"),
                       ("questobjectiveid", "QuestObjective")):
        if key in f:
            return table
    return None


def is_text(field):
    return field.lower().startswith("localizedtextid")


def name_field(tbl):
    for f in NAME_FIELDS:
        if f in tbl.by_name:
            return f
    for name, _t, _o in tbl.fields:
        if is_text(name):
            return name
    return None


def convert(tbl, field, raw):
    kind = tbl.field_type(field)
    raw = raw.strip() if kind != "string" else raw
    if kind in ("uint", "ulong"):
        v = int(raw, 0)
        if v < 0 or v >= (1 << (32 if kind == "uint" else 64)):
            raise ValueError("%s does not fit a %s" % (raw, kind))
        return v
    if kind == "float":
        return float(raw)
    if kind == "bool":
        if raw.lower() in ("1", "true", "yes", "ja"):
            return True
        if raw.lower() in ("0", "false", "no", "nein", ""):
            return False
        raise ValueError("%s is not true or false" % raw)
    return raw


class Pending:
    """The collected changes, in client_patch.apply_changes' plan shape."""

    def __init__(self, on_change):
        self.on_change = on_change
        self.clear()

    def clear(self):
        self.plan = {"tables": {}, "texts": {}}

    def _t(self, name):
        return self.plan["tables"].setdefault(name, {"remove": [], "add": [], "set": {}})

    def count(self):
        n = len(self.plan["texts"])
        for ch in self.plan["tables"].values():
            n += len(ch["remove"]) + len(ch["add"]) + sum(len(v) for v in ch["set"].values())
        return n

    def changed(self, name, rid, field=None):
        ch = self.plan["tables"].get(name)
        if not ch:
            return False
        if any(a["id"] == rid for a in ch["add"]):
            return True
        values = ch["set"].get(rid, {})
        return field in values if field else bool(values)

    def set_field(self, tbl, name, rid, field, value):
        tbl.set_fields(rid, {field: value})
        self._t(name)["set"].setdefault(rid, {})[field] = value
        self.on_change()

    def add_row(self, tbl, name, new_id, like, values):
        tbl.add_row(new_id, like, values)
        self._t(name)["add"].append({"id": new_id, "like": like, "values": dict(values)})
        self.on_change()

    def remove_row(self, tbl, name, rid):
        tbl.remove_row(rid)
        ch = self._t(name)
        ch["set"].pop(rid, None)
        added = [a for a in ch["add"] if a["id"] == rid]
        if added:
            ch["add"].remove(added[0])
        else:
            ch["remove"].append(rid)
        self.on_change()

    def text(self, tid, code):
        return self.plan["texts"].get(tid, {}).get(code)

    def set_text(self, tid, values):
        self.plan["texts"][tid] = dict(values)
        self.on_change()

    def text_ids(self):
        return set(self.plan["texts"])


class TextPanel(ttk.LabelFrame):
    """The texts of one text id, one box per language."""

    def __init__(self, parent, app):
        super().__init__(parent, text="Text", padding=6)
        self.app = app
        self.tid = None
        self.boxes = {}
        self.info = tk.StringVar(value="Select a text field (localizedTextId…) to edit its texts.")
        ttk.Label(self, textvariable=self.info).grid(row=0, column=0, columnspan=3, sticky="w")
        for i, code in enumerate(("EN", "DE", "FR")):
            ttk.Label(self, text=code).grid(row=1 + i, column=0, sticky="nw", padx=(0, 4))
            box = tk.Text(self, height=2, wrap="word", undo=True)
            box.grid(row=1 + i, column=1, sticky="we", pady=1)
            self.boxes[code] = box
        self.columnconfigure(1, weight=1)
        bar = ttk.Frame(self)
        bar.grid(row=1, column=2, rowspan=3, sticky="n", padx=4)
        ttk.Button(bar, text="Keep text", command=self.keep).pack(fill="x")
        ttk.Button(bar, text="New text id", command=self.new_id).pack(fill="x", pady=2)
        self.target = None  # (tbl, table name, row id, field) the text belongs to

    def show(self, tid, target=None):
        self.tid = tid
        self.target = target
        used = self.app.text_users(tid) if tid else 0
        note = " (used by %d rows of the loaded tables: a change shows everywhere; "
        note = note % used + "New text id gives this field its own)" if used > 1 else ""
        self.info.set("Text %d%s" % (tid, note) if tid else "This field has no text (0). New text id adds one.")
        for code, box in self.boxes.items():
            box.configure(state="normal")
            box.delete("1.0", "end")
            if tid:
                box.insert("1.0", self.app.text_of(code, tid))
            if self.app.client and code not in self.app.client.langs:
                box.configure(state="disabled")

    def values(self):
        return {code: self.boxes[code].get("1.0", "end-1c") for code in self.app.client.langs}

    def keep(self):
        if not self.app.need_loaded() or not self.tid:
            return
        values = self.values()
        missing = [c for c, v in values.items() if not v.strip()]
        if missing and len(missing) < len(values):
            if not messagebox.askyesno("Text", "No text for %s. Keep it empty there?" % ", ".join(missing)):
                return
        self.app.pending.set_text(self.tid, values)
        self.app.refresh_views()

    def new_id(self):
        if not self.app.need_loaded() or not self.target:
            return
        tbl, name, rid, field = self.target
        values = self.values()
        tid = self.app.new_text_id()
        self.app.pending.set_field(tbl, name, rid, field, tid)
        self.app.pending.set_text(tid, values)
        self.show(tid, self.target)
        self.app.refresh_views()


class RowEditor(ttk.Frame):
    """Every field of one table row: double-click a value to change it."""

    def __init__(self, parent, app, text_panel, height=12):
        super().__init__(parent)
        self.app = app
        self.text_panel = text_panel
        self.name = self.tbl = self.rid = None
        cols = ("field", "type", "value", "note")
        self.tree = ttk.Treeview(self, columns=cols, show="headings", height=height)
        for c, w in zip(cols, (230, 60, 140, 420)):
            self.tree.heading(c, text=c.capitalize())
            self.tree.column(c, width=w, stretch=(c == "note"))
        self.tree.tag_configure("changed", background="#fff2b3")
        sb = ttk.Scrollbar(self, command=self.tree.yview)
        self.tree.configure(yscrollcommand=sb.set)
        self.tree.pack(side="left", fill="both", expand=True)
        sb.pack(side="right", fill="y")
        self.tree.bind("<Double-1>", self.edit)
        self.tree.bind("<Return>", self.edit)
        self.tree.bind("<<TreeviewSelect>>", self.selected)

    def show(self, name, tbl, rid):
        self.name, self.tbl, self.rid = name, tbl, rid
        self.refresh()

    def refresh(self):
        keep = self.tree.selection()
        self.tree.delete(*self.tree.get_children())
        if self.tbl is None or self.rid is None:
            return
        row = self.tbl.row_by_id(self.rid)
        if row is None:
            return
        for field, _t, _o in self.tbl.fields:
            value = row[field]
            tag = ("changed",) if self.app.pending.changed(self.name, self.rid, field) else ()
            self.tree.insert("", "end", iid=field, tags=tag,
                             values=(field, self.tbl.field_type(field), value, self.app.note(field, value)))
        for iid in keep:
            if self.tree.exists(iid):
                self.tree.selection_set(iid)

    def selected(self, _e=None):
        sel = self.tree.selection()
        if not sel or self.tbl is None:
            return
        field = sel[0]
        if is_text(field):
            self.text_panel.show(self.tbl.row_by_id(self.rid)[field], (self.tbl, self.name, self.rid, field))

    def edit(self, _e=None):
        sel = self.tree.selection()
        if not sel or self.tbl is None:
            return
        field = sel[0]
        if field == self.tbl.fields[0][0]:
            messagebox.showinfo("Id", "The id cannot change. Copy the row under a new id instead.")
            return
        old = self.tbl.row_by_id(self.rid)[field]
        win = tk.Toplevel(self)
        win.title("%s %d: %s" % (self.name, self.rid, field))
        win.transient(self.winfo_toplevel())
        ttk.Label(win, text="%s (%s), now %s" % (field, self.tbl.field_type(field), old)).pack(padx=8, pady=4)
        var = tk.StringVar(value=str(old))
        entry = ttk.Entry(win, textvariable=var, width=50)
        entry.pack(padx=8)
        entry.focus_set()
        entry.select_range(0, "end")
        note = ttk.Label(win, text=self.app.ref_hint(field))
        note.pack(padx=8, pady=2)

        def ok(_e=None):
            try:
                value = convert(self.tbl, field, var.get())
            except ValueError as e:
                messagebox.showwarning("Value", str(e), parent=win)
                return
            win.destroy()
            if value != old:
                try:
                    self.app.pending.set_field(self.tbl, self.name, self.rid, field, value)
                except tblpatch.TblError as e:
                    messagebox.showwarning("Value", str(e))
                self.app.refresh_views()

        entry.bind("<Return>", ok)
        entry.bind("<Escape>", lambda _e: win.destroy())
        ttk.Button(win, text="OK", command=ok).pack(pady=6)


class RowList(ttk.Frame):
    """A searchable list of rows of one table (id and name)."""

    def __init__(self, parent, app, on_pick, height=14, width=44):
        super().__init__(parent)
        self.app = app
        self.on_pick = on_pick
        self.name = self.tbl = None
        self.rows = []
        bar = ttk.Frame(self)
        bar.pack(fill="x")
        self.search = tk.StringVar()
        e = ttk.Entry(bar, textvariable=self.search)
        e.pack(side="left", fill="x", expand=True)
        e.bind("<Return>", lambda _e: self.fill())
        ttk.Button(bar, text="Search", command=self.fill).pack(side="left", padx=2)
        self.box = tk.Listbox(self, height=height, width=width, exportselection=False)
        sb = ttk.Scrollbar(self, command=self.box.yview)
        self.box.configure(yscrollcommand=sb.set)
        self.box.pack(side="left", fill="both", expand=True, pady=4)
        sb.pack(side="right", fill="y", pady=4)
        self.box.bind("<<ListboxSelect>>", lambda _e: self.picked())

    def show(self, name, tbl):
        self.name, self.tbl = name, tbl
        self.fill()

    def fill(self, select=None):
        self.box.delete(0, "end")
        self.rows = []
        if self.tbl is None:
            return
        needle = self.search.get().strip().lower()
        nf = name_field(self.tbl)
        for i in range(len(self.tbl.records)):
            row = self.tbl.row(i)
            rid = row[self.tbl.fields[0][0]]
            label = self.app.text_of(None, row[nf]) if nf else ""
            if needle and needle != str(rid) and needle not in label.lower():
                continue
            self.rows.append(rid)
            mark = "* " if self.app.pending.changed(self.name, rid) else "  "
            self.box.insert("end", "%s%7d  %s" % (mark, rid, label))
            if len(self.rows) >= 1000:
                self.box.insert("end", "… more than 1000, refine the search")
                break
        if select is not None and select in self.rows:
            i = self.rows.index(select)
            self.box.selection_set(i)
            self.box.see(i)

    def picked(self):
        sel = self.box.curselection()
        if sel and sel[0] < len(self.rows):
            self.on_pick(self.rows[sel[0]])

    def current(self):
        sel = self.box.curselection()
        return self.rows[sel[0]] if sel and sel[0] < len(self.rows) else None


class QuestEditor(ttk.Frame):
    """Quest2 with its objectives (QuestObjective) and rewards (Quest2Reward)."""

    def __init__(self, parent, app):
        super().__init__(parent, padding=6)
        self.app = app
        self.qid = None
        paned = ttk.PanedWindow(self, orient="horizontal")
        paned.pack(fill="both", expand=True)
        left = ttk.Frame(paned)
        paned.add(left, weight=1)
        ttk.Label(left, text="Quests (title or id):").pack(anchor="w")
        self.list = RowList(left, app, self.pick)
        self.list.pack(fill="both", expand=True)
        lb = ttk.Frame(left)
        lb.pack(fill="x")
        ttk.Button(lb, text="Copy as new quest", command=self.copy_quest).pack(side="left")
        ttk.Button(lb, text="Remove quest", command=self.remove_quest).pack(side="left", padx=4)

        right = ttk.Frame(paned)
        paned.add(right, weight=3)
        self.label = tk.StringVar(value="No quest selected")
        ttk.Label(right, textvariable=self.label, font=("TkDefaultFont", 10, "bold")).pack(anchor="w")
        self.text_panel = TextPanel(right, app)
        self.text_panel.pack(side="bottom", fill="x", pady=(4, 0))
        nb = ttk.Notebook(right)
        nb.pack(fill="both", expand=True)

        f = ttk.Frame(nb, padding=4)
        nb.add(f, text="Quest fields")
        self.fields = RowEditor(f, app, self.text_panel)
        self.fields.pack(fill="both", expand=True)

        f = ttk.Frame(nb, padding=4)
        nb.add(f, text="Objectives")
        ttk.Label(f, text="The quest's objectiveNN fields name these QuestObjective rows:").pack(anchor="w")
        self.obj_box = tk.Listbox(f, height=4, exportselection=False)
        self.obj_box.pack(fill="x")
        self.obj_box.bind("<<ListboxSelect>>", lambda _e: self.pick_objective())
        ob = ttk.Frame(f)
        ob.pack(fill="x", pady=2)
        ttk.Button(ob, text="New objective (copy of the selected one) into the next free slot",
                   command=self.add_objective).pack(side="left")
        self.obj_editor = RowEditor(f, app, self.text_panel, height=8)
        self.obj_editor.pack(fill="both", expand=True)
        self.obj_ids = []

        f = ttk.Frame(nb, padding=4)
        nb.add(f, text="Rewards")
        ttk.Label(f, text="Quest2Reward rows of this quest (quest2Id):").pack(anchor="w")
        self.rew_box = tk.Listbox(f, height=4, exportselection=False)
        self.rew_box.pack(fill="x")
        self.rew_box.bind("<<ListboxSelect>>", lambda _e: self.pick_reward())
        rb = ttk.Frame(f)
        rb.pack(fill="x", pady=2)
        ttk.Button(rb, text="New reward (copy of the selected one)", command=self.add_reward).pack(side="left")
        ttk.Button(rb, text="Remove reward", command=self.remove_reward).pack(side="left", padx=4)
        self.rew_editor = RowEditor(f, app, self.text_panel, height=8)
        self.rew_editor.pack(fill="both", expand=True)
        self.rew_ids = []

    # tables
    def q(self):
        return self.app.work.get("Quest2")

    def loaded(self):
        self.list.show("Quest2", self.q())

    def refresh(self):
        self.list.fill(select=self.qid)
        self.show_quest()

    def pick(self, qid):
        self.qid = qid
        self.show_quest()

    def show_quest(self):
        q = self.q()
        if q is None or self.qid is None or q.row_by_id(self.qid) is None:
            self.fields.show(None, None, None)
            return
        row = q.row_by_id(self.qid)
        self.label.set("Quest %d: %s" % (self.qid, self.app.text_of(None, row.get("localizedTextIdTitle", 0))))
        self.fields.show("Quest2", q, self.qid)
        # objectives
        self.obj_ids = []
        self.obj_box.delete(0, "end")
        qo = self.app.work.get("QuestObjective")
        for field, _t, _o in q.fields:
            if OBJECTIVE.match(field) and row[field]:
                oid = row[field]
                self.obj_ids.append(oid)
                self.obj_box.insert("end", "%s = %d  %s" % (field, oid, self.app.note(field, oid)))
        if not self.obj_ids and qo is None:
            self.obj_box.insert("end", "(QuestObjective not loaded)")
        self.pick_objective(keep=True)
        # rewards
        self.rew_ids = []
        self.rew_box.delete(0, "end")
        qr = self.app.work.get("Quest2Reward")
        if qr is not None and "quest2Id" in qr.by_name:
            for i in range(len(qr.records)):
                r = qr.row(i)
                if r["quest2Id"] == self.qid:
                    self.rew_ids.append(r["ID"])
                    self.rew_box.insert("end", "%d  %s" % (r["ID"], ", ".join(
                        "%s=%s" % (k, v) for k, v in r.items() if k not in ("ID", "quest2Id") and v)))
        self.pick_reward(keep=True)

    def pick_objective(self, keep=False):
        sel = self.obj_box.curselection()
        qo = self.app.work.get("QuestObjective")
        if qo is None:
            self.obj_editor.show(None, None, None)
            return
        if sel and sel[0] < len(self.obj_ids):
            self.obj_editor.show("QuestObjective", qo, self.obj_ids[sel[0]])
        elif keep and self.obj_editor.rid in self.obj_ids:
            self.obj_editor.refresh()
        else:
            self.obj_editor.show(None, None, None)

    def pick_reward(self, keep=False):
        sel = self.rew_box.curselection()
        qr = self.app.work.get("Quest2Reward")
        if qr is None:
            self.rew_editor.show(None, None, None)
            return
        if sel and sel[0] < len(self.rew_ids):
            self.rew_editor.show("Quest2Reward", qr, self.rew_ids[sel[0]])
        elif keep and self.rew_editor.rid in self.rew_ids:
            self.rew_editor.refresh()
        else:
            self.rew_editor.show(None, None, None)

    # changes
    def _copy_texts(self, tbl, rid):
        """New text ids for every text field of the row, with the same texts."""
        values = {}
        row = tbl.row_by_id(rid)
        for field, _t, _o in tbl.fields:
            if is_text(field) and row[field]:
                tid = self.app.new_text_id()
                self.app.pending.set_text(tid, {c: self.app.text_of(c, row[field]) for c in self.app.client.langs})
                values[field] = tid
        return values

    def copy_quest(self):
        q = self.q()
        if not self.app.need_loaded() or q is None or self.qid is None:
            return
        if not messagebox.askyesno("Copy", "Copy quest %d with its objectives and rewards under a new id?\n"
                                           "The copy gets its own texts." % self.qid):
            return
        src = q.row_by_id(self.qid)
        new_id = max(q.ids()) + 1
        values = self._copy_texts(q, self.qid)
        qo = self.app.work.get("QuestObjective")
        if qo is not None:
            next_obj = max(qo.ids()) + 1
            for field, _t, _o in q.fields:
                if OBJECTIVE.match(field) and src[field] and qo.row_by_id(src[field]):
                    ov = self._copy_texts(qo, src[field])
                    self.app.pending.add_row(qo, "QuestObjective", next_obj, src[field], ov)
                    values[field] = next_obj
                    next_obj += 1
        self.app.pending.add_row(q, "Quest2", new_id, self.qid, values)
        qr = self.app.work.get("Quest2Reward")
        if qr is not None and "quest2Id" in qr.by_name:
            next_rew = max(qr.ids()) + 1
            for rid in list(self.rew_ids):
                self.app.pending.add_row(qr, "Quest2Reward", next_rew, rid, {"quest2Id": new_id})
                next_rew += 1
        self.qid = new_id
        self.list.search.set(str(new_id))
        self.app.refresh_views()
        self.app.write_log("Quest %d copied as %d (not yet written: Apply to the client)" % (int(src["ID"]), new_id))

    def remove_quest(self):
        q = self.q()
        if not self.app.need_loaded() or q is None or self.qid is None:
            return
        if not messagebox.askyesno("Remove", "Remove quest %d from the client tables?\n"
                                             "(Its objectives and rewards stay.)" % self.qid):
            return
        self.app.pending.remove_row(q, "Quest2", self.qid)
        self.qid = None
        self.app.refresh_views()

    def add_objective(self):
        q, qo = self.q(), self.app.work.get("QuestObjective")
        if not self.app.need_loaded() or q is None or qo is None or self.qid is None:
            return
        row = q.row_by_id(self.qid)
        free = [f for f, _t, _o in q.fields if OBJECTIVE.match(f) and not row[f]]
        if not free:
            messagebox.showinfo("Objectives", "All objective slots of this quest are in use.")
            return
        like = self.obj_editor.rid or (self.obj_ids[0] if self.obj_ids else qo.ids()[0])
        new_id = max(qo.ids()) + 1
        values = self._copy_texts(qo, like)
        self.app.pending.add_row(qo, "QuestObjective", new_id, like, values)
        self.app.pending.set_field(q, "Quest2", self.qid, free[0], new_id)
        self.app.refresh_views()

    def add_reward(self):
        qr = self.app.work.get("Quest2Reward")
        if not self.app.need_loaded() or qr is None or self.qid is None:
            return
        like = self.rew_editor.rid or (self.rew_ids[0] if self.rew_ids else qr.ids()[0])
        new_id = max(qr.ids()) + 1
        self.app.pending.add_row(qr, "Quest2Reward", new_id, like, {"quest2Id": self.qid})
        self.app.refresh_views()

    def remove_reward(self):
        qr = self.app.work.get("Quest2Reward")
        rid = self.rew_editor.rid
        if not self.app.need_loaded() or qr is None or rid is None:
            return
        self.app.pending.remove_row(qr, "Quest2Reward", rid)
        self.rew_editor.show(None, None, None)
        self.app.refresh_views()


class TableEditor(ttk.Frame):
    """Any table of the client: open it, find a row, change any field, copy or remove rows."""

    def __init__(self, parent, app):
        super().__init__(parent, padding=6)
        self.app = app
        bar = ttk.Frame(self)
        bar.pack(fill="x")
        ttk.Label(bar, text="Table:").pack(side="left")
        self.table = tk.StringVar()
        self.box = ttk.Combobox(bar, textvariable=self.table, width=40)
        self.box.pack(side="left", padx=4)
        self.box.bind("<<ComboboxSelected>>", lambda _e: self.open())
        ttk.Button(bar, text="Open", command=self.open).pack(side="left")
        ttk.Label(bar, text="  Changes to tables the server reads are written to the local data "
                            "folder too (Apply, below).").pack(side="left")
        paned = ttk.PanedWindow(self, orient="horizontal")
        paned.pack(fill="both", expand=True, pady=4)
        left = ttk.Frame(paned)
        paned.add(left, weight=1)
        self.list = RowList(left, app, self.pick)
        self.list.pack(fill="both", expand=True)
        lb = ttk.Frame(left)
        lb.pack(fill="x")
        ttk.Button(lb, text="Copy row as new", command=self.copy_row).pack(side="left")
        ttk.Button(lb, text="Remove row", command=self.remove_row).pack(side="left", padx=4)
        right = ttk.Frame(paned)
        paned.add(right, weight=3)
        self.text_panel = TextPanel(right, app)
        self.text_panel.pack(side="bottom", fill="x", pady=(4, 0))
        self.editor = RowEditor(right, app, self.text_panel, height=16)
        self.editor.pack(fill="both", expand=True)
        self.name = None

    def set_names(self, names):
        self.box["values"] = names

    def open(self):
        name = self.table.get().strip()
        if not name or not self.app.need_loaded():
            return

        def done(_r):
            self.name = name
            self.list.show(name, self.app.work[name])
            self.editor.show(None, None, None)

        self.app.load_tables([name], done)

    def refresh(self):
        if self.name and self.name in self.app.work:
            self.list.tbl = self.app.work[self.name]
            self.list.fill(select=self.editor.rid)
            self.editor.tbl = self.app.work[self.name]
            self.editor.refresh()

    def pick(self, rid):
        self.editor.show(self.name, self.app.work[self.name], rid)

    def copy_row(self):
        rid = self.editor.rid
        if not self.app.need_loaded() or not self.name or rid is None:
            return
        tbl = self.app.work[self.name]
        new_id = max(tbl.ids()) + 1
        self.app.pending.add_row(tbl, self.name, new_id, rid, {})
        self.list.search.set(str(new_id))
        self.editor.show(self.name, tbl, new_id)
        self.app.refresh_views()

    def remove_row(self):
        rid = self.editor.rid
        if not self.app.need_loaded() or not self.name or rid is None:
            return
        if messagebox.askyesno("Remove", "Remove %s %d?" % (self.name, rid)):
            self.app.pending.remove_row(self.app.work[self.name], self.name, rid)
            self.editor.show(None, None, None)
            self.app.refresh_views()
