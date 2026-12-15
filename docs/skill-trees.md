# Skill trees

Built 2026-12-06 from the page "Skill Trees V1", which the user agreed. On 2026-12-14 the user swapped the combat trees for four columns, each a list of stats you climb with special skills branching off (the page "Skills tab layout"), and the Skills tab was built. The user found that first tab (a tree of nodes with one card to learn from) too hard to use, so the same day it became a plain list with a + on every stat (code only, not played). Later that day the user picked option A of the page "Skills tab: stat list with tabs" and had it replace that list: one tree at a time picked from tabs, stats with 5 ranks, and special skills that are never bought but unlock by themselves on their stat's track (branch `skills-stat-tabs`, code only, not played).

| Piece | Where | What it does |
| --- | --- | --- |
| Trees | `Shared/Tables/SkillTrees` | The Skills tab's trees (`TAB_TREES`): **Quick** (Speed, Jump, Footwork; Roll unlocks at Speed rank 1, Double Jump at Jump rank 3, Double Roll at Footwork rank 3), **Tough** (Toughness, Stamina, Recovery), **Sharp** (Focus; Steady Aim at Focus rank 3) and **Blade** (empty until melee combat). **Mining**, plus the trades **Gunsmithing**, **Leatherworking** and **Apothecary**. Also the levels the loadout slots open at |
| Rules | `Shared/Progression/SkillRules` | Points, gates, buying and undo, slots, respec and save repair, as plain functions (tests: `SkillRules_Test`) |
| Skills | `Server/Services/Progression/Skills` | The save section `skills`, the Skills tab's intents and data, the Player attribute `Augments`, and hooks for the systems the skills change |
| Skills tab | `Client/Controllers/SkillsController` | The menu shell's Skills page (K) on the Glass kit. One tree shows at a time (`List`), picked from `Tabs`: a bar under the points on PC, a rail down the left on phones; a tab where a point can go now says "+ READY" (a gold dot on phones). Each stat is a row (`Row`) saying what it gives now and at its next rank (gold while a point can go there), with a + that spends a point at once and - to take it back for a minute; a gated row says what it needs in red. Its ranks fill a bar shaped like the HUD's health tube (`Glass.Bars.tube`, a notch between ranks, in the tree's colour), and a skill splits the bar at the rank that unlocks it, tagged RANK n, LV n, WEAR or WORN: pressing an unlocked one wears or takes it off, pressing a locked one says what it waits for. The points and the worn slots are along the top on PC and down the right on phones (`Summary`); the two-tap reset (`Respec`) is in the tree's heading on PC and under the rail on phones. Studio shows the spec's sample until the server answers ([ui](ui.md)) |
| Professions | `Shared/Tables/Professions`, `Shared/Progression/ProfessionLevels`, `Server/Services/Progression/Professions` | Mining and the three trades, levels 1 to 20 from their own XP, in the save section `professions` (tests: `ProfessionLevels_Test`). Mining pays the XP on each ore's row. Stations are parts or models tagged `ClaimBoard`, `GunsmithBench`, `TailorTable` or `DoctorCounter`; the HUD bit `Working` (badge: name, level, XP) names the profession being worked |
| Stations | `Server/Services/World/Stations`, `Shared/Screens/TradeLayouts`, `Client/Controllers/StationScreens` | Built 2026-12-07 from the approved "Trade Screens Mock" (code only, not played). At start it places a claim board out front of each carved cave mouth and the gunsmith's bench beside the gunsmith (part-built placeholders), each with a prompt (E, or D-pad right). The prompt opens the station's screen: Mining's tree as a mine shaft, the bench's Work and Skills tabs with Gunsmithing's tree as a blueprint. Tap a skill to read it, hold to learn it. Visits work like Vendors' counters. A profession level up shows the skill up moment ("Mining 8" and the points to spend; Skills). The HUD's level badge swaps to the profession being worked (Hud Vitals) until a gun is drawn or the player is hit (tests: `TradeLayouts_Test`) |

Rules it keeps:

- **Points.**
  - One a player level from level 2, plus 3 story milestones (`SkillTrees.MILESTONES`; any other id is refused), gives 32 at level 30. The tab's trees share this pool; every rank in them costs 35 (Quick 15, Tough 15, Sharp 5), 3 more than a level 30 player earns, so a full build leaves 3 ranks to choose against. These are first numbers, to tune after play.
  - Mining and each trade get points from their own level (one a level from level 2), spent **only at their station** (within 12 studs of a tagged station in Workspace); a respec refunds anywhere. An old single Crafting entry is dropped (no one could level it). Leatherworking and Apothecary points wait for their stations.
- **Gates.**
  - A tree's stats are climbed in order: each needs rank 1 of the stat before it. Stats have 5 ranks at 1 point each (`SkillTrees.STAT_RANKS`).
  - A special skill (an augment) is never bought: it unlocks by itself once its stat reaches its rank and the player reaches its level (Roll at Speed 1, Steady Aim 6, Double Jump 8, Double Roll 12, the last three at rank 3). One that unlocks from a point spent or a level up is worn at once in the lowest free open slot, and a toast says so (or that the slots are full). Two exceptions, each told to wear it from Skills: Roll is never worn by itself (`byHand`: it swaps the player's dodge), and Double Roll only beside a worn Roll (`upgrades`: it does nothing alone). One taken off stays off until it locks and unlocks again; taking back a rank it needs locks it and takes it off (`SkillRules.wearNew`, `unlocked`, `lockProblem`). What was unlocked before a session isn't worn by itself.
  - Profession nodes need the profession's level.
- **Undo.** A rank can be taken back only within 60 seconds of buying it (timed on the server), only until its tree's screen opens again, and only if no other skill needs it. Anything older needs a respec.
- **Respec.**
  - Refunds one whole tree and empties the slots that held its nodes.
  - The first respec is free. Later ones each spend a respec token, which the Robux product will grant; it isn't on sale yet.
- **Loadout.**
  - Slots open at levels 1, 1, 5 and 10; the Robux pass adds a fifth.
  - A slot holds an unlocked augment; stats are always on.
  - Only open slots count, so a skill left in slot 5 after the pass lapses does nothing.
- **Repair.** On load, a tree that no longer fits its gates is refunded for free, and so is every tree of a pool spent past its points (after a retune). A warning names each fix. Ranks in the old combat and Body trees are unknown nodes now, so repair drops them; their points come back. So do the 2 points each augment cost before skills unlocked by themselves; a worn one that is still unlocked stays worn.
- **Tester points.** A build's `testerPoints` (by pool) are extra points a tester gave themselves with `/max` (`Server/Services/Core/TesterCommands`): level 30 plus 70 Renown, every profession at 20, every rank of every tree (`SkillRules.maxOut`; tester points only cover what earned points can't, such as the 3 the tab's 35 need past the 32 a player can earn) and Steady Aim, Double Jump, Double Roll and Roll in slots 1 to 4. They are saved and counted like earned points, so repair keeps a maxed build. Only testers (`Util/Tester`: anyone in Studio, the owner live) can run it; players never get any.

For other services:

```lua
services.Skills.statBonus(player, "maxHealth")   -- summed effects of owned stats and passives
services.Skills.slotted(player, "augment")       -- server; on either side: Augments.has(player, "SteadyAim")
services.Skills.onChanged(function(player) end)  -- the build or the open slots changed
services.Skills.grantMilestone(player, "act1_end")
services.Skills.grantRespecToken(player)          -- from the respec product's receipt
services.Professions.award(player, "mining", 20)  -- levels gained, or nil, "not loaded"
services.Professions.level(player, "mining")
services.Professions.atStation(player, "gunsmithing") -- within reach of a tagged bench
services.Professions.markWorking(player, "mining")    -- the HUD badge swaps (HUD bit Working)
services.Skills.stationView(player, "gunsmithing")    -- free points and { skill, rank, problem } rows
services.Skills.maxOut(player)                        -- test tools only: every rank (SkillRules.maxOut); what fell short
services.Professions.setLevel(player, "mining", 20)   -- test tools only: no card, no onLevelChanged
services.Skills.treeOpened(player, "gunsmithing")     -- a screen showing the tree opened; ends its undo window
services.Professions.badge(player, "mining")          -- { trade, name, level, xp, xpMax } for the HUD badge
services.Stations.open(player, station)               -- a tagged station's screen, if the player is at it
```

**Body stats** (T21, code only, not played): `Server/Services/Progression/PlayerBody`
works a player's body out of their level, worn gear and the stats of the Quick, Tough and Sharp columns
(`Shared/Progression/BodyStats`, tests: `BodyStats_Test`) on every spawn, save
load, level up, rank change, respec and worn-gear change. It is the only writer
of their `Humanoid.MaxHealth` and `Armor` attribute:

- Max health: 100, plus gear, plus 2 a level past the first, plus Toughness.
- Jump height: the place's `StarterPlayer` jump times 1 + Jump's bonus (the
  matching JumpPower on a JumpPower place).
- The movement and aim scales in `Shared/Movement/CharacterScales`, character
  attributes that movement reads on the server and the predicting device, so
  prediction stays in step: `RunScale` (Speed: the run, also carried out of a
  dash, roll or slide), `EnergyScale` (Stamina), `RefillScale` (Recovery: the
  refill wait and time; never under a quarter), `CooldownScale` (Footwork: dash
  and roll, never under a quarter nor shorter than the move's clip) and
  `SpreadScale` (Focus: shot spread on the shooter's device and the crosshair's
  ring; the server's hip-spread check still bounds it). None is set at 1.
- Kept as they were: walking and crouching speed, the winded threshold
  (`Config.Energy.recover`), the slide's cooldown.

**Augments.** Skills keeps the slotted ones (open slots only) in the Player
attribute `Augments`, a bit set (a number: under server authority Roblox
replicates a string attribute only up to 50 characters, and five ids
joined can pass that); `Shared/Progression/Augments` owns its format and
`Augments.has(player, id)` reads it on either side (an id that isn't an
augment errors). Built so far:

- **Steady Aim** (T35, code only, not played; `Shared/Progression/SteadyAim`,
  tests: `SteadyAim_Test`). Aiming while still (on the ground, slower than the
  idle's 0.75 studs a second) closes the spread to a pin over 0.6 seconds; a
  step, a jump or lowering the gun opens it again at once. Hip shots and
  guns firing more than one bullet a shot (the shotgun) are unchanged. The
  shooter's device applies it after Focus in `AimController.shotSpread`, which
  the crosshair's ring and WeaponController's shots both use. It only narrows,
  so WeaponService's hip-spread check stays the ceiling.
- **Double Jump** and **Double Roll** (T36, code only, not played; tests:
  `MoveAugments_Test`). Movement reads both into its rig whenever the
  attribute changes, on the server and the predicting device alike, and the
  moves run in the simulation: a second jump in the air, once per time in the
  air (`Movement/DoubleJump`), and a second roll within half a second of a
  roll ending (`Movement/Roll`). Details in [movement](movement.md).
- **Roll** (2026-12-14, code only, not played; tests: `Dodge_Test`,
  `SkillRules_Test`). The dodge pick (user, 2026-12-14): every player dashes on
  the Dodge input until they wear Roll, then it rolls; taking it off brings the
  dash back. `Movement/Dodge` reads it from the attribute, so the pick is saved
  with the slots and costs a slot. Double Roll upgrades it. It sits on Speed's
  track, not Footwork's, because the tab's row holds one skill a track and
  Footwork has Double Roll.

**Not built yet:**
- [x] Body stats in movement, health and aim, plus +2 max health a level (T21; see Body stats above)
- [x] Steady Aim (T35; see Augments above)
- [x] Double Jump and Double Roll (T36; see Augments above)
- [x] Roll, the dodge pick (2026-12-14; see Augments above)
- [ ] Flash Step and Ground Slam, after their art; they rejoin a column's data when built (the tab shows only what works)
- [x] Mining tree effects in Mining (T34): Sure Swing widens the timing window, Rich Seams adds one
      ore, Hard Rock takes one fewer good swing (copper and silver, then every vein); rules in
      `Shared/Progression/MiningSkills` (tests: `MiningSkills_Test`). The server puts the bonuses
      on the Player (`MiningWindowBonus`, `MiningFewerSwings`; a change closes the device's bar, and
      the pips count from the second); Sure Swing's window travels with the server's bar
      ([mining](mining.md))
- [ ] Lucky Strike (needs a gem item and icon), Prospector's Eye (needs compass pins), Pan Master
      (needs panning); the trades' XP and effects once crafting exists
- [ ] The stations' art; the tailor's table and doctor's counter; the bench's Work tab (crafting)
- [ ] More special skills and each column's capstone (draft: Fast Hands reload, Bullseye), each added to its column when built; Blade's column with melee combat
- [x] The respec product and the fifth-slot pass, through Services/Economy/Purchases (ids still 0 until the game's owner creates them)
- [x] The Skills tab (`Client/SkillsController`, 2026-12-14; code only, not played), rebuilt the same day as tabs of stat lists with skills unlocking on their tracks (branch `skills-stat-tabs`)
