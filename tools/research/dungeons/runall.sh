#!/bin/bash
HERE="$(cd "$HERE" && pwd)"
mkdir -p "${DUNGEON_SCRATCH:-$HOME/.cache/bezgelor-dungeon-research}"
cd "${DUNGEON_SCRATCH:-$HOME/.cache/bezgelor-dungeon-research}"
X='Warplot|Clone|Quest Boss|\(Solo\)|Grimvault|Hub|MC09|TEST|Housing|Auroria|Raid Key|C1061|Holostation|Arcterra|Frostgale|Lockbox|Wilderrun T|Algoroc|Celestion|Deradune|Halon Ring|Dreadmoor|Coralus|Ellevar|Farside|Intro - Camera|GC2\d\d'
EXCLUDE="$X" python3 "$HERE"/dump.py stormtalons-lair 382 '\[STL\]|Stormtalon'
EXCLUDE="$X" python3 "$HERE"/dump.py ruins-of-kel-voreth 1336 '\[KV\]|Kel Voreth'
EXCLUDE="$X" python3 "$HERE"/dump.py skullcano 1263 '\[SK\]|Skullcano'
EXCLUDE="$X" python3 "$HERE"/dump.py sanctuary-of-the-swordmaiden 1271 '\[TS\]|Swordmaiden|SotSM'
EXCLUDE="$X" python3 "$HERE"/dump.py ultimate-protogames 2980 '\[UP\]|Ultimate Protogames'
EXCLUDE="$X" python3 "$HERE"/dump.py protogames-academy 3173 '\[UPJ\]|Protogames Academy'
NO_ENNN=1 EXCLUDE="$X" python3 "$HERE"/dump.py hycrest-insurrection 1149 'Hycrest\s*Adv|HycrestAdv'
NO_ENNN=1 EXCLUDE="$X" python3 "$HERE"/dump.py riot-in-the-void 1437 'Astrovoid'
NO_ENNN=1 EXCLUDE="$X" python3 "$HERE"/dump.py war-of-the-wilds 1393 'NWADV|NWAdv|Northern Wilds Adventure'
NO_ENNN=1 EXCLUDE="$X" python3 "$HERE"/dump.py siege-of-tempest-refuge 1233 'Galeras Adventure|GalerasAdv'
NO_ENNN=1 EXCLUDE="$X" python3 "$HERE"/dump.py crimelords-of-whitevale 1323 'Whitevale Adv|AdvWhitevale|WhitevaleAdv|WV-A-CBC'
NO_ENNN=1 EXCLUDE="$X" python3 "$HERE"/dump.py malgrave-trail 1181 'Malgrave Adventure'
NO_ENNN=1 EXCLUDE="$X" python3 "$HERE"/dump.py bay-of-betrayal 3176 'Levian Bay Adventure|Bay of Betrayal'
for f in dump/*.txt; do case "$f" in *probe*|*.spells.txt) ;; *) python3 "$HERE"/compact.py "$PWD/$f" >/dev/null ;; esac; done
