"""Editing parts of the window (gui.py): any row of any client table, texts per language,
and the quest editor built from them.

Changes are collected first (`Pending`) and shown at once in working copies of the
tables; "Apply to the client" then writes them all in one go (client_patch.apply_changes),
so each table and each language file is written once.
"""

import math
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


class SpawnEditor(ttk.Frame):
    """NPCs and objects of a world: move, turn, change, retire units, place new ones.

    Writes the repository checkout's apps/bezgelor_data/priv/custom/spawns.json, the file
    the portal's content editor and the in-game builder use too (spawns.py)."""

    COLS = ("source", "creature", "name", "type", "x", "y", "z", "dist", "state")

    def __init__(self, parent, app):
        super().__init__(parent, padding=6)
        import spawns  # here, so the rest of the window works without it
        self.sp = spawns
        self.app = app
        self.data = None
        self.units = []
        self.world = None
        self.dirty = False

        bar = ttk.Frame(self)
        bar.pack(fill="x")
        ttk.Button(bar, text="Load world data", command=self.load).pack(side="left")
        ttk.Label(bar, text="  World:").pack(side="left")
        self.world_var = tk.StringVar()
        self.world_box = ttk.Combobox(bar, textvariable=self.world_var, width=40, state="readonly")
        self.world_box.pack(side="left", padx=4)
        self.world_box.bind("<<ComboboxSelected>>", lambda _e: self.pick_world())
        ttk.Label(bar, text="Filter (name or id):").pack(side="left")
        self.filter = tk.StringVar()
        fe = ttk.Entry(bar, textvariable=self.filter, width=20)
        fe.pack(side="left", padx=4)
        fe.bind("<Return>", lambda _e: self.fill())
        self.show_objects = tk.BooleanVar(value=False)
        ttk.Checkbutton(bar, text="show captured objects (not spawned)", variable=self.show_objects,
                        command=self.fill).pack(side="left")

        scan = ttk.Frame(self)
        scan.pack(fill="x", pady=2)
        ttk.Label(scan, text="Around position X Y Z:").pack(side="left")
        self.center = [tk.StringVar() for _ in range(3)]
        for v in self.center:
            ttk.Entry(scan, textvariable=v, width=10).pack(side="left", padx=1)
        ttk.Label(scan, text=" radius").pack(side="left")
        self.radius = tk.StringVar(value="50")
        ttk.Entry(scan, textvariable=self.radius, width=6).pack(side="left", padx=2)
        ttk.Button(scan, text="Scan radius", command=self.fill).pack(side="left", padx=2)
        ttk.Button(scan, text="Clear", command=self.clear_scan).pack(side="left")
        ttk.Label(scan, text="  ('Center here' takes the selected unit's position.)").pack(side="left")

        paned = ttk.PanedWindow(self, orient="horizontal")
        paned.pack(fill="both", expand=True, pady=4)
        left = ttk.Frame(paned)
        paned.add(left, weight=1)
        self.tree = ttk.Treeview(left, columns=self.COLS, show="headings", height=18, selectmode="browse")
        for c, w in zip(self.COLS, (90, 60, 160, 90, 65, 65, 65, 50, 65)):
            self.tree.heading(c, text=c.capitalize(), command=lambda c=c: self.sort(c))
            self.tree.column(c, width=w, stretch=(c == "name"))
        self.tree.tag_configure("edited", background="#fff2b3")
        self.tree.tag_configure("retired", foreground="#999999")
        self.tree.tag_configure("own", background="#dff3df")
        sb = ttk.Scrollbar(left, command=self.tree.yview)
        self.tree.configure(yscrollcommand=sb.set)
        self.tree.pack(side="left", fill="both", expand=True)
        sb.pack(side="right", fill="y")
        self.tree.bind("<<TreeviewSelect>>", lambda _e: self.pick_unit())
        self.count = tk.StringVar()
        self.sort_key = "dist"

        right = ttk.Frame(paned, padding=(6, 0))
        paned.add(right, weight=1)
        self.title = tk.StringVar(value="Nothing selected")
        ttk.Label(right, textvariable=self.title, font=("TkDefaultFont", 10, "bold"),
                  wraplength=420, justify="left").grid(row=0, column=0, columnspan=4, sticky="w")
        self.v = {k: tk.StringVar() for k in ("creature", "x", "y", "z", "yaw", "level", "faction1", "faction2",
                                              "respawn", "display", "basis")}
        self.etype = tk.StringVar()
        self.prov = tk.StringVar(value="guess")
        r = 1
        ttk.Label(right, text="Creature id:").grid(row=r, column=0, sticky="w")
        ttk.Entry(right, textvariable=self.v["creature"], width=10).grid(row=r, column=1, sticky="w")
        ttk.Button(right, text="Find…", command=self.find_creature).grid(row=r, column=2, sticky="w")
        r += 1
        ttk.Label(right, text="Entity type:").grid(row=r, column=0, sticky="w")
        ttk.Combobox(right, textvariable=self.etype, width=28, values=[
            "%d %s" % kv for kv in sorted(spawns.ENTITY_TYPES.items())]).grid(row=r, column=1, columnspan=3,
                                                                             sticky="w")
        r += 1
        ttk.Label(right, text="Position X Y Z:").grid(row=r, column=0, sticky="w")
        for i, k in enumerate(("x", "y", "z")):
            ttk.Entry(right, textvariable=self.v[k], width=9).grid(row=r, column=1 + i, sticky="w")
        r += 1
        for label, key in (("Facing (degrees):", "yaw"), ("Level (empty: as is):", "level"),
                           ("Faction 1:", "faction1"), ("Faction 2:", "faction2"),
                           ("Respawn (ms, 0 never):", "respawn"), ("Look (display info):", "display")):
            ttk.Label(right, text=label).grid(row=r, column=0, sticky="w")
            ttk.Entry(right, textvariable=self.v[key], width=11).grid(row=r, column=1, sticky="w")
            r += 1
        ttk.Label(right, text="Provenance:").grid(row=r, column=0, sticky="w")
        ttk.Combobox(right, textvariable=self.prov, values=spawns.CLASSES, state="readonly",
                     width=10).grid(row=r, column=1, sticky="w")
        r += 1
        ttk.Label(right, text="Basis (why):").grid(row=r, column=0, sticky="w")
        ttk.Entry(right, textvariable=self.v["basis"], width=30).grid(row=r, column=1, columnspan=3, sticky="we")
        r += 1

        ctl = ttk.LabelFrame(right, text="Move and turn", padding=4)
        ctl.grid(row=r, column=0, columnspan=4, sticky="we", pady=2)
        ttk.Label(ctl, text="Step (m; turns: ×10°):").grid(row=0, column=0, sticky="w")
        self.step = tk.StringVar(value="0.5")
        ttk.Entry(ctl, textvariable=self.step, width=6).grid(row=0, column=1, sticky="w")
        for i, (label, how) in enumerate((("X +", "x+"), ("X −", "x-"), ("Up", "up"), ("Z +", "z+"),
                                          ("Z −", "z-"), ("Down", "down"), ("Turn left", "yaw+"),
                                          ("Turn right", "yaw-"))):
            ttk.Button(ctl, text=label, width=9, command=lambda h=how: self.nudge(h)).grid(
                row=1 + i // 4, column=i % 4, padx=1, pady=1)
        r += 1
        btns = ttk.Frame(right)
        btns.grid(row=r, column=0, columnspan=4, sticky="we")
        for i, (label, fn) in enumerate((("Save change", self.save), ("Remove", self.retire),
                                         ("Reset/delete", self.reset), ("New spawn", self.new_spawn),
                                         ("Center here", self.center_here), ("Teleport cmd", self.copy_tp),
                                         ("Undo", self.undo), ("Write file", self.write))):
            ttk.Button(btns, text=label, command=fn).grid(row=i // 4, column=i % 4, sticky="we", padx=1, pady=1)
        r += 1
        ttk.Label(right, textvariable=self.count, wraplength=420, justify="left").grid(
            row=r, column=0, columnspan=4, sticky="w", pady=4)
        self.unit = None

    # ------------------------------------------------------------ loading
    def load(self):
        repo = self.app.repo_dir.get().strip()
        if not repo:
            messagebox.showinfo("Repository", "Set the repository checkout (top of the window) first.")
            return
        data_dir = self.app.data_dir.get().strip()

        def fn():
            print("Reading the world data of %s…" % repo)
            d = self.sp.Spawns(repo, data_dir).load()
            print("%d worlds, %d creatures named, own file %s (%d spawns, %d moves)" % (
                len(d.worlds()), len(d.creatures), d.path, len(d.doc["spawns"]), len(d.doc["moves"])))
            return d

        def done(d):
            self.data = d
            self.world_box["values"] = ["%d  %s" % w for w in d.worlds()]
            self.status()

        self.app.run("Load world data", fn, done)

    def pick_world(self):
        try:
            self.world = int(self.world_var.get().split()[0])
        except (ValueError, IndexError):
            return
        self.fill()

    def clear_scan(self):
        for v in self.center:
            v.set("")
        self.fill()

    def _center(self):
        try:
            return [float(v.get()) for v in self.center], float(self.radius.get() or 0)
        except ValueError:
            return None, None

    def fill(self):
        self.tree.delete(*self.tree.get_children())
        if not self.data or self.world is None:
            return
        center, radius = self._center()
        needle = self.filter.get().strip().lower()
        units = []
        for u in self.data.units(self.world):
            if u["source"].startswith("object") and not self.show_objects.get():
                continue
            d = math.dist(center, u["position"]) if center else None
            if center and radius and d > radius:
                continue
            name = self.data.name(u["creature_id"])
            if needle and needle != str(u["creature_id"]) and needle not in name.lower():
                continue
            u["dist"], u["name"] = d, name
            units.append(u)
        key = {"dist": lambda u: (u["dist"] or 0), "creature": lambda u: u["creature_id"],
               "name": lambda u: u["name"].lower(), "source": lambda u: u["source"],
               "type": lambda u: u["entity_type"], "x": lambda u: u["position"][0],
               "y": lambda u: u["position"][1], "z": lambda u: u["position"][2],
               "state": lambda u: self.state(u)}[self.sort_key]
        units.sort(key=key)
        self.units = units[:3000]
        for i, u in enumerate(self.units):
            tag = "retired" if u["retired"] else "own" if u["spawn"] else "edited" if u["move"] else ""
            self.tree.insert("", "end", iid=str(i), tags=(tag,) if tag else (), values=(
                u["source"], u["creature_id"], u["name"], self.sp.ENTITY_TYPES.get(u["entity_type"],
                                                                                u["entity_type"]),
                *u["position"], "" if u["dist"] is None else "%.1f" % u["dist"], self.state(u)))
        self.status(len(units))

    def sort(self, col):
        self.sort_key = col
        self.fill()

    def state(self, u):
        if u["retired"]:
            return "removed"
        if u["spawn"]:
            return "own"
        if u["move"]:
            return "moved" if u["move"].get("to") else "changed"
        return ""

    def status(self, shown=None):
        if not self.data:
            return
        self.count.set("%s%d own spawns, %d edits in %s%s" % (
            "%d units shown. " % shown if shown is not None else "", len(self.data.doc["spawns"]),
            len(self.data.doc["moves"]), self.data.path, " (not yet written)" if self.dirty else ""))

    # ------------------------------------------------------------ form
    def pick_unit(self):
        sel = self.tree.selection()
        if not sel:
            return
        u = self.units[int(sel[0])]
        self.unit = u
        self.title.set("%s %d (%s) from %s" % (u["name"], u["creature_id"], self.state(u) or "as captured",
                                               u["source"]))
        self.v["creature"].set(u["creature_id"])
        self.etype.set("%d %s" % (u["entity_type"], self.sp.ENTITY_TYPES.get(u["entity_type"], "")))
        for k, val in zip(("x", "y", "z"), u["position"]):
            self.v[k].set(val)
        self.v["yaw"].set(round(math.degrees(u["rotation"][0]), 2))
        for key, f in (("level", "level"), ("faction1", "faction1"), ("faction2", "faction2"),
                       ("respawn", "respawn_time_ms"), ("display", "display_info")):
            self.v[key].set("" if u.get(f) is None else u[f])
        src = u["spawn"] or u["move"]
        self.prov.set(src.get("provenance", "guess") if src else "guess")
        self.v["basis"].set(src.get("basis", "") if src else "")

    def _num(self, key, kind=int):
        raw = self.v[key].get().strip()
        if raw == "":
            return None
        return kind(raw)

    def form_values(self):
        try:
            pos = [float(self.v[k].get()) for k in ("x", "y", "z")]
            yaw = math.radians(float(self.v["yaw"].get() or 0))
            values = {"position": pos, "rotation": [round(yaw, 6), 0.0, 0.0]}
            for key, f in (("level", "level"), ("faction1", "faction1"), ("faction2", "faction2"),
                           ("respawn", "respawn_time_ms"), ("display", "display_info")):
                values[f] = self._num(key)
            values["entity_type"] = int(self.etype.get().split()[0]) if self.etype.get().strip() else None
        except ValueError as e:
            messagebox.showwarning("Value", "Not a number: %s" % e)
            return None
        return values

    def provenance(self):
        basis = self.v["basis"].get().strip()
        if not basis:
            messagebox.showwarning("Basis", "Say in Basis why this unit is here or changed "
                                            "(the project's rule: every entry has a basis).")
            return None
        return self.prov.get(), basis

    def nudge(self, how):
        try:
            step = float(self.step.get())
            pos = [float(self.v[k].get()) for k in ("x", "y", "z")]
            rot = [math.radians(float(self.v["yaw"].get() or 0)), 0.0, 0.0]
        except ValueError:
            return
        pos, rot = self.sp.nudge(pos, rot, step, how)
        for k, val in zip(("x", "y", "z"), pos):
            self.v[k].set(val)
        self.v["yaw"].set(round(math.degrees(rot[0]), 2))

    def _changed(self, select_spawn=None):
        self.dirty = True
        keep = self.unit
        self.fill()
        for i, u in enumerate(self.units):
            if (select_spawn is not None and u["spawn"] is select_spawn) or (
                    select_spawn is None and keep and u["orig"] == keep["orig"] and
                    u["creature_id"] == keep["creature_id"]):
                self.tree.selection_set(str(i))
                self.tree.see(str(i))
                break

    def save(self):
        if not self.unit:
            return
        values, prov = self.form_values(), self.provenance()
        if values is None or prov is None:
            return
        if not self.unit["spawn"]:
            values.pop("entity_type", None)  # an edit cannot change what a unit is
            for k in ("level", "faction1", "faction2", "respawn_time_ms", "display_info"):
                if values[k] == self.unit.get(k) and not (self.unit["move"] and k in self.unit["move"]):
                    values.pop(k)  # unchanged: keep the world data's value
            values["retire"] = self.unit["retired"]
        self.data.edit_unit(self.world, self.unit, values, *prov)
        self._changed()

    def retire(self):
        if not self.unit or self.unit["spawn"]:
            return
        prov = self.provenance()
        if prov is None:
            return
        self.data.edit_unit(self.world, self.unit, {"retire": True}, *prov)
        self._changed()

    def reset(self):
        if not self.unit:
            return
        what = "Delete this own spawn?" if self.unit["spawn"] else "Back to the world data (forget the edit)?"
        if messagebox.askyesno("Reset", what):
            self.data.reset_unit(self.unit)
            self.unit = None
            self._changed()

    def new_spawn(self):
        if not self.data or self.world is None:
            return
        values, prov = self.form_values(), self.provenance()
        if values is None or prov is None:
            return
        try:
            cid = int(self.v["creature"].get())
        except ValueError:
            messagebox.showwarning("Creature", "Enter a creature id (Find… searches by name).")
            return
        etype = self.data.creation_type(cid) if cid in self.data.creatures else values["entity_type"]
        e = self.data.add_spawn(self.world, cid, values["position"], values["rotation"], etype,
                                values["level"], values["faction1"], values["faction2"],
                                values["respawn_time_ms"], *prov)
        self._changed(select_spawn=e)

    def find_creature(self):
        if not self.data:
            messagebox.showinfo("World data", "Press Load world data first.")
            return
        win = tk.Toplevel(self)
        win.title("Find a creature or object")
        win.transient(self.winfo_toplevel())
        q = tk.StringVar()
        top = ttk.Frame(win, padding=6)
        top.pack(fill="x")
        e = ttk.Entry(top, textvariable=q, width=40)
        e.pack(side="left", fill="x", expand=True)
        e.focus_set()
        box = tk.Listbox(win, width=70, height=20)
        box.pack(fill="both", expand=True, padx=6)
        found = []

        def search(_e=None):
            box.delete(0, "end")
            found[:] = self.data.find_creatures(q.get())
            for cid, name in found:
                t = self.data.creation_type(cid)
                box.insert("end", "%7d  %s   [%s]" % (cid, name, self.sp.ENTITY_TYPES.get(t, t)))

        def use(_e=None):
            sel = box.curselection()
            if sel:
                cid = found[sel[0]][0]
                self.v["creature"].set(cid)
                t = self.data.creation_type(cid)
                self.etype.set("%d %s" % (t, self.sp.ENTITY_TYPES.get(t, "")))
                win.destroy()

        e.bind("<Return>", search)
        box.bind("<Double-1>", use)
        ttk.Button(top, text="Search", command=search).pack(side="left", padx=4)
        ttk.Button(win, text="Use", command=use).pack(pady=6)

    def center_here(self):
        for var, k in zip(self.center, ("x", "y", "z")):
            var.set(self.v[k].get())
        self.fill()

    def copy_tp(self):
        try:
            pos = [float(self.v[k].get()) for k in ("x", "y", "z")]
        except ValueError:
            return
        cmd = self.sp.teleport_command(self.world or 0, pos)
        self.clipboard_clear()
        self.clipboard_append(cmd)
        self.app.write_log("Copied: %s" % cmd)

    def undo(self):
        if self.data and self.data.undo():
            self._changed()

    def write(self):
        if not self.data:
            return
        try:
            path = self.data.write()
        except self.sp.SpawnError as e:
            messagebox.showwarning("Not written", str(e))
            return
        self.dirty = False
        self.status()
        self.app.write_log("Written %s. The server reads it at start (a running server: the portal's "
                           "content editor applies it live)." % path)
