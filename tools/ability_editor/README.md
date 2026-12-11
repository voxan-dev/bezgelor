# Ability editor

A browser editor for the encounter scripts: the `script` blocks of the instance data
(`apps/bezgelor_data/priv/data/instances/*.json`), in the format that
`BezgelorWorld.Script.EncounterSpec` reads and `BezgelorWorld.Script.Encounter` runs.
It is one HTML file with no build step and no server.

## Steps

1. Open `tools/ability_editor/index.html` in Chrome or Edge.
2. Click **Ordner öffnen…** and choose the repository folder (or the `instances` folder itself).
   The browser asks once for permission to save there.
3. Pick a boss, a unit or a trash pack on the left. Edit abilities, phases, events and tuning.
4. Click **Speichern** (Ctrl+S). The editor writes the changed files in place; `git diff` shows the change.
5. Reload the data in a running server (`iex`):

   ```elixir
   BezgelorData.Instances.reload(); BezgelorWorld.Script.Registry.reload()
   ```

   then enter the instance again, or restart the server.

On Linux, in WSL or in a browser without the File System Access API (Firefox), start the editor's
small local server instead and open the page it names:

```bash
python3 -I tools/ability_editor/serve.py      # http://localhost:8790, files of this checkout
```

The editor then loads the instance files from the checkout and **Speichern** writes them back there.
The server listens on localhost only and writes nothing but the `*.json` files of the instances folder.
Without it, **Dateien laden…** (or dropping the files on the page) works in any browser, and
**Speichern** downloads the changed files.

## What it edits

* Abilities: spell (one id or one per difficulty), target, first cast, repeat interval, jitter, the
  phases and difficulty they belong to, hazards, bursts, `while_casting` and the actions that come with
  the cast.
* Phases: id, health threshold (per difficulty), `on_enter` actions.
* The encounter: leash, aggro range, interrupt armor, Moment of Opportunity spell, auto-attack,
  passives, flags, tuning per difficulty, enrage, `on_aggro` / `on_reset` / `on_death`, and the
  script's `module`, `provenance` and `basis`.
* Any other field through the raw JSON editors (per ability, per phase, the encounter block, the
  whole script block).

New abilities and scripts start as `provenance: "guess"` with an empty `basis`; the **Prüfung** tab
lists what is missing before a save.

With `serve.py`, a boss with an encounter module also gets an **Elixir-Modul** tab: the module's
source and the other files of its folder, editable and saved in place. Run `recompile()` in the
server's `iex` afterwards. The server writes only `.ex` files under
`apps/bezgelor_world/lib/bezgelor_world/scripts/`.

## What it shows

* A timeline of the fight for the chosen difficulty. Health is taken to fall evenly over the chosen
  fight length; phases start at their `health_below` or after a `set_phase_after` timer, and ability
  timers start and stop with their phases as in `Script.Encounter`. Mechanics written in an encounter
  module are not simulated.
* For each spell, what the instance research records about it (`encounters[].abilities[]`): its client
  description, cast time, range and its telegraphs, drawn from above with the caster in the centre.
  Telegraph shapes follow `BezgelorCore.Telegraph`. The client draws telegraphs from its own tables,
  so the drawing is for reference only.

The page is in German or English; the DE/EN switch in the header changes it and is remembered in the
browser. Without a saved choice it follows the browser's language. Data, code and JSON are never
translated.

## Files and formatting

The editor keeps the files' own formatting: Python `json.dump` style with the file's indent, number
spellings such as `80.0` unchanged and key order kept, so an unchanged file saves byte for byte as it
was read. Files in another style (two of the battleground files) are reformatted when saved; the
editor asks first.

Many instance files are written by generators under `tools/research/` (the editor shows the file's
`generated_by`). A change made here is lost when that generator runs again; carry it into the
generator as well.
