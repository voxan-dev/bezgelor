# Patching your WildStar client

`client_patch.py` changes texts and game tables inside your own client's archives: rename a quest,
add a player title. It is Python 3, standard library only. The archive format is described in
[archive-format.md](../../docs/community/protocol/archive-format.md); reading is done by
[`tools/archive/unpack.py`](../archive/README.md).

The client then shows the change to whoever plays with the patched files. The server does not send
these texts, so every player who should see a change needs the same patched files.

Status: In testing. The writers are tested against files built from the format description; the
tests marked "real client" run against your own install when `WILDSTAR_CLIENT_DIR` is set.

## The window

`gui.py` does the same in a window (Tkinter, part of the Python install on Windows):

```
py tools\client_patch\gui.py          (Windows)
python3 tools/client_patch/gui.py      (Linux; needs the python3-tk package)
```

At the top, a profile holds three folders for one server: the client's `Patch` folder, the
server's repository checkout, and its local data folder (the extracted client tables, by default
`~/.local/share/bezgelor/data`). Profiles are kept in `~/.bezgelor-editor.json`, so switching
servers is one choice in the list. Press Load client to read the client. Run it with Windows
Python on a Windows install: through WSL (`/mnt/...`) every file access is much slower.

The tabs:

* **Quests**: search a quest by title or id. Every field of its Quest2 row can be changed
  (double-click a value); a text field (`localizedTextId…`) shows its text in each language below,
  and Keep text stores the change. Objectives lists the QuestObjective rows its `objectiveNN` fields
  name, Rewards its Quest2Reward rows; both can be changed, copied and removed. Copy as new quest
  copies the quest with its objectives, rewards and texts under new ids.
* **All tables**: any table of the client (`DB/*.tbl`): find a row, change any field, copy a row
  under a new id or remove it. Load names (bottom) reads Creature2, Item2 and WorldZone, so ids
  in other tables show their names.
* **NPCs and objects**: the units of a world, read from the repository checkout (captured,
  designed and the server's own spawns) and named from the local data folder. Filter by name or
  around a position, move and turn a unit in steps, change its level, factions, respawn or look,
  remove it, or place a new one from a creature search. Write file saves
  `apps/bezgelor_data/priv/custom/spawns.json`, the file the server's own spawns live in.
* **Player titles**, **Server**, **Check and undo**: as below.

Changes to client tables collect first (marked yellow, or `*` in the lists) and are written with
Apply to the client, each table and language file once. With "also write the server data" ticked,
the tables the server reads (quests.json, quest_objectives.json, quest_rewards.json, …) and the
English texts are written to the local data folder too; restart the server afterwards.

## Steps

Close the game first. `<Patch>` is the `Patch` folder of your install (next to `Client64`). On
Windows with the server in WSL2, a folder on drive D: is `/mnt/d/...` in WSL.

1. Check that your files are as the patcher expects. This changes nothing:

   ```bash
   python3 -I tools/client_patch/client_patch.py inspect --client-dir <Patch>
   ```

   Every "rewrite unchanged gives identical bytes" line must say `True`, and every archive must
   show `chunk_layout ok` and `hash_order block`.

2. Rename a quest. `find-quest` lists quests whose title contains a word, `show-quest` prints one
   quest's title in every language:

   ```bash
   python3 -I tools/client_patch/client_patch.py find-quest  --client-dir <Patch> --search "word"
   python3 -I tools/client_patch/client_patch.py show-quest  --client-dir <Patch> --quest 1234
   python3 -I tools/client_patch/client_patch.py quest-title --client-dir <Patch> --quest 1234 \
       --text-en "New title" --text-de "Neuer Titel" --text-fr "Nouveau titre"
   ```

   Every installed language (`ClientDataEN`, `ClientDataDE`, `ClientDataFR`) needs its own text;
   the command names any that is missing and changes nothing.

3. Add a player title. Copy an existing title (`--like`) so that category, flags and the
   placeholder for the character's name are right; `show-title` prints a title and its texts:

   ```bash
   python3 -I tools/client_patch/client_patch.py show-title --client-dir <Patch> --title 1
   python3 -I tools/client_patch/client_patch.py add-title  --client-dir <Patch> --like 1 \
       --name-en "Pioneer" --name-de "Pionier" --name-fr "Pionnier" \
       --title-en "<same pattern as the template>" --title-de "..." --title-fr "..."
   ```

   The new title gets the highest id plus one (or `--id`), and two new text ids. Other fields of
   the new row can be set with `--set field=value` (for example `--set lifeTimeSeconds=0`).

4. Give the server the same title, then restart it:

   ```bash
   python3 -I tools/client_patch/client_patch.py server-data --client-dir <Patch> --out <BEZGELOR_DATA_DIR>
   ```

   This writes `CharacterTitle.json` and `texts.json` from the patched files. In game, a character
   with the `collections.grant_titles` permission grants it with `/c title add <id>` and wears it
   with `/c title set <id>`.

5. Undo everything:

   ```bash
   python3 -I tools/client_patch/client_patch.py restore --client-dir <Patch>
   ```

Every writing command takes `--dry-run` (write the changed files to `--out`, leave the archives
alone) and `--backup-dir`.

## The backup

Before a patch overwrites any byte of an existing file, the old bytes are saved in
`bezgelor-patch-backup` next to the `Patch` folder, together with each archive's former length.
That is a few kilobytes, so the 13 GB `ClientData.archive` needs no copy. Later patches add to the
same backup; `restore` writes every saved byte back, cuts the archives to their old length and so
returns all files to their state before the first patch. `patches.json` in the same folder lists
what was applied.

A full copy of the files you patch (`Patch.index` and the `.index`/`.archive` pairs) is still the
safest backup when you have the space.

## How it works

* **Archive.** A PACK file is a heap of chunks, each with a 16-byte header (size of the previous
  chunk, own size), and the block table and hash table have spare room. The patcher does what an
  allocator would: one new chunk at the end of the file for the new bytes, its block number in a
  spare slot of the block table, its hash in the next slot of the hash table (which is in block
  order), then the counts in the info block and the header. No chunk moves. In the `.index`, the
  file's 56-byte entry is overwritten in place with the new size, flags, write time and SHA-1, and
  `Patch.index`, which lists every `.index` with its SHA-1, gets the new hash of that index.
  `WildStar64.exe` starts the old patcher instead of the game ("Failed to start WildStar.exe") when an
  `.index` differs from its `Patch.index` entry in size or by more than 2 seconds in last-write time,
  so after every write the `.index` file's time is set to its entry's time. `fix-times` does the same
  for every `.index` whose size and SHA-1 match the list.
  Patched files are stored uncompressed (flag 1), which the client already uses for about 9,000
  files. After writing, the file is read back through `unpack.py` with its hash check.
* **Language files** (`textbin.py`). A changed or new text is appended to the string store and its
  entry repointed; new entries are inserted in id order. The layout is checked first (names in front
  of the entries, the padding before the store follows an alignment).
* **Tables** (`tblpatch.py`). A new row is a copy of an existing one with its id and the given
  fields changed, inserted in id order. The strings behind the records move by one record, so
  every string offset is raised by the record size, and the id lookup is rebuilt. Before any
  change, the file's own lookup is compared with one rebuilt from its records; afterwards every
  old row is read back and compared. Either mismatch stops the patch.

## Limits

* Player title ids travel in 14 bits, so a new title id must be below 16384.
* When the spare room of a hash table or block table is used up, the patcher stops; moving a table
  to a larger chunk is not implemented. `inspect` shows how much room is left.
* `diagnose` prints the raw layout facts the writer relies on.
* A changed string field gets its text appended to the table's string block; the old text stays
  there unused.
* Not checked: whether the client accepts every kind of change. A changed text, a changed quest
  title and a new CharacterTitle row have been tested in the game; other tables and removed rows
  have not.

## Tests

```bash
python3 -I -m unittest discover -s tools/client_patch
WILDSTAR_CLIENT_DIR=<Patch> python3 -I -m unittest discover -s tools/client_patch   # also uses your client
```

The real-client tests change nothing in the install: they copy `ClientDataEN` to a temporary folder
and patch the copy, and change tables only in memory.
