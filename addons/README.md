# Addons

Client addons for WildStar (client build 16042) used with Bezgelor.

- `BezgelorFieldKit/`, `test/` – part of the Bezgelor project, licensed under the
  repository's AGPL-3.0.
- All other folders – the **recommended addon collection** shown in the
  [launcher](../tools/launcher), listed in `manifest.json`.

## Recommended addon collection

Classic community addons, mostly from the WildStar section on CurseForge. Only addons
whose license permits redistribution are included.

| Addon | Author | Version | License |
|---|---|---|---|
| Builder | YellowKiwi | 0.4.6 | Public Domain |
| CandyUI | Neil Smith | 0.7 | GPL-3.0 |
| CarbineUIFixes | Zod Bain@Jabbit | 0.7.2 | MIT |
| CostumesExpanded | Aramunn | 15.0 | MIT |
| EldanArchive | voxan-dev | 0.1.0 | MIT |
| ForgeUI | WintyBadass | 0.5.13 | MIT |
| ForgeUI_ActionSets | Veex | – | MIT |
| Killroy | Scriptorium | 1.8.4.2 | GPL-3.0 |
| PerspectivePlates | Blaaznar | 15.0.0 | LGPL-3.0 |
| QuestLogImproved | Aramunn | 15.1 | MIT |
| SteadyPlates | Jos_eu | 85 | GPL-3.0 |
| TapThat | Zorglub | – | GPL-3.0 |
| Threat | Zhevron | 2.1.1 | GPL-3.0 |
| UnitedDialogs | Jos_eu | 39 | GPL-3.0 |
| YetAnotherCombatMod | Neotms | 1.2.6 | BSD-3-Clause |
| tLoot | Toez & Olivar Nax | 2.4 | MIT |

`manifest.json` is the machine-readable list (folders per addon, license, source).
Addon packages with several folders (CandyUI, ForgeUI) must be installed as a whole.

**Manual install:** copy all folders of an addon (see `folders` in `manifest.json`) to
`%APPDATA%\NCSOFT\WildStar\Addons\` and restart the client.

### Licenses

The collection is **not** covered by the repository's AGPL-3.0. Each addon remains the
property of its authors and is licensed under the license file in its folder or the license
stated on its CurseForge project page (`source` in `manifest.json`). The addons are mirrored
unmodified; only missing license files were added, based on the license stated on CurseForge
or in the project repository. Changes to code are documented in a `MODIFICATIONS.md` in the
addon's folder.

Authors who do not want their addon listed here: please open an issue and it will be removed.

WildStar is a trademark of NCSOFT. This collection is not affiliated with NCSOFT,
Carbine Studios or CurseForge.
