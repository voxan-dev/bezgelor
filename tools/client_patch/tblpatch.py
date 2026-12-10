"""Change and add rows in WildStar .tbl game tables.

Layout (little-endian; field names after NexusForever's GameTableHeader, see also
tools/tbl_extractor/tbl_extractor.py, which reads the same files):

    0x00  "DTBL" on disk (u32 "LBTD"), u32 version
    0x08  u64 name length, u64 unknown, u64 record size, u64 field count,
          u64 field offset, u64 record count, u64 total record size,
          u64 record offset, u64 max id, u64 lookup offset, u64 unknown
    0x60  end of header; every offset above counts from here

The record block holds `record count` records of `record size` bytes, then the
strings of string fields (UTF-16LE). A string field is eight bytes holding the
offset of its text counted from the start of the record block. `total record
size` covers records and strings. The lookup is `max id` u32 values: for each id
the index of its record, or 0xFFFFFFFF.

To add a row we copy an existing row, set the given fields and insert it in id
order. The strings then sit one record further on, so every string offset grows
by the record size. The lookup is rebuilt. Before anything is changed the file's
own lookup is compared with one rebuilt from the records, which checks that we
understand the layout of this particular file; any mismatch stops the patch.
"""

import struct

HEADER = 0x60
SIGNATURE = 0x4454424C
FIELD = struct.Struct("<QQHHI")

UINT, FLOAT, BOOL, ULONG, STRING = 3, 4, 11, 20, 130
SIZES = {UINT: 4, FLOAT: 4, BOOL: 4, ULONG: 8, STRING: 8}
NONE = 0xFFFFFFFF


class TblError(Exception):
    pass


def align_up(n, a):
    return (n + a - 1) // a * a


def alignment_of(n):
    for a in (16, 8, 4, 2):
        if n % a == 0:
            return a
    return 1


class Tbl:
    def __init__(self, data):
        self.data = bytes(data)
        h = struct.unpack_from("<II11Q", data, 0)
        if h[0] != SIGNATURE:
            raise TblError("not a .tbl file")
        (self.name_len, _u1, self.record_size, self.field_count, self.field_off,
         self.record_count, self.total_size, self.record_off, self.max_id,
         self.lookup_off, _u2) = h[2:]
        self._read_fields()
        start = HEADER + self.record_off
        self.records = [bytearray(data[start + i * self.record_size:start + (i + 1) * self.record_size])
                        for i in range(self.record_count)]
        records_end = start + self.record_count * self.record_size
        self.strings = data[records_end:start + self.total_size]
        lk = HEADER + self.lookup_off
        self.lookup = list(struct.unpack_from("<%dI" % self.max_id, data, lk))
        self.trailer = data[lk + 4 * self.max_id:]
        self._check_layout()

    def _read_fields(self):
        at = HEADER + self.field_off
        names_at = align_up(at + FIELD.size * self.field_count, 16)
        self.fields = []
        offset = 0
        for i in range(self.field_count):
            name_len, name_off, ftype, _u2, _u3 = FIELD.unpack_from(self.data, at + FIELD.size * i)
            start = names_at + name_off
            name = self.data[start:start + 2 * name_len].decode("utf-16-le", "replace").rstrip("\0")
            if ftype not in SIZES:
                raise TblError("field %s has unknown type %d" % (name, ftype))
            if ftype in (ULONG, STRING):
                offset = align_up(offset, 8)
            self.fields.append((name or "field_%d" % i, ftype, offset))
            offset += SIZES[ftype]
        if offset > self.record_size or self.record_size - offset >= 8:
            raise TblError("fields take %d bytes, records are %d" % (offset, self.record_size))
        self.by_name = {f[0]: f for f in self.fields}

    def _check_layout(self):
        if self.fields[0][1] != UINT or self.fields[0][2] != 0:
            raise TblError("first field is not a u32 id")
        if self.lookup_off < self.record_off + self.total_size:
            raise TblError("lookup is not behind the record block")
        gap = self.data[HEADER + self.record_off + self.total_size:HEADER + self.lookup_off]
        if gap.strip(b"\0"):
            raise TblError("non-zero bytes between record block and lookup")
        if self.lookup != self._build_lookup(self.records, self.max_id):
            raise TblError("the file's lookup does not match its records; layout not understood")
        self.lookup_align = alignment_of(self.lookup_off)
        self._strings_before = [self.row(i) for i in range(len(self.records))]

    def _build_lookup(self, records, max_id):
        lookup = [NONE] * max_id
        for i, rec in enumerate(records):
            rid = struct.unpack_from("<I", rec, 0)[0]
            if rid >= max_id:
                raise TblError("id %d is not below max id %d" % (rid, max_id))
            lookup[rid] = i
        return lookup

    def ids(self):
        return [struct.unpack_from("<I", r, 0)[0] for r in self.records]

    def index_of(self, rid):
        return self.lookup[rid] if rid < len(self.lookup) and self.lookup[rid] != NONE else None

    def _value(self, rec, field, strings, records_len):
        name, ftype, off = field
        if ftype == UINT:
            return struct.unpack_from("<I", rec, off)[0]
        if ftype == FLOAT:
            return round(struct.unpack_from("<f", rec, off)[0], 6)
        if ftype == BOOL:
            return struct.unpack_from("<I", rec, off)[0] != 0
        if ftype == ULONG:
            return struct.unpack_from("<Q", rec, off)[0]
        lo, hi = struct.unpack_from("<II", rec, off)
        sofs = max(lo, hi)
        if not sofs:
            return ""
        start = sofs - records_len
        end = start
        while end + 1 < len(strings) and strings[end:end + 2] != b"\0\0":
            end += 2
        return strings[start:end].decode("utf-16-le", "replace")

    def row(self, index):
        rec = self.records[index]
        rl = len(self.records) * self.record_size
        return {f[0]: self._value(rec, f, self.strings, rl) for f in self.fields}

    def row_by_id(self, rid):
        i = self.index_of(rid)
        return None if i is None else self.row(i)

    def _set(self, rec, name, value):
        if name not in self.by_name:
            raise TblError("no field %s; fields: %s" % (name, ", ".join(f[0] for f in self.fields)))
        _, ftype, off = self.by_name[name]
        if ftype == UINT:
            struct.pack_into("<I", rec, off, int(value))
        elif ftype == FLOAT:
            struct.pack_into("<f", rec, off, float(value))
        elif ftype == BOOL:
            struct.pack_into("<I", rec, off, 1 if value in (True, 1, "1", "true", "True") else 0)
        elif ftype == ULONG:
            struct.pack_into("<Q", rec, off, int(value))
        else:
            self._set_string(rec, off, str(value))

    def _set_string(self, rec, off, text):
        """Append `text` to the string block and point the field at it. The old text stays
        in the block unused (other rows never share it with us, but it costs nothing)."""
        if "\0" in text:
            raise TblError("a text cannot contain a NUL character")
        if not text:
            struct.pack_into("<II", rec, off, 0, 0)
            return
        strings = bytearray(self.strings)
        if len(strings) % 2:
            strings += b"\0"
        at = len(self.records) * self.record_size + len(strings)
        strings += text.encode("utf-16-le") + b"\0\0"
        self.strings = bytes(strings)
        struct.pack_into("<II", rec, off, at, 0)

    def set_fields(self, rid, values):
        i = self.index_of(rid)
        if i is None:
            raise TblError("no row with id %d" % rid)
        for k, v in values.items():
            if k == self.fields[0][0]:
                raise TblError("change the id by adding a row instead")
            self._set(self.records[i], k, v)
        self._strings_before[i] = None

    def add_row(self, new_id, like_id, values):
        """Insert a copy of row `like_id` with id `new_id` and the given field values."""
        if self.index_of(new_id) is not None:
            raise TblError("id %d already exists" % new_id)
        src = self.index_of(like_id)
        if src is None:
            raise TblError("no row with id %d to copy" % like_id)
        rec = bytearray(self.records[src])
        struct.pack_into("<I", rec, 0, new_id)
        for k, v in values.items():
            self._set(rec, k, v)
        # every string offset (in all rows, the new one too) moves by one record
        for r in self.records + [rec]:
            for _, ftype, off in self.fields:
                if ftype == STRING:
                    lo, hi = struct.unpack_from("<II", r, off)
                    struct.pack_into("<II", r, off, lo + self.record_size if lo else 0,
                                     hi + self.record_size if hi else 0)
        ids = self.ids()
        pos = len(ids)
        if all(ids[i] < ids[i + 1] for i in range(len(ids) - 1)):
            pos = next((i for i, x in enumerate(ids) if x > new_id), len(ids))
        self.records.insert(pos, rec)
        self._strings_before.insert(pos, None)
        self.max_id = max(self.max_id, new_id + 1)
        self.lookup = self._build_lookup(self.records, self.max_id)
        return pos

    def remove_row(self, rid):
        """Take the row out. Its strings stay in the block, unused; every other string offset
        moves one record back, as the records before the strings are one fewer."""
        i = self.index_of(rid)
        if i is None:
            raise TblError("no row with id %d" % rid)
        del self.records[i]
        del self._strings_before[i]
        for r in self.records:
            for _, ftype, off in self.fields:
                if ftype == STRING:
                    lo, hi = struct.unpack_from("<II", r, off)
                    struct.pack_into("<II", r, off, lo - self.record_size if lo else 0,
                                     hi - self.record_size if hi else 0)
        self.lookup = self._build_lookup(self.records, self.max_id)

    def field_type(self, name):
        return {UINT: "uint", FLOAT: "float", BOOL: "bool", ULONG: "ulong", STRING: "string"}[self.by_name[name][1]]

    def to_bytes(self):
        records = b"".join(self.records)
        block = records + self.strings
        total = len(block)
        lookup_off = align_up(self.record_off + total, self.lookup_align)
        lookup = self._build_lookup(self.records, self.max_id)
        head = bytearray(self.data[:HEADER])
        struct.pack_into("<Q", head, 0x30, len(self.records))
        struct.pack_into("<Q", head, 0x38, total)
        struct.pack_into("<Q", head, 0x48, self.max_id)
        struct.pack_into("<Q", head, 0x50, lookup_off)
        out = bytearray(head)
        out += self.data[HEADER:HEADER + self.record_off]
        out += block
        out += b"\0" * (HEADER + lookup_off - len(out))
        out += struct.pack("<%dI" % len(lookup), *lookup)
        out += self.trailer
        result = bytes(out)
        self._verify(result)
        return result

    def _verify(self, result):
        """Parse what we wrote; every old row must read back with the same values."""
        again = Tbl(result)
        for i, before in enumerate(self._strings_before):
            if before is not None and again.row(i) != before:
                raise TblError("row %d reads back differently after the change" % i)
