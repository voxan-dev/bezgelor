# Sanctuary of the Swordmaiden to Level 2 (2026-10-12)

Wave E. The dungeon's research is `docs/dungeons/sanctuary-of-the-swordmaiden.md`;
this note is what was built from it, with the basis of each choice and a client
test checklist. It follows the Ruins of Kel Voreth
(`docs/research/2026-10-12-kel-voreth.md`), whose engine it reuses as it is. Every
placement, ability and number in the data carries a `provenance` (derived from the
client tables, reference from a public guide, guess) and a `basis`; the choices are
in `docs/design/designed-values.md` ("Sanctuary of the Swordmaiden").
Thanks to the NexusForever community for the world capture that places the
entrance portal in Wilderrun.

**Changed on 2026-12-22:** the flow is the one after free-to-play (one of two wings, objectives area by
area, Selene's escort), the start, portals, relics, trash and objects stand at their retail places, and the
medal thresholds are new. What holds now is in `docs/dungeons/sanctuary-of-the-swordmaiden.md` ("The flow
after free-to-play", "Implementation status") and `docs/design/designed-values.md`; the table and the
checklist below are brought up to it, the rest is the first pass.

## Level reached

| Part | Level | What stops it there |
|---|---|---|
| Entry (portal 52411 in Wilderrun, `!instance enter 1271`), start, exit portal 41148, no lockout, group instances | 1 | that the exit portal 41148 stands on WL44407 is a guess |
| Spawns and trash (37 kits, 142 spawns; every optional objective of a run reaches its count) | 2 | places are retail sightings; pack sizes and facing are guesses |
| Deadringer Shallaos | 2 | the shrine places, chime roaming and the Phonic Concordance pull are guesses/not built; no hard numbers for health |
| Ondu Lifeweaver | 2 | the bombs' role and the totem pedestal places are ours; Blighted Ground is the Splatter clover |
| Moldwood Overlord Skash | 2 | Tentacle Wrath's infinite armor is not modelled (one armor value); the veteran Revolver's use is a guess |
| Rayna Darkspeaker | 2 | everything on normal beyond its spell rows, a round's repeat and the sides of the veteran burndown are guesses; 1503 (Totem of Flame) fails when the totems' Righteous Fire (43610) hits a player before Rayna is down |
| Spiritmother Selene | 2 | thresholds, durations and her armor are guesses; the light zones are 2 moving circles, Blackout is cast around her |
| Seven minibosses (Torian, Khalee, Dareia, Moldjaw, Guardian, Demon, Ravager) | 2 | Blade Dance's blade auras, the Demon's summon (c32199) and Khalee's Tainted Radiance armor are not modelled |
| The Spiritual Revival (event 202) | 2 | wave places, the 50 s limit of a wave and the Echo's damage are guesses |
| Loot (F5, Group Prime / Superior tiers) | 1 | no dungeon tables exist in the client; the creatures have no model, so a ranked creature without one is a humanoid for loot (designed) |
| Medals (points: bronze 3800 / silver 5000 / gold 6200, veteran gold 7100) | 2 | thresholds are a guess after two recorded runs |
| Adventure branches | n/a | the dungeon has none; the wing of a run is drawn |

## What the tables gave, and what they did not

Creature2 links to no spell, so a boss's kit is the Spell4 rows whose developer
text names the encounter (`[TS] e479 - Shallaos - ...`, `e480 - Ondu - ...`,
`e483 - Skash - ...`, `e486 - Rayna - ...`, `e492 - Selene - ...`,
`Miniboss - ...`, `Trash - ...`). Casts, cooldowns, telegraphs, coefficients, the
Moment of Opportunity spells of Selene (42494) and Moldjaw (54408, "Splorged!")
and the interrupt armor of the guides are the data's own. The guides give the phases
and the rotation; health, cadence, first casts and geometry are ours. Health is
the biggest guess: only the Ravager's 916 k veteran health is published.
Creature2 rows of the bosses name no model, which left them with no loot until the
profile got a humanoid fallback (see Engine additions).

## Engine additions (small, additive)

* `Script.EncounterSpec`: a `damage_scale` action (a soft enrage:
  `{"damage_scale": 1.5}`; per-difficulty maps resolve in it).
* `Loot.Profile`: a ranked creature with `model_info_id` 0 is a "humanoid" family
  for loot (objects stay unlootable).
* Nothing else: the encounters use `script.module`, per-difficulty `tuning`,
  hazards, bursts, `set_phase_after`, `moo_spell`, points medals and
  `instance.completed` as Kel Voreth brought them. Kraggar's and Genetic
  Archives' files were not touched.

## The scripts

`Scripts.SanctuaryOfTheSwordmaiden` (map script, once per instance): starts public
event 166, drops the relics and the teleporter pads when a boss falls, handles
activations (relics, pads, Soul Spores), runs the **Spiritual Revival** waves, the
wing and the stages of a run, Selene's escort, the challenges and the finish (Selene's death: objective, timer bonus,
`instance.completed`). `...Event` (event 166): the entry of an area (613, 614, 615) moves the run on; the third
relic placed (482) starts the ritual. `...RevivalEvent` (event 202): speaking to the
Echo starts the waves. Encounter modules: `Shallaos` (the Echo finale), `Ondu`
(the root phase and totems), `Rayna` with `FlameLeash`, `LavaPool` and `MoltenWave` (the walls), `Selene` (the dark and the light
zones), `Effigy`, `Chime`; creature scripts `ReverberationUnit`, `BlightBomb`,
`OnduTotem`, `MoldwoodGrowth`. The bosses and trash are data:
`encounters[].script` and `trash[].script` of the instance JSON (written by
`tools/research/sanctuary.py`).

Telemetry and game events: `encounter.phase`, `encounter.defeated`, `encounter.reset`,
`encounter.enrage` (bosses, not trash), `encounter.mechanic` (relics, waves,
Resonance, eggs, the root phase, lost challenges), `instance.completed`, and the
existing `instance.entered` / `instance.left`.

## Tests

* `apps/bezgelor_world/test/bezgelor_world/script/sanctuary_test.exs` (50): the data
  (labels, spells belong to their encounter, creatures exist, difficulty
  resolution, tuning, every optional objective reachable, Level 1 facts incl. loot),
  the medal rule, and zone tests with the client oracle on every packet: Shallaos
  (chimes, Echo, the shrine phase and the finale, interrupted Echo, Resonance), Ondu
  (Smash/Splatter, the root phase with its Radiating player and bombs, totems),
  Skash (the rotation, eggs and Gazes), Rayna (`sanctuary_rayna_test.exs`: a round, the Molten Wave with its geysers, the
  walls and their gap, the burndown), Selene (Ripple, the dark and the lights, Blackout, Effigies), minibosses
  and trash, and the map script (relics, pads, prisoner, Soul Spore, the
  challenges, the Spiritual Revival from placing the relics to Selene's arrival,
  the Echo hurt, the end).
* `apps/bezgelor_world/test/e2e/sanctuary_session_test.exs`: a headless client
  enters, Shallaos is pulled (chimes, Echo), goes through the three shrine phases and
  dies: objective 479, the way to one wing opens, the Blood relic lies there, loot on the floor,
  no lockout, game events.

## Open questions (need the client)

1. Do the chimes read as chimes (Creature2 40382) and do they roam? Does touching one
   show Resonance (42019) on the player?
2. Do the Reverberation units' cones (28 m, 60 degrees) face the group from the places
   we chose (WL32398..32410)?
3. Are the Blight Bombs (41369) visible, and does the Radiating player look different
   (Blight Shield 42656)? Does the Blight Grasp root (42436) show?
4. Do the Molten Wave's wall telegraphs (54394..54407) read as sweeping walls, and
   does the 90% geyser hit feel right?
5. Do Selene's lights (41157 with Luminous Sanctuary 56010) show as circles? Is the dark
   readable (it is only damage outside a light)?
6. Can the relics (28652, 28638, 28643, 28644), the holder (28459), Selene's Echo (29562),
   the Soul Spores (70947), tech clusters (43171) and Totems of Flame (43173) be
   activated (the client needs the units to be "activatable")?
7. Is the exit portal visible and does it work next to Selene's spot?

## Client test checklist

Tester: Exile Warrior (a group of any size; GM commands on).

1. `!character level 40`, `!instance enter 1271`. Expect the Sanctuary's Approach, the
   public event tracker ("The Sanctuary Defiled") with "Defeat Deadringer Shallaos" and the
   timer bonus (in a Temple run also the zealots). `!script signal wing_moldwood` or
   `wing_temple` picks the wing until Shallaos dies.
2. Kill the zealots on the way (Battlemaidens: a Sonic Slash cone; Clawsisters: a line;
   Lifesingers: interrupt Vitara's Will). The optional "Eliminate the Zealous Torine"
   counts to 8.
3. Shallaos (4259, -799, -3886): five chimes roam; Echo (three cones, interrupt it).
   `!script damage 25` three times (75, 50, 25%): she is immune, Sonic Barrier,
   cone waves from the shrines, an Echo at the end of each. Interrupt it or the
   chimes detonate. Touch a chime: Resonance. Kill her: the Torine Spirit-Relic of
   Blood appears; activate it (objective "Collect Torine Spirit-Relics"). The way
   to the run's wing opens.
4. Ondu (after the wing; the terrace opens when its boss is down; 4033, -773, -2560): Plague Smash (lines), Splatter (clover under a player).
   `!script damage 35` (66%): the root phase: one player is "Radiating", the others
   rooted; the radiant player runs into the bombs. Veteran: kill the totems.
5. Skash (Moldwood run; 3607, -728, -3484): Tentacle Wrath, Heartseeker (16 s), the Swarm, the Siphon's
   eggs (kill them or they hatch Gazes). His prisoner stands at (3584, -728, -3458);
   challenge "Defeat Skash or he'll corrupt the prisoner" has 20 minutes.
6. Rayna (Temple run; 5040, -758, -3319): lava pools, Flame Leash, Raging Lava. `!script damage 31`
   (69%): the Molten Wave, she is immune for 32 s, the geysers, six walls with a green gap each; the
   same at 40%, then a wall every 11 s.
7. After three bosses: activate the relic holder (4164, -787, -3433)
   three times (or `!script` the objective); the Spiritual Revival event starts;
   speak to Selene's Echo; four waves, each cleared wave gives a buff.
8. The freed Selene walks from the hub into her room (4248, -785, -3312), where the corrupted one stands at the end: Ripple; at 80% Shadow
   Meld and the dark (stand in the lights); Effigies (kill or interrupt one per "Lights
   Out!"); Shade Prison; Blackout below 20%. Kill her: the exit portal at the far end of the room, loot,
   the medal window (bronze in 60 minutes, silver with four optionals, gold with nearly
   everything).
9. Portal `/admin/scripts`: the SanctuaryOfTheSwordmaiden map script, the events and the
   encounters per instance; `/admin/instances`.

## Leftover issues (enhancement)

Filed with the final report: the
Phonic Concordance pull and Shallaos' targeting by Resonance, Tentacle Wrath's
infinite armor and per-spell armor, the hub geometry (air orbs),
positions and health from video (Level 3), and the client-test issue.
