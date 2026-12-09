"""Replace one file inside a WildStar .index/.archive pair, in place.

The format is described in docs/community/protocol/archive-format.md; reading is
tools/archive/unpack.py.

A PACK file is a heap of chunks with boundary tags. Every chunk has a 16-byte
header in front of its data: the size of the chunk before it, then its own size
(both i64; data sizes rounded up to 16; negative means free). The first header
is at 0x230 (its "previous size" is the zero word NexusForever checks), so the
first chunk's data starts at 0x240. The file ends with one more "previous size"
word, the start of a header that has no chunk. Blocks are chunks; the block
table and the archive's hash table are chunks with room to spare (the hash table
of ClientDataEN has 32,768 slots for 26,515 entries).

Writing therefore does what an allocator would:

* .archive: one new chunk at the end of the heap holds the new file bytes. Its
  block number goes into a free slot of the block table, its hash into the next
  free slot of the hash table (the table is in block order, so appending keeps
  that order). Then the hash count in the info block and the file size and block
  count in the header are updated. No existing chunk moves or changes size.
* .index: the file's 56-byte entry inside its directory block is overwritten in
  place (flags, write time, sizes, SHA-1).
* Patch.index lists every .index with its size and SHA-1. Its entry for the
  changed .index is updated in place, so that list stays true.

Undo: before any byte of an existing file is overwritten, its old value is saved
in the backup directory (only the first time for each place). restore() writes
those bytes back and cuts each archive to its former length.
"""

import hashlib
import io
import json
import lzma
import os
import shutil
import struct
import sys
import tempfile
import time

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "archive"))
import unpack  # noqa: E402

HASH_ENTRY = struct.Struct("<I20sQ")   # block number, SHA-1, size
BLOCK_ENTRY = struct.Struct("<QQ")     # offset, size
FILETIME_EPOCH = 116444736000000000    # 1970-01-01 as a Windows FILETIME
FIRST_CHUNK_HEADER = 0x230
PATCH_INDEX = "Patch.index"
JOURNAL = "journal.json"


class PatchError(Exception):
    pass


def filetime_now():
    return FILETIME_EPOCH + int(time.time() * 10_000_000)


def align16(n):
    return (n + 15) // 16 * 16


def lzma_stored(data):
    """Bytes as the archives store a flag-5 file: 5 property bytes + raw LZMA1 stream."""
    filt = [{"id": lzma.FILTER_LZMA1, "lc": 3, "lp": 0, "pb": 2, "dict_size": 1 << 20}]
    raw = lzma.compress(data, format=lzma.FORMAT_RAW, filters=filt)
    return bytes([(2 * 5 + 0) * 9 + 3]) + struct.pack("<I", 1 << 20) + raw


# ---------------------------------------------------------------- reading

def read_header(fh):
    fh.seek(0)
    head = fh.read(unpack.HEADER_SIZE)
    if len(head) < unpack.HEADER_SIZE or head[:4] != unpack.PACK_MAGIC:
        raise PatchError("not a PACK file")
    size, _free, table_off, count, info_block = struct.unpack_from("<5Q", head, 0x208)
    return head, size, table_off, count, info_block


def read_blocks(fh, table_off, count):
    fh.seek(table_off)
    raw = fh.read(BLOCK_ENTRY.size * count)
    if len(raw) != BLOCK_ENTRY.size * count:
        raise PatchError("block table is cut short")
    return [BLOCK_ENTRY.unpack_from(raw, i * BLOCK_ENTRY.size) for i in range(count)]


def read_block(fh, blocks, n):
    off, size = blocks[n]
    fh.seek(off)
    return fh.read(size)


def chunk_size_at(fh, data_off):
    """The chunk size in the header in front of data at `data_off` (negative = free)."""
    fh.seek(data_off - 8)
    return struct.unpack("<q", fh.read(8))[0]


def check_heap(fh, blocks, table_off, file_size):
    """Check the chunk layout the writer relies on; returns the last chunk's size."""
    fh.seek(file_size - 8)
    last_prev = struct.unpack("<q", fh.read(8))[0]
    used = [(o, s) for o, s in blocks if s] + [(table_off, 0)]
    # every header would be tens of thousands of small reads, slow on a network or WSL drive:
    # check the first and last 64 chunks by offset and 256 spread over the rest
    by_off = sorted(used)
    step = max(1, len(by_off) // 256)
    sample = set(by_off[:64] + by_off[-64:] + by_off[::step])
    for off, size in sorted(sample):
        csize = chunk_size_at(fh, off)
        if off % 16 or csize < size or csize % 16:
            raise PatchError("chunk at %d: header says %d, block needs %d; layout not understood"
                             % (off, csize, size))
    end_chunk = max(used, key=lambda b: b[0])
    end_size = chunk_size_at(fh, end_chunk[0])
    if end_chunk[0] + end_size + 8 != file_size or abs(last_prev) != end_size:
        raise PatchError("the file does not end with the closing header after its last chunk")
    return last_prev


def find_index_entry(index_path, wanted):
    """Locate a file entry: returns (entry fields, absolute file offset of the 56-byte entry).

    `wanted` is the path inside the archive, compared without regard to case."""
    wanted = wanted.replace("\\", "/").lower()
    with open(index_path, "rb") as raw:  # one sequential read: many small ones are slow on WSL drives
        fh = io.BytesIO(raw.read())
    with fh:
        _, _, table_off, count, info_block = read_header(fh)
        blocks = read_blocks(fh, table_off, count)
        info = read_block(fh, blocks, info_block)
        if info[:4][::-1] != unpack.INDEX_MAGIC:
            raise PatchError("%s: not an index" % index_path)
        root = struct.unpack_from("<I", info, 12)[0]
        stack = [(root, "")]
        seen = set()
        while stack:
            block, prefix = stack.pop()
            if block in seen:
                raise PatchError("directory loop")
            seen.add(block)
            data = read_block(fh, blocks, block)
            subs, files = struct.unpack_from("<II", data, 0)
            files_at = 8 + 8 * subs
            names_at = files_at + unpack.FILE_ENTRY.size * files

            def name(off):
                end = data.index(b"\0", names_at + off)
                return data[names_at + off:end].decode("utf-8", "replace")

            for i in range(files):
                at = files_at + unpack.FILE_ENTRY.size * i
                fields = unpack.FILE_ENTRY.unpack_from(data, at)
                if (prefix + name(fields[0])).lower() == wanted:
                    return fields, blocks[block][0] + at
            for j in range(subs):
                n_off, sub = struct.unpack_from("<II", data, 8 + 8 * j)
                stack.append((sub, prefix + name(n_off) + "/"))
    raise PatchError("%s is not in %s" % (wanted, index_path))


def read_file(index_path, inner_path, archive_path=None):
    """The uncompressed bytes of one file (via unpack.py, with its hash check)."""
    index = parse_index(index_path)
    wanted = inner_path.replace("\\", "/").lower()
    entry = next((e for e in index.entries if e.path.lower() == wanted), None)
    if entry is None:
        raise PatchError("%s is not in %s" % (inner_path, index_path))
    archive = unpack.ArchiveData(archive_path or unpack.archive_path_for(index_path))
    try:
        return b"".join(unpack.file_data(archive, entry))
    finally:
        archive.close()


_INDEX_CACHE = {}


def parse_index(index_path):
    """unpack.Index of a local copy, cached while the file is unchanged.

    The reader walks the directory tree with thousands of small reads, which on a
    WSL or network drive (/mnt/d) take minutes for ClientData.index; one copy to
    a temporary file and parsing that takes seconds."""
    st = os.stat(index_path)
    key = (os.path.abspath(index_path), st.st_size, st.st_mtime_ns, sha1_of_file(index_path))
    hit = _INDEX_CACHE.get(key[0])
    if hit and hit[0] == key:
        return hit[1]
    with tempfile.TemporaryDirectory() as tmp:
        local = os.path.join(tmp, os.path.basename(index_path))
        shutil.copyfile(index_path, local)
        index = unpack.Index(local)
    _INDEX_CACHE[key[0]] = (key, index)
    return index


def hash_order(entries):
    """How the archive's hash table is ordered: 'block' (by block number), 'bytes' (by SHA-1) or None."""
    if all(entries[i][0] < entries[i + 1][0] for i in range(len(entries) - 1)):
        return "block"
    keys = [e[1] for e in entries]
    if all(keys[i] < keys[i + 1] for i in range(len(keys) - 1)):
        return "bytes"
    return None


def inspect_archive(archive_path):
    """Facts about an .archive that the patcher relies on, for the `inspect` command."""
    with open(archive_path, "rb") as fh:
        head, size, table_off, count, info_block = read_header(fh)
        blocks = read_blocks(fh, table_off, count)
        info = read_block(fh, blocks, info_block)
        _, hcount, hblock = struct.unpack_from("<III", info, 4)
        table = read_block(fh, blocks, hblock)
        entries = [HASH_ENTRY.unpack_from(table, i * 32) for i in range(hcount)]
        real = os.fstat(fh.fileno()).st_size
        try:
            check_heap(fh, blocks, table_off, size)
            heap = "ok"
        except PatchError as err:
            heap = str(err)
        table_capacity = chunk_size_at(fh, table_off) // BLOCK_ENTRY.size
    return {
        "file_size_header": size,
        "file_size_real": real,
        "u64_at_0x210": struct.unpack_from("<Q", head, 0x210)[0],
        "chunk_layout": heap,
        "block_count": count,
        "block_table_capacity": table_capacity,
        "hash_count": hcount,
        "hash_capacity": len(table) // HASH_ENTRY.size,
        "hash_order": hash_order(entries),
    }


# ---------------------------------------------------------------- journal

class Journal:
    """Old bytes of every place a patch overwrites, kept from the first patch on.

    One folder per backup directory: journal.json lists, per file, its original
    size and the saved regions (offset -> file with the old bytes)."""

    def __init__(self, backup_dir):
        self.dir = backup_dir
        self.path = os.path.join(backup_dir, JOURNAL)
        if os.path.exists(self.path):
            with open(self.path) as fh:
                self.data = json.load(fh)
        else:
            self.data = {"created": time.strftime("%Y-%m-%d %H:%M:%S"), "files": {}}

    def _save(self):
        os.makedirs(self.dir, exist_ok=True)
        tmp = self.path + ".tmp"
        with open(tmp, "w") as fh:
            json.dump(self.data, fh, indent=2)
        os.replace(tmp, self.path)

    def track(self, path):
        key = os.path.basename(path)
        if key not in self.data["files"]:
            self.data["files"][key] = {"size": os.path.getsize(path), "regions": []}
            self._save()
        return self.data["files"][key]

    def overwrite(self, fh, path, offset, data):
        """Write `data` at `offset` of the open file, saving the old bytes first."""
        rec = self.track(path)
        if offset < rec["size"]:
            end = min(offset + len(data), rec["size"])
            covered = any(r["offset"] <= offset and end <= r["offset"] + r["length"] for r in rec["regions"])
            if not covered:
                fh.seek(offset)
                old = fh.read(end - offset)
                name = "%s.%d.bin" % (os.path.basename(path), offset)
                os.makedirs(self.dir, exist_ok=True)
                with open(os.path.join(self.dir, name), "wb") as out:
                    out.write(old)
                rec["regions"].append({"offset": offset, "length": len(old), "file": name})
                self._save()
        fh.seek(offset)
        fh.write(data)

    def restore(self, folder):
        """Write every saved region back and cut files to their former size."""
        done = []
        for key, rec in self.data["files"].items():
            path = os.path.join(folder, key)
            if not os.path.exists(path):
                raise PatchError("%s is missing" % path)
            if os.path.getsize(path) < rec["size"]:
                raise PatchError("%s is shorter than before the patch; restore it from a full copy" % path)
            with open(path, "r+b") as fh:
                for r in rec["regions"]:
                    with open(os.path.join(self.dir, r["file"]), "rb") as src:
                        old = src.read()
                    fh.seek(r["offset"])
                    fh.write(old)
                fh.truncate(rec["size"])
            done.append(key)
        for rec in self.data["files"].values():
            for r in rec["regions"]:
                os.remove(os.path.join(self.dir, r["file"]))
        os.remove(self.path)
        return done


def sha1_of_file(path):
    h = hashlib.sha1()
    with open(path, "rb") as fh:
        for chunk in iter(lambda: fh.read(1 << 20), b""):
            h.update(chunk)
    return h.digest()


# ---------------------------------------------------------------- writing

def replace_file(index_path, inner_path, content, backup_dir, compress=False, archive_path=None):
    """Put `content` in place of the file `inner_path` of this pair. Returns a short report."""
    archive_path = archive_path or unpack.archive_path_for(index_path)
    fields, entry_at = find_index_entry(index_path, inner_path)
    n_off, _flags, _wt, _size, _stored, old_sha1, unknown = fields

    flags = unpack.FLAG_LZMA if compress else unpack.FLAG_STORED
    stored = lzma_stored(content) if compress else content
    sha1 = hashlib.sha1(stored).digest()
    journal = Journal(backup_dir)
    journal.track(archive_path)  # remember the size before anything is appended

    with open(archive_path, "r+b") as fh:
        head, size, table_off, count, info_block = read_header(fh)
        if os.fstat(fh.fileno()).st_size != size:
            raise PatchError("%s: header and file disagree on the size" % archive_path)
        blocks = read_blocks(fh, table_off, count)
        check_heap(fh, blocks, table_off, size)
        info = bytearray(read_block(fh, blocks, info_block))
        if bytes(info[:4][::-1]) != unpack.ARCHIVE_MAGIC:
            raise PatchError("%s: not an archive" % archive_path)
        _, hcount, hblock = struct.unpack_from("<III", info, 4)
        hash_off, hash_len = blocks[hblock]
        entries = [HASH_ENTRY.unpack_from(read_block(fh, blocks, hblock), i * 32) for i in range(hcount)]
        order = hash_order(entries)
        known = {e[1] for e in entries}

        if sha1 not in known:
            if order != "block":
                raise PatchError("%s: hash table is not in block order; layout not understood" % archive_path)
            if (hcount + 1) * HASH_ENTRY.size > hash_len:
                raise PatchError("%s: hash table is full" % archive_path)
            table_capacity = chunk_size_at(fh, table_off) // BLOCK_ENTRY.size
            if count + 1 > table_capacity:
                raise PatchError("%s: block table is full" % archive_path)

            # new chunk at the end: the closing word (previous size) is already there
            chunk = align16(len(stored))
            data_off = size + 8
            if data_off % 16:
                raise PatchError("%s: end of file is not where a chunk can start" % archive_path)
            fh.seek(size)
            fh.write(struct.pack("<q", chunk) + stored + b"\0" * (chunk - len(stored)) + struct.pack("<q", chunk))
            new_size = data_off + chunk + 8
            fh.flush()

            new_block = count
            journal.overwrite(fh, archive_path, table_off + BLOCK_ENTRY.size * new_block,
                              BLOCK_ENTRY.pack(data_off, len(stored)))
            journal.overwrite(fh, archive_path, hash_off + HASH_ENTRY.size * hcount,
                              HASH_ENTRY.pack(new_block, sha1, len(stored)))
            struct.pack_into("<I", info, 8, hcount + 1)
            journal.overwrite(fh, archive_path, blocks[info_block][0], bytes(info))
            new_head = bytearray(head)
            struct.pack_into("<Q", new_head, 0x208, new_size)
            struct.pack_into("<Q", new_head, 0x220, count + 1)
            journal.overwrite(fh, archive_path, 0, bytes(new_head[:0x240]))
        fh.flush()
        os.fsync(fh.fileno())

    with open(index_path, "r+b") as fh:
        journal.overwrite(fh, index_path, entry_at, unpack.FILE_ENTRY.pack(
            n_off, flags, filetime_now(), len(content), len(stored), sha1, unknown))
        fh.flush()
        os.fsync(fh.fileno())

    update_patch_index(os.path.dirname(os.path.abspath(index_path)), index_path, journal)

    back = read_file(index_path, inner_path, archive_path)
    if back != content:
        raise PatchError("read-back of %s does not match what was written" % inner_path)
    return {"file": inner_path, "old_sha1": old_sha1.hex(), "new_sha1": sha1.hex(),
            "bytes": len(content), "stored": len(stored), "hash_order": order}


def update_patch_index(folder, index_path, journal):
    """Keep Patch.index's entry for this .index true: size and SHA-1 of the whole file.

    The entry's write time stays; the .index file's own modification time is set
    to it instead (see sync_index_time)."""
    patch_index = os.path.join(folder, PATCH_INDEX)
    if not os.path.exists(patch_index):
        return False
    name = os.path.basename(index_path)
    fields, at = find_index_entry(patch_index, name)
    n_off, flags, write_time, _size, _stored, _sha1, unknown = fields
    size = os.path.getsize(index_path)
    with open(patch_index, "r+b") as fh:
        journal.overwrite(fh, patch_index, at, unpack.FILE_ENTRY.pack(
            n_off, flags, write_time, size, size, sha1_of_file(index_path), unknown))
    sync_index_time(folder, index_path)
    return True


def sync_index_time(folder, index_path):
    """Set the .index file's modification time to its write time in Patch.index.

    Before it starts the game, WildStar64.exe compares every .index in Patch with
    its entry in Patch.index: the size must be equal and the file's last-write
    time within 2 seconds of the entry's (docs/community/linux-client.md, "Why the
    file times in Patch matter"). Otherwise it starts the old patcher instead of
    the game. Any write to an .index changes its time, so it is set back here."""
    patch_index = os.path.join(folder, PATCH_INDEX)
    if not os.path.exists(patch_index):
        return False
    fields, _at = find_index_entry(patch_index, os.path.basename(index_path))
    write_time = fields[2]
    ns = (write_time - FILETIME_EPOCH) * 100
    os.utime(index_path, ns=(ns, ns))
    return True


def restore(backup_dir, folder):
    """Undo every patch recorded in the backup directory for the files in `folder`."""
    if not os.path.exists(os.path.join(backup_dir, JOURNAL)):
        return []
    done = Journal(backup_dir).restore(folder)
    for name in done:  # writing them back changed their times
        if name.lower().endswith(".index") and name != PATCH_INDEX:
            sync_index_time(folder, os.path.join(folder, name))
    return done

# ---------------------------------------------------------------- diagnosis

def _hex(b):
    return b.hex(" ")


def diagnose_pack(path, out=print):
    """Raw facts about a PACK file's layout, to find out what a writer must keep."""
    with open(path, "rb") as fh:
        head, size, table_off, count, info_block = read_header(fh)
        blocks = read_blocks(fh, table_off, count)
        real = os.fstat(fh.fileno()).st_size
        out("  header 0x200-0x240: %s" % _hex(head[0x200:0x240]))
        w210 = struct.unpack_from("<Q", head, 0x210)[0]
        w238 = struct.unpack_from("<q", head, 0x238)[0]
        out("  0x210 = %d (0x%x), 0x238 = %d (signed)" % (w210, w210, w238))
        if 0 < w210 < real:
            fh.seek(w210)
            out("  bytes at 0x210's value: %s" % _hex(fh.read(48)))
            hits = [i for i, (o, s) in enumerate(blocks) if o == w210 or o == w210 + 8 or o == w210 + 16]
            out("  blocks starting at/after it: %s" % hits[:5])
        fh.seek(max(0, real - 48))
        out("  last 48 bytes: %s" % _hex(fh.read(48)))

        order = sorted((o, s, i) for i, (o, s) in enumerate(blocks) if s)
        out("  first blocks by offset (offset, size, block no., u64 at -16, u64 at -8, gap to next):")
        picks = order[:6] + [x for x in order[-3:] if x not in order[:6]]
        for k, (o, s, i) in enumerate(picks):
            fh.seek(o - 16)
            m16, m8 = struct.unpack("<qq", fh.read(16))
            j = order.index((o, s, i))
            nxt = order[j + 1][0] if j + 1 < len(order) else real
            out("    %12d %10d #%-6d %14d %14d gap %d" % (o, s, i, m16, m8, nxt - (o + s)))
        gaps = {}
        sizes_vs_m8 = {"m8==size": 0, "m8==-size": 0, "m8==size+8": 0, "m8==align16(size)+8": 0, "other": 0}
        for j, (o, s, i) in enumerate(order):
            nxt = order[j + 1][0] if j + 1 < len(order) else real
            g = nxt - (o + s)
            gaps[g] = gaps.get(g, 0) + 1
        for o, s, i in order[:2000]:
            fh.seek(o - 8)
            m8 = struct.unpack("<q", fh.read(8))[0]
            if m8 == s:
                sizes_vs_m8["m8==size"] += 1
            elif m8 == -s:
                sizes_vs_m8["m8==-size"] += 1
            elif m8 == s + 8:
                sizes_vs_m8["m8==size+8"] += 1
            elif m8 == (s + 15) // 16 * 16 + 8:
                sizes_vs_m8["m8==align16(size)+8"] += 1
            else:
                sizes_vs_m8["other"] += 1
        top = sorted(gaps.items(), key=lambda kv: -kv[1])[:10]
        out("  gaps between blocks (gap: count): %s" % ", ".join("%d: %d" % kv for kv in top))
        out("  u64 before a block, first 2000 blocks: %s" % sizes_vs_m8)
        tprev = [x for x in order if x[0] < table_off]
        tnext = [x for x in order if x[0] >= table_off]
        out("  block table at %d..%d; block before ends at %s, next block starts at %s"
            % (table_off, table_off + 16 * count, tprev[-1][0] + tprev[-1][1] if tprev else None,
               tnext[0][0] if tnext else None))
        fh.seek(table_off - 16)
        out("  16 bytes before the block table: %s" % _hex(fh.read(16)))

        info = read_block(fh, blocks, info_block)
        if info[:4][::-1] == unpack.ARCHIVE_MAGIC:
            _, hcount, hblock = struct.unpack_from("<III", info, 4)
            table = read_block(fh, blocks, hblock)
            slots = len(table) // 32
            ents = [HASH_ENTRY.unpack_from(table, i * 32) for i in range(slots)]
            used = [i for i, e in enumerate(ents) if e[1] != b"\0" * 20]
            out("  hash table: %d slots, count %d, used slots %d, used beyond count %d"
                % (slots, hcount, len(used), sum(1 for i in used if i >= hcount)))
            for i in range(min(3, slots)):
                e = ents[i]
                out("    slot %d: block %d sha1 %s size %d" % (i, e[0], e[1].hex(), e[2]))
            live = [ents[i] for i in used]

            def frac(key):
                ks = [key(e) for e in live]
                return "%.3f" % (sum(1 for a, b in zip(ks, ks[1:]) if a <= b) / max(1, len(ks) - 1))
            out("  sorted fraction: memcmp %s, reversed bytes %s, u32le[0] %s, u32le[16] %s, block %s, size %s"
                % (frac(lambda e: e[1]), frac(lambda e: e[1][::-1]),
                   frac(lambda e: struct.unpack_from("<I", e[1], 0)[0]),
                   frac(lambda e: struct.unpack_from("<I", e[1], 16)[0]),
                   frac(lambda e: e[0]), frac(lambda e: e[2])))
            for name, key in (("u32le[0]", lambda h: struct.unpack_from("<I", h, 0)[0]),
                              ("u32be[0]", lambda h: struct.unpack_from(">I", h, 0)[0]),
                              ("u32le[16]", lambda h: struct.unpack_from("<I", h, 16)[0])):
                hit = sum(1 for i in used if key(ents[i][1]) % slots == i)
                out("  open addressing by %s mod slots: %d of %d entries in their home slot" % (name, hit, len(used)))
