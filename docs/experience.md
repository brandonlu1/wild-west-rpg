# Experience and levels

Built 2026-12-06 (design p4). Not played yet.

| Piece | Where | What it does |
| --- | --- | --- |
| Numbers | `Shared/Tables/Experience` | the curve (level 1 takes 40 kills, each level 12 more; a kill is worth 10 + 3 x its level), the level gap, creature tiers, and quests, events, discoveries and mining priced in kills |
| Rules | `Shared/Progression/Levels` | plain functions: XP for a kill or a source, XP through the levels into Renown, repairing a save |
| Renown rewards | `Shared/Tables/Renown` | titles and cosmetics by Renown level; data only, placeholder names |
| Experience | `Server/Services/Progression/Experience` | the save section `progression`, the Player attribute `Level`, the HUD bit `Level`, the level up and Renown moments (`Words.levelUp`, `Words.renown`) and each grant's XP chip ([ui](ui.md#popups-over-the-hud)) |
| Kill credit | `Server/Services/Core/Entities` | every player who hurt a creature since it last healed gets its kill; `onKilled` tells listeners |

Rules it keeps:

- **Kills.** Each credited player gets the creature's tier (NpcTypes `reward`:
  grind 1 kill, elite 4, miniboss 15, boss 40) at its level, counted as at
  most 5 levels above yours: full up to 4 levels below you, a quarter at 5
  to 7, nothing at 8 or more. Credit survives a new phase of the same fight
  (`Entities.restore(record, true)`); a full heal starts it over. Practice
  targets (`reward = "none"`) and records with no type pay nothing; players
  aren't records yet, and when they are they get no type, so a player kill
  never pays XP.
- **Everything else** is priced at the player's own level. A first visit to
  a place pays `discovery` through Progression/Discovery ([places](places.md)).
- **Past 30** the level stays 30 and the bar fills Renown levels (360 kills'
  worth each, about an hour).
- **Creatures** pass `type` (their NpcTypes key) and `maxHealth` to
  `Entities.add`; the row gives name, level and rank unless overridden. One
  with phases passes `finalDeath`: the Judge's first half ends at zero health
  but only the hall's is the kill. A creature that heals while hidden calls
  `Entities.heal` (keeps it out of reach), not `restore`.

For other services:

```lua
services.Experience.award(player, "discovery")  -- a key of Tables/Experience.sources: XP granted, or nil, "not loaded"
services.Experience.set(player, 30, 70)          -- test tools only (/max): level and Renown outright, no cards;
                                                 -- level listeners fire if the level went up
local stop = services.Entities.onKilled(function(kill)
	-- kill = { type, name, level, rank, reward, position, killers = { Player } }
end)
```

**Testing.** `dev/Tests/Cases/Experience_Test` (the curve against the design's
pacing, the gap, the prices, Renown, repair) and `EntitiesKills_Test` (who
gets a kill). Cases that need no running game also run outside Studio with
Lune: `lune run tools/tests/run_case.luau Experience_Test` from the repo
root. Both runners share the assertions in `dev/Tests/Expect`. Lune 0.10.5
mirrors `CFrame.lookAt` (and `lookAlong`, two-point `CFrame.new`) off the
axes, so the Lune runner hands modules `tools/tests/RobloxCFrame`, which
builds them as Roblox does; a probe that loads game modules its own way
should use it too (`CFrameLookAt_Test` guards it).

**Not built yet:**

- [ ] Handing out Renown rewards, once titles and cosmetics exist
- [ ] The daily job's three-a-day and the dungeon's once-a-day limits (those systems)

The live `XpScale` (double-XP events) multiplies every award: [analytics](analytics.md).
Then the player's XP boosts do (the XP Tonic, the 2x XP pass, a Round on
the House): [eagles](eagles.md).
