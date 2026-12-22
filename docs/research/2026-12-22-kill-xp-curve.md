# Kill experience: the base by creature level, from retail recordings

The chat's Loot channel writes the experience of each kill, the frames give the player's and the creature's level. FlamingGnats,
"Wildstar Dominion Playthrough" (43 parts, October and November 2018), shows a player go from level 3 to 45. 87 kills were read
from it where the creature's level, its rank and the player's level are certain. One rule gives all 87 to the point:

    xp = base(creature level) x XpMultiplier x level difference, rounded down

| Creature minus player | -4 and lower | -3 | -2 | -1 | 0 | +1 |
|---|---|---|---|---|---|---|
| Share | 0 (the client's "No XP") | 50% | 70% | 90% | 100% | 102% |

## The base

What a Challenger (XpMultiplier 1.0) is worth to a player of its own level. Levels in brackets are not in the 87 kills.

| Level | Base | Level | Base | Level | Base | Level | Base | Level | Base |
|---|---|---|---|---|---|---|---|---|---|
| (1) | 29 | 11 | 172 | 21 | 503 | 31 | 1,695 | 41 | 4,022 |
| (2) | 36 | 12 | 195 | 22 | 548 | (32) | 1,913 | 42 | 4,214 |
| (3) | 43 | (13) | 221 | 23 | 596 | 33 | 2,155 | (43) | 4,415 |
| 4 | 51 | (14) | 248 | 24 | 645 | 34 | 2,414 | 44 | 4,624 |
| 5 | 60 | (15) | 278 | 25 | 751 | (35) | 2,701 | 45 | 4,846 |
| 6 | 86 | (16) | 310 | (26) | 870 | 36 | 3,012 | 46 | 5,073 |
| 7 | 98 | 17 | 345 | (27) | 1,003 | 37 | 3,349 | (47) | 5,312 |
| 8 | 113 | (18) | 381 | (28) | 1,150 | 38 | 3,502 | (48) | 5,560 |
| (9) | 131 | (19) | 420 | (29) | 1,314 | 39 | 3,668 | (49) | 5,817 |
| (10) | 150 | 20 | 461 | 30 | 1,495 | 40 | 3,839 | (50) | 6,083 |

The levels in brackets come from the curve through their neighbours. It has three parts:

- 6 to 24: 1.079 L² - 1.316 L + 54.8. Levels 3 to 5 lie below it.
- 24 to 37: 0.401% of the XP the level needs (XpPerLevel), a constant share. Read at 24, 25, 30, 31, 33, 34, 36 and 37.
- 37 to 46: 4.676 L² - 196.5 L + 4217. It also meets the value of level 37, which was not used to fit it. 47 up is extrapolated.

Levels 3, 14, 15 and 43 were read too, less precisely: about 43, 247, 278 and 4,415.

## Examples

| Recording | Player | Creature | Rank | Chat | Rule |
|---|---|---|---|---|---|
| [Part 1](https://www.youtube.com/watch?v=rwjCAW1ji4w&t=650) | 4 | 5 | Challenger | 61 | 60 x 1.02 |
| [Part 3](https://www.youtube.com/watch?v=Kgm7kpQ9ILA&t=1040) | 9 | 6 | Superior | 75 | 86 x 1.75 x 0.5 |
| [Part 7](https://www.youtube.com/watch?v=F2szcBQY6b4&t=320) | 13 | 12 | Challenger | 175 | 195 x 0.9 |
| [Part 18](https://www.youtube.com/watch?v=U8pcoLh7GCQ&t=652) | 19 | 17 | Challenger, Superior | 241, 422 | 345 x 0.7, x 1.75 |
| [Part 21](https://www.youtube.com/watch?v=GNLUegs5t2Y&t=420) | 21 | 21 | Challenger, Grunt | 503, 251 | 503, x 0.5 |
| [Part 38](https://www.youtube.com/watch?v=MjqQkQkxHg0&t=900) | 40 | 38, 39 | Superior, Challenger | 4289, 3301 | 3,502 x 1.75 x 0.7, 3,668 x 0.9 |
| [Part 39](https://www.youtube.com/watch?v=Gm4G7fytg0g&t=681) | 41 | 40, 41 | Minion, Challenger | 1036, 4022 | 3,839 x 0.3 x 0.9, 4,022 |
| [Part 43](https://www.youtube.com/watch?v=pnmU9KW--VE&t=600) | 45 | 45, 46 | Challenger, Grunt | 4846, 2587 | 4,846, 5,073 x 0.5 x 1.02 |

With a 50% bonus, parts 24 to 36 (levels 22 to 37):

| Recording | Player | Creature | Rank | Chat | Rule |
|---|---|---|---|---|---|
| [Part 25](https://www.youtube.com/watch?v=sCqoMnGzixw&t=872) | 24 | 24 | Challenger | 967 | 645 x 1.5 |
| [Part 26](https://www.youtube.com/watch?v=3aV00w4TjXI&t=918) | 25 | 25, 24 | Challenger, Minion | 1126, 261 | 751 x 1.5, 645 x 0.3 x 0.9 x 1.5 |
| [Part 32](https://www.youtube.com/watch?v=mm8JomJ9FDI&t=909) | 32 | 31 | Grunt, Minion | 1143, 685 | 1,695 x 0.5 x 0.9 x 1.5, x 0.3 |
| [Part 34](https://www.youtube.com/watch?v=vMWZsFVgT8c&t=1080) | 35 | 34, 33 | Fodder | 651, 451 | 2,414 x 0.2 x 0.9 x 1.5, 2,155 x 0.2 x 0.7 x 1.5 |
| [Part 36](https://www.youtube.com/watch?v=KmENzJVhUa0&t=1008) | 38 | 37, 36 | Minion | 1356, 948 | 3,349 x 0.3 x 0.9 x 1.5, 3,012 x 0.3 x 0.7 x 1.5 |

The bonus shows in the quests of the same parts: they pay 5472, 9232, 19989, 25818, 37156 and 51948, each 1.5 times a value of the
table (3648, 6155, 13326, 17212, 24771, 34632). Before and after, quests pay the table's value. The kill is rounded down first,
then the bonus: 3,349 x 1.75 x 0.9 = 5,274, x 1.5 = 7,911.

A second series, Menelamdir's (November 2018, double XP), agrees: a level 6 Challenger pays 120 at player level 8
(https://www.youtube.com/watch?v=oHHbHPAMOIE&t=914), 86 x 0.7 = 60, twice.

## Against the older value

The server gave 1% of the XP the player's level needs. That came from two reports of 2014: a level 15 creature at level 15 gave
1.00% of the bar, and level 35 kills gave 0.7 to 1.2%. At level 15 the curve agrees, 278 of 30,290 is 0.92%. At level 35 it does
not: a Challenger gives 0.40%, a Superior 0.70%. The report does not name the ranks, and the game of 2014 may have paid more.
The recordings show the last months of the game.

| Same-level Challenger | 3 | 6 | 15 | 21 | 30 | 40 | 45 |
|---|---|---|---|---|---|---|---|
| Before (1%) | 12 | 26 | 303 | 985 | 3,726 | 11,294 | 17,895 |
| Now | 43 | 86 | 278 | 503 | 1,495 | 3,839 | 4,846 |

## Not known

- The level difference from +2 up. The client's target frame calls +1 "slightly more", +2 "increased", +3 "highly increased" and +4
  "greatly increased"; we go on with 2% per level.
- The bases in brackets.
- Five amounts in the chat fit no creature we could name: 193 at player level 27, 2069 at 30, and 1337, 2034 and 4068 at 45.
- A share for groups. The recordings show a player alone.
