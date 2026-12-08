"""Read and change WildStar language files (en-US.bin, de-DE.bin, fr-FR.bin).

Layout (all little-endian; NexusForever's TextTableHeader names the fields):

    0x00  "XETL" on disk (u32 "LTEX"), u32 version
    0x08  u32 language, u32 unknown
    0x10  u64 length, u64 offset of the language tag name     (UTF-16, e.g. "en-US")
    0x20  u64 length, u64 offset of the short name
    0x30  u64 length, u64 offset of the long name
    0x40  u64 entry count, u64 entry offset
    0x50  u64 string store length (UTF-16 units), u64 string store offset
    0x60  end of header; every offset above counts from here

Entries are (u32 text id, u32 offset into the store in UTF-16 units), sorted by
id. Strings are NUL-terminated UTF-16LE.

Changes are made without moving anything that does not have to move: a changed
or new text is appended to the end of the string store, so existing offsets stay
valid. New entries are inserted in id order, which moves the store by eight
bytes per entry (plus the same alignment padding the file used before); store
offsets are relative to the store, so they do not change.
"""

import struct

HEADER = 0x60
MAGIC = b"XETL"


class TextBinError(Exception):
    pass


class TextBin:
    def __init__(self, data):
        if data[:4] != MAGIC:
            raise TextBinError("not a language file")
        self.data = bytes(data)
        (self.tag_len, self.tag_off, self.short_len, self.short_off, self.long_len,
         self.long_off, self.count, self.entry_off, self.store_len, self.store_off) = \
            struct.unpack_from("<10Q", data, 0x10)
        self.entries = [struct.unpack_from("<II", data, HEADER + self.entry_off + 8 * i)
                        for i in range(self.count)]
        store_at = HEADER + self.store_off
        self.store = bytearray(data[store_at:store_at + 2 * self.store_len])
        self.trailer = data[store_at + 2 * self.store_len:]
        self.prefix = data[HEADER:HEADER + self.entry_off]  # the language names
        self._check_layout()

    def _check_layout(self):
        for off, length in ((self.tag_off, self.tag_len), (self.short_off, self.short_len),
                            (self.long_off, self.long_len)):
            if length and off + 2 * length > self.entry_off:
                raise TextBinError("language names are not in front of the entries; layout unknown")
        ids = [e[0] for e in self.entries]
        if any(ids[i] >= ids[i + 1] for i in range(len(ids) - 1)):
            raise TextBinError("entries are not sorted by id")
        gap = self.store_off - (self.entry_off + 8 * self.count)
        if gap < 0:
            raise TextBinError("string store overlaps the entries")
        self.align = None
        for a in (1, 2, 4, 8, 16, 32, 64):
            if align_up(self.entry_off + 8 * self.count, a) == self.store_off:
                self.align = a
                break
        if self.align is None:
            raise TextBinError("padding before the string store (%d bytes) follows no alignment" % gap)
        if self.data[HEADER + self.entry_off + 8 * self.count:HEADER + self.store_off].strip(b"\0"):
            raise TextBinError("non-zero bytes between entries and store")

    @property
    def language_tag(self):
        start = HEADER + self.tag_off
        return self.data[start:start + 2 * self.tag_len].decode("utf-16-le").rstrip("\0")

    def _string(self, off):
        start = 2 * off
        end = start
        while end + 1 < len(self.store) and self.store[end:end + 2] != b"\0\0":
            end += 2
        return self.store[start:end].decode("utf-16-le", "replace")

    def texts(self):
        return {tid: self._string(off) for tid, off in self.entries}

    def get(self, text_id):
        for tid, off in self.entries:
            if tid == text_id:
                return self._string(off)
        return None

    def max_id(self):
        return self.entries[-1][0] if self.entries else 0

    def _append_string(self, text):
        if "\0" in text:
            raise TextBinError("text contains a NUL character")
        if len(self.store) % 2:
            raise TextBinError("string store has an odd length")
        off = len(self.store) // 2
        self.store += text.encode("utf-16-le") + b"\0\0"
        return off

    def set(self, text_id, text):
        """Change a text, or add it when the id is new."""
        off = self._append_string(text)
        for i, (tid, _old) in enumerate(self.entries):
            if tid == text_id:
                self.entries[i] = (tid, off)
                return "changed"
            if tid > text_id:
                self.entries.insert(i, (text_id, off))
                return "added"
        self.entries.append((text_id, off))
        return "added"

    def to_bytes(self):
        count = len(self.entries)
        entry_off = self.entry_off
        store_off = align_up(entry_off + 8 * count, self.align)
        head = bytearray(self.data[:HEADER])
        struct.pack_into("<4Q", head, 0x40, count, entry_off, len(self.store) // 2, store_off)
        out = bytearray(head)
        out += self.prefix
        for tid, off in self.entries:
            out += struct.pack("<II", tid, off)
        out += b"\0" * (HEADER + store_off - len(out))
        out += self.store
        out += self.trailer
        return bytes(out)


def align_up(n, a):
    return (n + a - 1) // a * a
