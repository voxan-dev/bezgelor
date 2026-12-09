"""Replace one file inside a WildStar .index/.archive pair, in place.

The format is described in docs/community/protocol/archive-format.md; reading is
tools/archive/unpack.py. Writing changes as little as possible, so that a 13 GB
ClientData.archive never has to be copied or rewritten:

* .archive: the new file bytes, a new copy of the hash table (with the new hash
  added) and a new block table are appended at the end. Then the 16-byte info
  block (hash count, hash table block) and the header (file size, block table
  offset, block count) are overwritten in place. Every old block stays where it
  was, so all other files read exactly as before.
* .index: the file's 56-byte entry inside its directory block is overwritten in
  place (flags, write time, sizes, SHA-1). Nothing moves.

Undo needs only what was overwritten, so before the first change to a pair a
journal is written to the backup directory: the whole .index (small), and for
the .archive its original length, its first HEADER_SIZE bytes and its info block.
restore() truncates the archive to its old length and writes those bytes back.
"""

import hashlib
import json
import lzma
import os
import shutil
import struct
import sys
import time

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "archive"))
import unpack  # noqa: E402

HASH_ENTRY = struct.Struct("<I20sQ")   # block number, SHA-1, size
BLOCK_ENTRY = struct.Struct("<QQ")     # offset, size
FILETIME_EPOCH = 116444736000000000    # 1970-01-01 as a Windows FILETIME
JOURNAL = "journal.json"


class PatchError(Exception):
    pass


def filetime_now():
    return FILETIME_EPOCH + int(time.time() * 10_000_000)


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
    size, _zero, table_off, count, info_block = struct.unpack_from("<5Q", head, 0x208)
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


def find_index_entry(index_path, wanted):
    """Locate a file entry: returns (entry fields, absolute file offset of the 56-byte entry).

    `wanted` is the path inside the archive, compared without regard to case."""
    wanted = wanted.replace("\\", "/").lower()
    with open(index_path, "rb") as fh:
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
    index = unpack.Index(index_path)
    wanted = inner_path.replace("\\", "/").lower()
    entry = next((e for e in index.entries if e.path.lower() == wanted), None)
    if entry is None:
        raise PatchError("%s is not in %s" % (inner_path, index_path))
    archive = unpack.ArchiveData(archive_path or unpack.archive_path_for(index_path))
    try:
        return b"".join(unpack.file_data(archive, entry))
    finally:
        archive.close()


def hash_order(entries):
    """How the archive's hash table is ordered: 'bytes' (memcmp of the SHA-1), or None."""
    keys = [e[1] for e in entries]
    if all(keys[i] < keys[i + 1] for i in range(len(keys) - 1)):
        return "bytes"
    return None


def block_alignment(blocks):
    """The largest power of two (up to 4096) that every non-empty block offset is a multiple of."""
    align = 4096
    for off, size in blocks:
        if size:
            while align > 1 and off % align:
                align //= 2
    return align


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
    last_end = max(off + s for off, s in blocks)
    table_is_block = [i for i, (off, s) in enumerate(blocks) if off == table_off and s]
    return {
        "file_size_header": size,
        "file_size_real": real,
        "u64_at_0x210": struct.unpack_from("<Q", head, 0x210)[0],
        "u64_at_0x230": struct.unpack_from("<Q", head, 0x230)[0],
        "u64_at_0x238": struct.unpack_from("<Q", head, 0x238)[0],
        "block_count": count,
        "block_table_offset": table_off,
        "block_table_end": table_off + 16 * count,
        "last_block_end": last_end,
        "block_table_is_listed_as_block": table_is_block,
        "info_block": info_block,
        "hash_table_block": hblock,
        "hash_count": hcount,
        "hash_table_block_size": blocks[hblock][1],
        "hash_order": hash_order(entries),
        "block_alignment": block_alignment(blocks),
        "free_blocks_size0": sum(1 for off, s in blocks if s == 0),
    }


# ---------------------------------------------------------------- journal

def journal_dir(backup_dir, index_path):
    return os.path.join(backup_dir, os.path.splitext(os.path.basename(index_path))[0])


def ensure_journal(backup_dir, index_path, archive_path):
    """Save what a patch will overwrite, once: later patches keep the first journal,
    so restore() always returns to the state before the first patch."""
    jdir = journal_dir(backup_dir, index_path)
    jfile = os.path.join(jdir, JOURNAL)
    if os.path.exists(jfile):
        return jfile
    os.makedirs(jdir, exist_ok=True)
    shutil.copy2(index_path, os.path.join(jdir, os.path.basename(index_path)))
    with open(archive_path, "rb") as fh:
        head, size, table_off, count, info_block = read_header(fh)
        blocks = read_blocks(fh, table_off, count)
        info_off, info_size = blocks[info_block]
        info = read_block(fh, blocks, info_block)
        real = os.fstat(fh.fileno()).st_size
    with open(os.path.join(jdir, "archive-head.bin"), "wb") as fh:
        fh.write(head)
    with open(os.path.join(jdir, "archive-info.bin"), "wb") as fh:
        fh.write(info)
    tmp = jfile + ".tmp"
    with open(tmp, "w") as fh:
        json.dump({
            "index": os.path.abspath(index_path),
            "index_size": os.path.getsize(index_path),
            "index_sha1": sha1_of_file(index_path),
            "archive": os.path.abspath(archive_path),
            "archive_size": real,
            "info_offset": info_off,
            "info_size": info_size,
            "created": time.strftime("%Y-%m-%d %H:%M:%S"),
        }, fh, indent=2)
    os.replace(tmp, jfile)
    return jfile


def sha1_of_file(path):
    h = hashlib.sha1()
    with open(path, "rb") as fh:
        for chunk in iter(lambda: fh.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def restore(backup_dir, index_path):
    """Undo every patch of this pair: archive back to its old length and bytes, index copied back."""
    jdir = journal_dir(backup_dir, index_path)
    jfile = os.path.join(jdir, JOURNAL)
    if not os.path.exists(jfile):
        raise PatchError("no journal for %s in %s" % (os.path.basename(index_path), backup_dir))
    with open(jfile) as fh:
        j = json.load(fh)
    archive_path = os.path.splitext(index_path)[0] + ".archive"
    if os.path.getsize(archive_path) < j["archive_size"]:
        raise PatchError("%s is shorter than before the patch; restore it from a full copy" % archive_path)
    with open(os.path.join(jdir, "archive-head.bin"), "rb") as fh:
        head = fh.read()
    with open(os.path.join(jdir, "archive-info.bin"), "rb") as fh:
        info = fh.read()
    with open(archive_path, "r+b") as fh:
        fh.seek(0)
        fh.write(head)
        fh.seek(j["info_offset"])
        fh.write(info)
        fh.truncate(j["archive_size"])
    shutil.copy2(os.path.join(jdir, os.path.basename(index_path)), index_path)
    if sha1_of_file(index_path) != j["index_sha1"]:
        raise PatchError("restored index does not match the journal")
    shutil.rmtree(jdir)


# ---------------------------------------------------------------- writing

def replace_file(index_path, inner_path, content, backup_dir, compress=False, archive_path=None):
    """Put `content` in place of the file `inner_path` of this pair. Returns a short report."""
    archive_path = archive_path or unpack.archive_path_for(index_path)
    fields, entry_at = find_index_entry(index_path, inner_path)
    n_off, _flags, _wt, _size, _stored, old_sha1, unknown = fields

    flags = unpack.FLAG_LZMA if compress else unpack.FLAG_STORED
    stored = lzma_stored(content) if compress else content
    sha1 = hashlib.sha1(stored).digest()

    ensure_journal(backup_dir, index_path, archive_path)

    with open(archive_path, "r+b") as fh:
        head, size, table_off, count, info_block = read_header(fh)
        if struct.unpack_from("<Q", head, 0x230)[0] != 0:
            raise PatchError("unexpected non-zero word at 0x230 of %s" % archive_path)
        blocks = read_blocks(fh, table_off, count)
        info = bytearray(read_block(fh, blocks, info_block))
        if bytes(info[:4][::-1]) != unpack.ARCHIVE_MAGIC:
            raise PatchError("%s: not an archive" % archive_path)
        _, hcount, hblock = struct.unpack_from("<III", info, 4)
        table = read_block(fh, blocks, hblock)
        entries = [HASH_ENTRY.unpack_from(table, i * 32) for i in range(hcount)]
        order = hash_order(entries)
        align = min(block_alignment(blocks), 16) or 1
        end = os.fstat(fh.fileno()).st_size
        if end != size:
            raise PatchError("%s: header says %d bytes, file has %d" % (archive_path, size, end))

        def append(data):
            nonlocal end
            pad = (-end) % align
            fh.seek(end)
            fh.write(b"\0" * pad + data)
            at = end + pad
            end = at + len(data)
            return at

        known = {e[1]: e for e in entries}
        if sha1 not in known:
            data_at = append(stored)
            blocks.append((data_at, len(stored)))
            entries.append((len(blocks) - 1, sha1, len(stored)))
            if order == "bytes":
                entries.sort(key=lambda e: e[1])
        new_table = b"".join(HASH_ENTRY.pack(*e) for e in entries)
        # a block-table slot that held the old table, if the table is itself a block
        table_slots = [i for i, (o, s) in enumerate(blocks) if o == table_off and s]
        table_at = append(new_table)
        blocks.append((table_at, len(new_table)))
        new_hblock = len(blocks) - 1
        block_table_at = end + ((-end) % align)
        for i in table_slots:
            blocks[i] = (block_table_at, BLOCK_ENTRY.size * len(blocks))
        raw_blocks = b"".join(BLOCK_ENTRY.pack(o, s) for o, s in blocks)
        append(raw_blocks)
        fh.flush()

        struct.pack_into("<III", info, 4, struct.unpack_from("<I", info, 4)[0], len(entries), new_hblock)
        fh.seek(blocks[info_block][0])
        fh.write(info)
        head = bytearray(head)
        struct.pack_into("<Q", head, 0x208, end)
        struct.pack_into("<Q", head, 0x218, block_table_at)
        struct.pack_into("<Q", head, 0x220, len(blocks))
        fh.seek(0)
        fh.write(head)
        fh.flush()
        os.fsync(fh.fileno())

    with open(index_path, "r+b") as fh:
        fh.seek(entry_at)
        fh.write(unpack.FILE_ENTRY.pack(n_off, flags, filetime_now(), len(content), len(stored), sha1, unknown))
        fh.flush()
        os.fsync(fh.fileno())

    # read back through the independent reader: hash, size and content must match
    back = read_file(index_path, inner_path, archive_path)
    if back != content:
        raise PatchError("read-back of %s does not match what was written" % inner_path)
    return {
        "file": inner_path,
        "old_sha1": old_sha1.hex(),
        "new_sha1": sha1.hex(),
        "bytes": len(content),
        "stored": len(stored),
        "hash_order": order,
        "alignment": align,
    }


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
