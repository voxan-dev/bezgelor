# Riot in the Void

The Dominion's level-15 adventure (world 1437): a riot on the Astrovoid prison, in five stages with votes. Labels:
**derived** (client tables, with table and row), **reference** (public record, with URL), **guess** (with reasoning). Method in
`README.md`. Data: `apps/bezgelor_data/priv/data/instances/riot-in-the-void.json` and the events 178, 179, 403-417 and 449-456 of
`public_event_dungeons.json`, both written by `tools/research/riot_in_the_void.py`; scripts: `Scripts.RiotInTheVoid` (the
director) and `Scripts.RiotInTheVoid.Run` (the data and the branch rules).

## Sources

| Key | Source | Quality |
|---|---|---|
| [JH] | The archived Jabbithole database (2014-2016): 80 creatures and 2,888 sightings in this world | Health, ability lists, places to the metre; no facings |
| [LF] | http://wildstar.mmorpg-life.com/guides/riot-void-adventure-guide/ | Stage contents, medal times |
| [V1] | Retail video, 2016-06-19 (gold): https://www.youtube.com/watch?v=P25yjE79--g&t=240s | The tracker is readable |
| [V2] | Retail video, 2015-10-03: https://www.youtube.com/watch?v=_0QZNhVlFNA&t=1190s | Same path as [V1] |
| [V3] | Retail video, 2015-10-15: https://www.youtube.com/watch?v=n3G66VElQdg&t=219s | |
| [V4] | Retail video, 2015-11-19: https://www.youtube.com/watch?v=gMYoZ0YZ1JI&t=330s | |
| [V5] | Retail video, 2014-04-22 (before release): https://www.youtube.com/watch?v=DhBFLQIba7s&t=745s | |
| [V6] | Retail video, 2014-06-08: https://www.youtube.com/watch?v=iqwU_dC28vM&t=960s | |
| [V7] | Retail client video, 2014-01-21: https://www.youtube.com/watch?v=OzdfuDiWB_4&t=240s | beta, German commentary |
| [V8] | Retail client video, 2014-02-18: https://www.youtube.com/watch?v=EfFlyqOKytg&t=100s | beta, cut |
| [V9] | Retail client video, 2014-03-26: https://www.youtube.com/watch?v=phHQy118kRA&t=400s | beta; the only one of 414 and of two Jarak stages |
| [V10] | Retail client video, 2014-04-27: https://www.youtube.com/watch?v=cTA6of64ZVg&t=240s | beta |
| [V11] | Retail client video, 2014-04-28: https://www.youtube.com/watch?v=6_hmfiqAv-M&t=220s | beta; the finale is in part 2 |
| [V12] | Retail client video, 2014-05-13: https://www.youtube.com/watch?v=-82xUpmF7Ew&t=120s | before release, French, cut |
| [V13] | Retail client video, 2014-05-14: https://www.youtube.com/watch?v=uF-qa-IEhF4&t=90s | before release, cut; 403 is shown from another run (the report that follows is that of 405) |

## Overview

- World 1437 `Map/AdventureAstrovoidPrison`; matching map 58, level 15 to 50, five players, Dominion only (derived).
- Entrance: Creature2 53446 "Simulation Entrance" (InstancePortal 99) in the Sim Core of Illium, world 22 (derived: world
  database capture). Arrival: WorldLocation2 39686-39690, five spots around Agent Triphon (derived; that they are the
  arrival is a guess).
- Creatures are level 15 (derived). There is no veteran mode in the tables this uses.

## Progression

Three plots run through the adventure. The Creature2 descriptions tag every event with its plot and stage (derived):

| Stage | Agent Vadim ("Transport") | Professor Goldbough ("Nexus") | Jarak ("Arkship") |
|---|---|---|---|
| 1, vote 42 | 403 Arms Race | 407 Felony Geology | 405 Cold Storage |
| 2, vote 43 | 406 Shooting Gallery | 413 Breaking Beakers | 408 Yard Time |
| 3, boss | 409 Mind Games | 410 Intro to Mad Science | 411 Hardened Criminal |
| 4, vote 44, 50 or 51 | 412 Demented Demolition | 404 The Sky Is Falling | 414 Hidden Agendas |
| 5, finale | 415 Catching a Ride | 416 Final Exam | 417 This Guy's a Riot! |

**Which boss, which finale** (reference: read off thirteen runs on video, which all fit; no client table states it):

1. The boss of stage 3 is of a plot chosen in neither stage 1 nor stage 2.
2. The fourth vote offers the other two plots. The three votes 44, 50 and 51 are exactly these three pairs (derived).
3. The finale is of the plot **not** chosen in that vote.

| Video | Stages 1 and 2 | Boss | Stage 4 | Finale |
|---|---|---|---|---|
| [V1] | 403, 408 | Goldbough ([12:00](https://www.youtube.com/watch?v=P25yjE79--g&t=720s)) | 412 ([15:20](https://www.youtube.com/watch?v=P25yjE79--g&t=920s)) | Jarak ([19:40](https://www.youtube.com/watch?v=P25yjE79--g&t=1180s)) |
| [V2] | 403, 408 | Goldbough | 412 | Jarak ([25:15](https://www.youtube.com/watch?v=_0QZNhVlFNA&t=1515s)) |
| [V3] | 405, 413 | Vadim ([13:00](https://www.youtube.com/watch?v=n3G66VElQdg&t=780s)) | 404 ([14:10](https://www.youtube.com/watch?v=n3G66VElQdg&t=850s)) | Jarak ([16:20](https://www.youtube.com/watch?v=n3G66VElQdg&t=980s)) |
| [V4] | 403, 406 | Jarak ([8:50](https://www.youtube.com/watch?v=gMYoZ0YZ1JI&t=530s)) | 404 | Vadim ([16:30](https://www.youtube.com/watch?v=gMYoZ0YZ1JI&t=990s)) |
| [V5] | 403, 413 | Jarak ([12:25](https://www.youtube.com/watch?v=DhBFLQIba7s&t=745s)) | 412 | Goldbough ([21:10](https://www.youtube.com/watch?v=DhBFLQIba7s&t=1270s)) |
| [V6] | 407, 413 | Jarak ([16:00](https://www.youtube.com/watch?v=iqwU_dC28vM&t=960s)) | 404 | Vadim ([26:20](https://www.youtube.com/watch?v=iqwU_dC28vM&t=1580s)) |
| [V7] | 403, 413 | Jarak ([14:20](https://www.youtube.com/watch?v=OzdfuDiWB_4&t=860s)) | 412 ([17:40](https://www.youtube.com/watch?v=OzdfuDiWB_4&t=1060s)) | Goldbough ([24:20](https://www.youtube.com/watch?v=OzdfuDiWB_4&t=1460s)) |
| [V8] | 407, 406 | Jarak ([3:20](https://www.youtube.com/watch?v=EfFlyqOKytg&t=200s)) | 412 ([4:20](https://www.youtube.com/watch?v=EfFlyqOKytg&t=260s)) | Goldbough ([5:00](https://www.youtube.com/watch?v=EfFlyqOKytg&t=300s)) |
| [V9] | 405, 408 | Vadim ([13:20](https://www.youtube.com/watch?v=phHQy118kRA&t=800s)) | 414 ([18:20](https://www.youtube.com/watch?v=phHQy118kRA&t=1100s)) | Goldbough ([21:30](https://www.youtube.com/watch?v=phHQy118kRA&t=1290s)) |
| [V10] | 403, 413 | Jarak ([12:00](https://www.youtube.com/watch?v=cTA6of64ZVg&t=720s)) | 412 ([14:00](https://www.youtube.com/watch?v=cTA6of64ZVg&t=840s)) | Goldbough ([20:00](https://www.youtube.com/watch?v=cTA6of64ZVg&t=1200s)) |
| [V11] | 403, 413 | Jarak ([11:20](https://www.youtube.com/watch?v=6_hmfiqAv-M&t=680s)) | 412 ([14:10](https://www.youtube.com/watch?v=6_hmfiqAv-M&t=850s)) | Goldbough ([3:40](https://www.youtube.com/watch?v=59wST-OAAu8&t=220s)) |
| [V12] | 403, 413 | Jarak ([5:00](https://www.youtube.com/watch?v=-82xUpmF7Ew&t=300s)) | 412 ([6:40](https://www.youtube.com/watch?v=-82xUpmF7Ew&t=400s)) | Goldbough ([7:50](https://www.youtube.com/watch?v=-82xUpmF7Ew&t=470s)) |
| [V13] | 405, 406 | Goldbough ([4:10](https://www.youtube.com/watch?v=uF-qa-IEhF4&t=250s)) | 412 ([6:30](https://www.youtube.com/watch?v=uF-qa-IEhF4&t=390s)) | Jarak ([7:30](https://www.youtube.com/watch?v=uF-qa-IEhF4&t=450s)) |

When stages 1 and 2 are of the same plot, two bosses remain. The videos show Jarak after 403 and 406 ([V4]) and after 407
and 413 ([V6]), and Vadim after 405 and 408 ([V9]) (reference). That the choice is fixed, as it is in the Hycrest
Insurrection, is a guess: each case has one video, and [LF] calls the boss random. The videos cover eight of the nine
pairs of choices; 407 and 408 is missing, where only Vadim remains.

## The stages as built

Objectives, counts, time limits and target groups are the client's (derived). What a row leaves open is a guess, and the
`basis` of each group and event in the data says so.

| Event | What the group does |
|---|---|
| 178 Intro | Meet Agent Triphon, hear the briefing, speak to seven Jokers on the way, meet the Warden in her office, hear the second briefing |
| 403 Arms Race | Set off eight Weapons Caches, then kill the armed prisoners who come |
| 405 Cold Storage | Take the elevator to Maximum Security and kill 20 inmates, who come in three groups |
| 407 Felony Geology | Destroy six pieces of mining equipment and their guards |
| 406 Shooting Gallery | Clear the prisoners at four turret consoles while the guns fire, then reprogram the consoles |
| 408 Yard Time | Save nine guards by killing the prisoners who beat them |
| 413 Breaking Beakers | Destroy the lab equipment, then the Guardbots that teleport in |
| 409, 410, 411 | Agent Vadim, Professor Goldbough (who is spoken to first) or Jarak, in Sigma Block |
| 412 Demented Demolition | Gather at Void's Gate, hold it for 180 s and keep the Gate Controls whole |
| 404 The Sky Is Falling | Kill the prisoners at four shield generators and reboot them within 209 s |
| 414 Hidden Agendas | Take the elevator to the Master Control Room, hold it for 180 s and keep the Cloaking Controls whole |
| 415 Catching a Ride | Kill the Esper Channelers, then Agent Vadim, on the Perch |
| 416 Final Exam | Find Professor Goldbough in the Yard, defeat her and her Guardbots; cut the Cryo Pod tethers (optional) |
| 417 This Guy's a Riot! | Kill Jarak in the Yard, then the Exile Mercenaries who land |

Between the stages the group meets the Warden's hologram (events 449-456, places derived; which report follows which stage
is a guess). A stage that fails (404 out of time, controls broken in 412 or 414) starts again after 8 s (guess).

**The sieges** (412, 414): four prisoners every 20 s run to the controls, round the walls: each
start has its points, the shortest way over the floors of the client's collision geometry (derived), at the server's default run
speed, because their Creature2 rows name no model info. A prisoner who stands within 8 m of them and fights
no player takes 1 % off every two seconds, and swings at them with the auto-attack of what they hold (Spell4 46389-46393, for show;
so do the prisoners who beat the guards of 408); at zero the event fails. The numbers of the siege are guesses. The one
video of 414 ([V9]) has not been measured.

## The map

Read from the client's area files with the tools named; positions are derived.

- **Doors.** The client draws a door prop shut until a door unit bound to it (ActivePropId) says open. The gate at the start is prop
  3551653, `PRP_Fence_ImperiumMilitary_004` across Void's Gate; the "Entrance Gate" 28242 stands on it and opens when the group has
  heard the hologram before it (objective 2074; guess). Eleven more on the ways of the stages stand open from the start (designed): two
  energy fences, the Warden's Office door, the seven doors of the main facility and the gate between the elevator and the hall
  of Maximum Security (prop 3169 of the plug's layout 1181232, Creature2 49378 "Open Door"; sent with the plug's WorldSocket 1749 in its
  WorldPlacement, without which it stayed shut). The doors at the ends of Maximum Security and of
  the Master Control Room lead out of the map and stay shut. Tools: `tools/research/expedition_door_props.py`.
- **Maximum Security is a plug.** The map has no walls and no floor there. The wing is World 1442 of `Map/AdvAstroVoidPrisonPlugMap`,
  which the server puts into WorldSocket 1749 (derived: set down by the two rows' heights, its floor lies under all eleven
  WorldLocation2 rows of the wing and 87 of the 88 sightings of its inmates (within a metre)). It is sent with the map entry
  (`plugs` of the instance file, `BezgelorWorld.WorldPlugs`).
- **Floors.** [JH] rounds to whole metres and the arrival spots hang 5.4 m over the ground (retail had a platform there that is not
  in the map). Every unit is set down on the client's floor by `tools/research/riot_in_the_void_floors.py`.
- **Checklist devices.** Objectives 652, 605, 1739 and 1766 are bitmasks on the client, one bit for each QuestChecklistIdx. Each of
  their units has its own index; without one the client takes all of them as done after the first.

## Encounters

| Boss | Creature2 | Health [JH] | Abilities used |
|---|---|---|---|
| Agent Vadim (409) | 27446 | 78,180 | Telekinetic Strike, Shockwave |
| Agent Vadim (415) | 50752 | 77,000 | Telekinetic Strike, Shockwave, No One Can Hear You |
| Professor Goldbough (410) | 48517 | 55,000 and a 30,000 shield | Plasma Shot, Loftice Cannon |
| Professor Goldbough (416) | 48846 | 55,000 | Plasma Shot, Loftice Cannon |
| Jarak (411, 417) | 27445 | 101,880 | Shockwave, Wild Swing, Smiting Blow, Whirlwind, and his strikes |

The ability lists are [JH] (reference); casts, telegraphs and damage are the spells' own at damage scale 1.0 (derived); the
cadences are guesses. Each boss has one phase, because no source gives thresholds.

## Implementation status (2026-12-22)

Built to **Level 1**: the whole run can be played on every path, by votes or by a game master's signal.

- `!instance enter 1437` enters. `/c script signal stage_412` starts a stage out of order (403 to 417); the run goes on from
  there. The signal gives a path that leads to the stage by the rules above.
- Tests: `apps/bezgelor_world/test/bezgelor_world/script/riot_in_the_void_test.exs`.

Not built:

- **The mini-games decide nothing.** The Weapons Caches, the mining equipment and the turret consoles count when the
  device is used, not when its mini-game is won.
- The intro's disguise and snipers, and the meteors of 404.
- Boss phases, interrupt armor timing, and the shield of Goldbough's first fight.
- Medals: a finished run is bronze. [LF] gives gold under 30 minutes without a wipe and silver under 35 (reference).
- Achievements 3354-3360 and 4681-4683, loot, announcements, and the opening cinematic.

## Open questions

- Whether one plot chosen twice always gives the same boss.
- How many prisoners come in 412 and 414, and how often.
- What each mini-game asks for, and what a failed one costs.
