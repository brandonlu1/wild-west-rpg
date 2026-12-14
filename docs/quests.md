# Quests

Built 2026-12-06 to the user's checklist design. Not played yet.

A quest is a **checklist checked live** against what is true for the player
right now, never a saved progress bar. The save (section `quests`) keeps only
what is taken (with the kill tally at that moment), what is done (how many
times, when last) and what is tracked (at most 3, newest on the HUD).

| Piece | Where | What it does |
| --- | --- | --- |
| Conditions | `Shared/Quests/Conditions` | the one vocabulary: `item`, `level`, `quest`, `kills`, `fact`, `horses`, `any`, `never` |
| Quests | `Shared/Tables/Quests` | every quest as data: requires, checklist, repeats, rewards |
| Facts | `Shared/Tables/Facts` | every story fact, declared once; one marked `milestone` pays 50 Eagles once ([eagles](eagles.md)) |
| Model | `Shared/Quests/Model` | the rules (tests: `dev/Tests/Cases/Quests_Test`) |
| Quests | `Server/Services/Quests/Quests` | taking, hand-in, rewards, the tracker and Quests tab |
| KillTallies | `Server/Services/Quests/KillTallies` | kills by creature per player (section `tallies`), loot's damage share |
| StoryFacts | `Server/Services/Quests/StoryFacts` | story facts per player (section `facts`) |

```lua
WolfHunt = {
	name = "Wolves in the Timber", kind = "Side",
	giver = "trapper", turnIn = "trapper", turnInText = "Tell the trapper",
	requires = { C.level(8), C.quest("CoyoteHides") }, tease = true, -- locked until both hold
	checklist = { C.kills({ "Wolf" }, 6), C.item("WolfPelt", 3, true) }, -- true: handed over
	repeats = "weekly", -- nil (once), "always", "daily", "weekly", { cooldown = s }; times = cap
	rewards = { xp = "sideQuest", dollars = 60 },
},
```

- **Kills** count from the tally when the quest was taken, for players who
  dealt loot's damage share, so tags in a crowd don't count.
- **Items** count the bag only (worn gear can't be handed over).
- **Hand-in** (`Quests.turnIn(player, npc)`; `Quests.offers(player, npc)`
  lists what a townsperson offers, both for the coming dialogue) re-checks,
  makes sure reward items fit, takes the items, records it done and pays XP,
  dollars, items and story facts in one step that can't yield: paid once. A
  quest with no `turnIn` completes the moment its checklist holds; `autoStart`
  ones take themselves (the story's opening). `Quests.onCompleted(fn(player, id))`
  hears every finished quest after its rewards (the onboarding funnel uses it).
- **One re-check per player per frame** after anything the checklist reads
  changes; the HUD's tracked quest and the Quests tab are sent only when they
  change.
- **Repeats** turn over at 08:00 UTC (decision D08), weeks on Monday.
- **Quests_Test** fails on an unknown item, creature, quest, townsperson, XP
  source or fact, quests that require each other, a fact nobody sets, and a
  repeatable quest paying more than buying its inputs costs.
- **Missions** (instanced story chapters) aren't here: the Missions place will
  set a story fact when one is finished.
