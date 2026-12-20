# Game eras: Reloaded and the subscription period

The server plays WildStar as it was after the free-to-play relaunch ("Reloaded", patch of
09/29/2015, build 1.4.0.10512) by default. `GAME_ERA=pre_f2p` (`config :bezgelor_world, :game_era`,
`BezgelorWorld.Era`) plays the subscription period before it instead. The client stays build 16042
in both eras, so an era can only change what the server decides; the client's tables, maps and
tooltips are those of 16042.

## Client builds

The last subscription build was 1.3.0.9398 (patch of 09/15/2015). The public client archive holds
6072 and 6490 (beta, early 2014), 6616 (1.0.3, launch discs), 6682 (1.0.7, June 2014), 10571 (1.4.0,
already Reloaded) and 16042 (1.7.8). No client of 1.1 to 1.3 (late 2014 to September 2015) is
known, so the state just before free-to-play has to be rebuilt from the patch notes and from
older tables.

## Done (server rules)

| Rule | Source | Code |
|---|---|---|
| No in-game store: every offer inactive, purchases refused | Patch notes 09/29/2015, Highlights ("the new in-game store") | `Storefront.catalog/1`, `offer/1` |
| Kills drop no OmniBits | Same ("OmniBits, a new free currency earned alongside XP") | `Account.OmniBits.earn/3` |
| No daily login rewards | Same ("Login Incentives") | `Rewards.Login`, `Rewards.DailyLogin.claim/1` |

## Open

| Reloaded change | Source (patch notes 09/29/2015) | What it needs |
|---|---|---|
| Signature bonuses (XP, reputation, currency, Wake Here 30 min) | General | A tier rule: before free-to-play every account subscribed, but the Signature bonuses did not exist. Pre-F2P Wake Here cooldown not yet found in the notes. |
| Abilities free, new slot unlock levels (1-5, 7, 9, 10) | Classes | The old ability costs and unlock levels, from older tables (6490/6682) |
| AMPs without unlock items | Classes, AMPs | The AMP unlock items and their sources |
| Combat stat revamp (Brutality, Moxie, ...), new secondary-stat formula | Highlights, Combat | Old item stats and formulas; the 16042 tables only hold the new ones |
| Runes and rune sets reworked | Highlights, Runes | Old rune data |
| Crafting reworked | Highlights, Crafting | Old circuit-board data |
| New early game (tutorial, Alpha Sanctum, streamlined dungeons) | Highlights, Content | Maps of 16042 are the Reloaded ones; old arkship content only partly |
| World bosses at level 50 | Highlights | Old boss levels |
| Content after Reloaded (Arcterra 2016, Primal Matrix 2017, ...) | later patch notes | A content gate per era |
