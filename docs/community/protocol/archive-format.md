# WildStar client archive format

*A Bezgelor community resource.* The WildStar client keeps its data in pairs of files: an `.index`
that lists the files and an `.archive` that holds their bytes. This page describes both, in our own
words, as we found them by reading the files of a retail client. It is the format
[`tools/archive/unpack.py`](../../../tools/archive/README.md) implements. Where earlier public notes
and the NexusForever tools helped us know what to look for, everything here was checked against the
real files; the last section says what we did not check.

All numbers are little-endian. Offsets are from the start of the file.

## The pair

| File | Holds |
|---|---|
| `Name.index` | the directory tree: path, sizes, compression flag and a SHA-1 for each file |
| `Name.archive` | the stored bytes of the files, and a table that finds them by SHA-1 |

`ClientData.index` and `ClientData.archive` carry the shared game data (about 131,000 files: tables,
art, UI, shaders). `ClientDataEN.*` has the English-specific files, `en-US.bin` among them.
`Client64.index` (ten entries) has no `.archive` beside it in the install we looked at, and
`Patch.index` lists the other indexes (see "Changing a file").

## The PACK container

Both file types are the same container: a header, blocks of data, and a table of blocks.

```
0x000  4 bytes   "KCAP" on disk (the u32 0x5041434B, "PACK")
0x004  u32       version, 1
0x008  ...       zero up to 0x200
0x208  u64       size of the whole file
0x210  u64       zero in the indexes; 64, 9488, 22592, 14480 in the archives; meaning unknown
0x218  u64       offset of the block table
0x220  u64       number of blocks
0x228  u64       block number of the info block
0x230  i64       zero: the first chunk header (see below) starts here
0x238  i64       size of the first chunk (16 in the indexes, -32 or 32 in the archives)
```

The block table is `count` entries of 16 bytes: `u64 offset, u64 size`. A block is then the `size`
bytes at `offset`. Block 0 is empty (offset 0, size 0) in the files we saw; blocks are otherwise
referred to by number.

**Chunks.** Everything from 0x230 on is a heap of chunks with boundary tags, as a memory allocator
keeps them. In front of each chunk's data is a 16-byte header: the size of the chunk before it, then
its own size, both i64. Sizes count data only, rounded up to 16; a negative size marks a free chunk.
Data therefore starts on a 16-byte boundary, the first at 0x240. The file ends with one more
"previous size" word: a header with no chunk behind it. A block's size in the block table is the
exact length; the chunk around it is that length rounded up. The block table and the archive's hash
table are chunks with spare room: in `ClientDataEN.archive` the block table chunk holds 32,768
entries for 26,518 blocks and the hash table block 32,768 slots for 26,515 entries. The block table
can sit in the middle of the file.

The **info block** says what kind of file this is. It is 16 bytes:

| | index | archive |
|---|---|---|
| 0 | `"XDIA"` on disk (u32 0x41494458, "AIDX") | `"CRAA"` on disk (u32 0x41415243, "AARC") |
| 4 | u32 version, 1 | u32 version, 2 |
| 8 | u32 client build number (16042 in ours) | u32 number of entries in the hash table (115003 in ours) |
| 12 | u32 block number of the root directory | u32 block number of the hash table |

## The index: directories

A directory block is:

```
u32  subdirectory count   (S)
u32  file count           (F)
S x  { u32 name offset, u32 block number of the subdirectory }          8 bytes each
F x  file entry                                                         56 bytes each
     name table: NUL-terminated UTF-8 names, packed
```

Name offsets are counted from the start of the name table, which starts straight after the last file
entry. A path is the names of the directories from the root joined with `/`, then the file name.
The root directory has no name. There are no `.` or `..` entries. Directory blocks form a tree; we
check that no block is reached twice.

A file entry (56 bytes):

```
u32  name offset
u32  flags              compression, see below
u64  write time         Windows FILETIME
u64  uncompressed size
u64  stored size        bytes in the archive
20   SHA-1              of the stored bytes (not of the uncompressed file)
u32  unknown            zero for most files, other values for about 13% of them; ignored
```

For `ClientData.index` this gives 131,399 files and 37,937,197,255 bytes uncompressed.

## The archive: finding bytes by hash

The archive's info block points at the hash table, a block whose first `count` slots of 32 bytes are
used, in order of block number; the rest of the block is zero, room for more entries:

```
u32  block number       of the block holding the stored bytes
20   SHA-1              of those bytes
u64  size               equal to that block's size in the block table
```

To read a file, look its SHA-1 up in this table, take the block it names, and read `stored size`
bytes from it. The index's stored size equals the block size for every file we looked at (we check it
on every extraction). Files with identical stored bytes share one block: `ClientData.index` has
131,399 entries but 115,003 distinct hashes, which is the archive's entry count.

The SHA-1 is of the bytes as stored. After reading a file, compare the SHA-1 of what you read with the
entry's: a mismatch means the archive is damaged or the wrong archive is paired with the index.

## Compression

The flags field holds one of two values in `ClientData.index` (122,091 files use 5, 9,308 use 1):

| Flags | Stored bytes are | Sizes |
|---|---|---|
| 1 | the file itself | stored size = uncompressed size |
| 5 | LZMA, see below | stored size is smaller |

No other values occur. Zlib is not used.

An LZMA file starts with five bytes of properties: the usual LZMA properties byte (`0x5D`, that is
lc=3, lp=0, pb=2, in every file we saw) and a 32-bit dictionary size (1 MiB). The range-coded stream
follows directly. There is **no** length field; the length comes from the index's uncompressed size
(we decode exactly that many bytes and did not look for an end marker). That makes the stored data the body of a `.lzma` ("LZMA alone")
stream missing its 13-byte header: put the five property bytes, then the uncompressed size as a u64,
then the rest, and any LZMA-alone decoder (for example Python's `lzma.FORMAT_ALONE`) will decode it,
streaming. Check afterwards that exactly the uncompressed size came out.

## Reading a file, in short

1. Open the index; read the PACK header and block table; read the info block; check the magic.
2. Walk the directories from the root block, collecting file entries and their paths.
3. Open the archive; read its table and info block; read the hash table into a map from SHA-1.
4. For a wanted entry: map its SHA-1 to a block, read `stored size` bytes, decode by flags, verify.

Memory is then the index (about 100 MB of Python objects for `ClientData`) plus the hash table; file
bytes are streamed in chunks.

## Changing a file

[`tools/client_patch`](../../../tools/client_patch/README.md) replaces a file the way the allocator
would: one new chunk at the end of the file for the new bytes, its block number in a spare slot of
the block table, its hash in the next spare slot of the hash table, then the counts in the info block
and header and the file's entry in the index. No chunk moves.

`Patch.index`, next to the archives, is an index without an archive: it lists every `.index` with
its size and the SHA-1 of the whole file. In our client every entry matched the file on disk, so the
patcher keeps the entry of a changed index true. (An earlier patcher that wrote no chunk headers and
left `Patch.index` alone produced a client that did not start; which of the two the client checks
is not yet known.)

## What we verified

Against a retail client (build 16042):

* Every `DB/*.tbl` from `ClientData.index` (384 files) and `en-US.bin` from `ClientDataEN.index` came
  out byte-identical to the output of another, independent archive tool.
* File lists agree with that tool on count and total size for `ClientData.index` and
  `ClientDataEN.index`, and on every path and size.
* The largest compressed file (83 MB uncompressed) decodes to the same bytes as that tool's, and its
  stored bytes hash to the index's SHA-1.

## Not checked

* The meaning of the u64 at 0x210 and of the last u32 in a file entry.
* `Client64.index`. It parses with the same structure (ten entries,
  flags 1, equal sizes) but we did not follow it any further.
* Whether other flags (for example zlib) appear in other builds or in the patch archives. The
  unpacker stops with an error on an unknown flag instead of guessing.
* Files that exist in several archives of one client: an index is only ever read with the archive of
  the same name.
