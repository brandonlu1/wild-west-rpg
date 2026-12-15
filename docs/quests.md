# Quests

Built 2026-12-06 to the user's checklist design; the Quests tab, job board,
daily jobs, achievements and story tab added 2026-12-14. Not played yet.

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
| Quests | `Server/Services/Quests/Quests` | taking, hand-in, claiming, rewards, the tracker and Quests tab |
| JobBoard | `Server/Services/Quests/JobBoard` | the board on Station Square and its buttons |
| Achievements | `Server/Services/Quests/Achievements` | claims (save section `achievements`); goals in `Shared/Tables/Achievements`, rules in `Shared/Quests/Achievements` |
| Story | `Shared/Tables/Story` | Act 1's twelve chapters as the Story tab lists them |
| The pages | `Client/Controllers/QuestController` | the Quests tab (`LogView`, `DailyView`, `FeatsView`) and the board (`BoardScreen`) |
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
- **Talks** ([dialogue](dialogue.md)) offer a townsperson's quests and take
  them in, through `Quests.status`, `Quests.card` (the quest card) and
  `Quests.claim(player, id, npc)`, which fails with `Quests.NO_ROOM` when the
  reward won't fit. Story quests skip the cap on quests taken at once, as
  `autoStart` ones do, so the story never waits on a full log.
- **Hand-in** (`Quests.turnIn(player, npc)`; `Quests.offers(player, npc)`
  lists what a townsperson offers) re-checks,
  makes sure reward items fit, takes the items, records it done and pays XP,
  dollars, items and story facts in one step that can't yield: paid once,
  then the "Quest complete" moment shows what it paid (`Words.questDone`). A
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

## The Quests tab

| View | What it shows |
| --- | --- |
| Story | story quests under way, then the act's chapters: done, under way, next or locked |
| My quests | board jobs and other side quests taken: track, show on map, abandon |
| Daily | the three daily jobs, claimed here |
| Achievements | lifetime goals in tiers, claimed here |

`Quests` sends one `Quests` payload: `Model.view`, `chapters`, and whatever
another service adds with `Quests.extendView` (Achievements adds `feats`).
A chapter with no `quest` in `Tables/Story` reads "Not in the game yet".
Show on map opens the Map tab at the quest's `where`, a place id.

## The job board

A quest with `board = { tag, order, wanted? }` and `turnIn = "board"` is a
poster: taken at the board, listed under My quests, paid at the board. The
prompt opens the `JobBoard` screen; every button re-checks that the player
opened it and still stands in reach. The board is built from parts by the
service (`SPOT`), so nothing in the place file holds it.

## Daily jobs

A quest with `daily = true`, `turnIn = "tab"`: it takes itself, is claimed on
the Daily view, can't be abandoned, and lapses at the reset, so yesterday's
progress isn't kept. It pays XP and Eagles ([eagles](eagles.md)). All three
are the same every day; there is no pool to draw from yet.

## Achievements

Every counter reads something the game already saves (level, finished jobs
and story quests, kill tallies, places found), so there is nothing extra to
track. Tiers are claimed one at a time and pay dollars or a title. Titles
are saved; nothing shows them over heads yet.
