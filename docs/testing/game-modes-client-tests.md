# Game modes: tests in the client

Manual tests of the game modes (`config/game_modes.exs`, `BezgelorWorld.GameModes`) with the WildStar client against
a local test server, on 7 and 8 December 2026. Each round starts the server with the `GAME_MODES` shown and uses two
or three accounts at once, one of them with GM rights. Results are what the client
showed; "refused" means the action did not happen and the player read the reason in chat.

## Round 1: no modes (`GAME_MODES` unset)

| Test | Result |
|---|---|
| Log in, play, trade, group and mail between characters | as before |
| `/c mode` | says no modes are offered |
| A character whose Hardcore run had ended (from an earlier round) | selectable and playable as a normal character |

## Round 2: Hardcore (`GAME_MODES=hardcore`)

### Joining

| Test | Result |
|---|---|
| `/c mode` | lists Hardcore with its description |
| `/c mode hardcore`, then `/c mode hardcore confirm` on a new level 1 character | first shows the rules, then joins |
| Joining above level 3 | refused |
| Joining while in a group | refused |
| Joining while dead | refused |
| Joining a second time | refused (already joined) |

### Keeping hardcore and normal characters apart

| Test | Result |
|---|---|
| Group invitation hardcore to normal, and normal to hardcore | refused, with the reason |
| Trade hardcore to normal, and normal to hardcore | refused, with the reason |
| Mail with an item or credits, both directions | refused, with the reason |
| Mail with text only, both directions | delivered |
| Commodity exchange and auction house as a hardcore character | refused, with the reason shown in the client |
| Two hardcore characters: group, trade, mail with items and credits | all allowed |
| A normal character: group, trade, mail, exchange, auction house | all allowed, as before |

### A hardcore death

| Test | Result |
|---|---|
| Killed by a GM (`/c death kill`) | the run goes on |
| Killed by a creature in the open world | farewell message; realm announcement naming the creature ("slain by ..."); back to character select after 10 seconds |
| Character list after that death | the character is still listed |
| Selecting it | refused |
| Selecting it again after a server restart | still refused |
| Deleting it | works (the client deletes it as usual) |
| `/c death restore <name>` by a GM | the run is given back; the character enters the world again |
| `/c death restore <name>` by a normal player | refused (no permission) |

### Deaths that do not end the run

| Test | Result |
|---|---|
| Death in a battleground (entered with a group via `/c matching force 27 fast`) | run goes on |

## Round 3: start-up check and level rewards

| Test | Result |
|---|---|
| `GAME_MODES` naming a mode that `config/game_modes.exs` does not describe (a typo) | the server refuses to start and names the mode |
| A test reward set for Hardcore at level 10 (an item and 1 platinum), then `/c character level 10` | the item and the credits arrive in two system mails, one per reward; the test reward is not part of the change |
| Hardcore's rewards (`config/game_modes.exs`), a hardcore character raised with `/c character level 10`, 20, 30, 40 and 50 | at each step one system mail with that level's item: the bag, the decor item, the housing FABkit, the pet and the mount |

## Round 4: the example modes

The examples were uncommented in `config/game_modes.exs` and offered together, e.g.
`GAME_MODES=hardcore,slow_xp,death_toll,common_gear`.

| Mode | Test | Result |
|---|---|---|
| Common Gear | equip a green or better item | refused; the item goes back to the bag |
| Common Gear | swap an equipped white item with a green one from a bag | refused |
| Common Gear | equip grey and white items | works |
| Slow | experience from kills and quests | half of a normal character's |
| Death Toll | die, then log out and back in | a tenth of the current level's experience is gone |

## Known limits seen in the client

* Death Toll: the client's experience bar does not drop at the death. It shows the lower total only after the next
  login, because no message lowers a character's experience while it plays.

## Not tested in the client

* Warmonger (`open_pvp`): whether the client lets a player attack the other faction outside battlegrounds. It stays
  commented out in the config.
* Self-Found (`forbid`): uses the same checks as Hardcore's market and mail rules, but was not offered on its own.
* A death from the Stuck window. The rules do not count it (`game_modes_rules_test.exs`).
* A lost duel is not a death: the blow that would kill leaves 1 health and ends the duel (`Zone.DuelHooks`), so the
  death rules never see it.
* Death Toll with less than a tenth of the level earned (unit tests cover that the experience stops at the level's
  start).
* A character with Hardcore and Slow together.
* The group finder does not keep hardcore and normal characters apart yet.
