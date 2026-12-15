# Eagles and the Eagle shop

Built 2026-12-12 (design p6, features F09 and F69). Not played yet; pack ids
are 0 until the owner creates the products.

| Piece | Where | What it does |
| --- | --- | --- |
| Numbers | `Shared/Tables/Eagles` | the four packs, level-up pay, the milestone payment, every earning source |
| Shop rows | `Shared/Tables/EagleShop` | everything sold for Eagles, on sale or waiting for its system; paid random items carry their odds |
| Boost numbers | `Shared/Tables/Boosts` | the XP Tonic, the 2x XP pass and a Round on the House; which buildings are saloons |
| Rules | `Shared/Economy`: `EagleBalance`, `EagleIncome`, `EagleGoods`, `Odds`; `Shared/Progression/Boosts` | plain functions: the balance, what play pays, the shop's checks and Store rows, how chances are shown, boost sums |
| Eagles | `Server/Services/Economy/Eagles` | the save section `eagles`, earning, packs, charging |
| EagleShop | `Server/Services/Economy/EagleShop` | the Store's rows, the confirm popup, delivering each item (cosmetics through Inventory). The Store has no menu tab for now (`inMenu = false` on its spec), so players can't open it |
| XpBoosts | `Server/Services/Progression/XpBoosts` | the boosts on character XP (section `boosts`: tonic time left), the HUD bit Boosts |

## The balance

- **Two halves, one total.** The save keeps earned and bought Eagles apart;
  the Money chip and the Store show one total. Eagles are a number in the
  save, never an item, so nothing can trade them.
- **Spending takes bought Eagles first**, then earned ones (assumption: p6
  doesn't say; this keeps earned Eagles for rolls where only they may be
  used).
- **Paid random items** (Brand rolls, T44) pass `random = true` to
  `Eagles.charge`. Where Roblox's policy says paid random items are
  restricted, they spend earned Eagles only. A player whose policy hasn't been
  read yet, or can't be, counts as restricted. `Core/Policy` is the one reader
  of PolicyService, shared with [trading](trading.md): read on join, five
  tries with a longer wait after each.
- **Every grant and spend is checked on the server**: whole amounts from 1
  up, never past 1,000,000,000 a half, all or nothing. None of Eagles'
  functions yields, so a check and its change can't be split.

## Income

| Source | Eagles | When |
| --- | --- | --- |
| Level-ups | 20 a level, to level 30 (580 in all) | now, through `Experience.onLevelChanged` |
| Story milestones | 50 each | now: a fact marked `milestone` in `Tables/Facts` (Act1Finished so far) |
| Daily jobs | 15 each, three a day | now: claiming one on the Quests tab ([quests](quests.md#daily-jobs)) |
| Weekly bounty | 150 | `"weeklyBounty"` |
| Legend hunts | 25 | `"legendHunt"` |
| Mining caches | 5 to 25 | `"miningCache", amount` |
| Season free track | 300 | `"seasonFreeTrack"` |
| Packs | 100, 500, 1,100, 2,400 | developer products through Purchases ([robux](robux.md)) |

Level-ups and milestones are settled against what the save says was paid
(`paidToLevel`, `milestones`), so each lands once even after a crash, and a
save from before Eagles is paid for everything it already had on its next
load.

## The shop

| Item | Eagles | State |
| --- | --- | --- |
| XP Tonic | 50 | on sale: double character XP for an hour of play |
| Round on the House | 100 | on sale: +25% XP for 15 minutes to everyone in the buyer's saloon |
| Silverbelly Hat (outfit) | 250 | on sale: an untradeable Cosmetic from `Tables/Items` in the bag, one each; the hat mesh in pale felt (`Tables/Looks`) |
| Drifter's Duster (outfit), Blued steel finish (gun), Black saddle (horse) | 450, 150, 200 | wait for a coat mesh, gun finishes and saddles at the Stables |
| Brand Roll, Brand Roll x10 | 100, 1,000 | built, shut until the Brand powers are (`Tables/BrandRolls.open`); odds Common 55, Rare 33, Epic 10, Legendary 2 |
| Brand Seal | 1,300 | built, shut the same way ([brands](brands.md)) |
| Owner's Engraving | 150 | waits for gun engraving |
| The Gunsmith's Case (5 special-edition guns) | 400 to 900 | waits for the Case |
| Job Board refresh | 25 | waits for daily jobs |

- **Buying:** Store.Buy checks the item, then opens PurchaseConfirm with the
  price, its Robux cost in Pouches (the smallest pack) and a one-use token
  good for 2 minutes. Yes checks again, charges and delivers in one step that
  can't yield, so a double-sent Yes spends once. A delivery that fails gets
  its exact Eagles back.
- **A paid random item shows its odds** in its name in the Store list, and on
  the Brand roll screen and confirm popup, where it is bought. Every shown
  chance goes through `Economy.Odds.percent`, Roblox's rounding rule (paid
  random items page): no coarser than four places below the first non-zero
  digit, so 55/6 reads 9.1667% and a chance above 0 never reads 0%. A screen
  with rounded chances carries `Odds.ROUNDED`, Roblox's "Probabilities are
  rounded..." line.
- **Items bought on their own screen** (Brand rolls, the Seal): Buy opens
  that screen, and its system asks in the same confirm popup
  (`EagleShop.offer`) before it charges.
- **Adding an item:** a row in `Tables/EagleShop`, then in its system's
  `init`: `services.EagleShop.sells(key, { canBuy = fn, grant = fn })`
  (neither may yield), or `services.EagleShop.opens(key, fn)` for one bought
  on its own screen, and `onSale = true`. EagleShop refuses to start if an on-sale row has no
  effect or a row not on sale has one.

## XP boosts

They multiply character XP only (not professions), together with the live
XpScale, rounded once: `1 + tonic 1 + pass 1 + round 0.25`.

- **XP Tonic:** an hour of play, stacking to 10 hours; the time left is saved
  and only runs while the player is in the game.
- **2x XP pass:** the `DoubleXp` pass ([robux](robux.md)); Purchases calls
  `XpBoosts.setPass(player, owned)`.
- **Round on the House:** the buyer must stand in a saloon
  (`Tables/TownGrid.floorAt`); everyone there gets 15 minutes of real time,
  this session only. A second round starts the time again; rounds don't
  stack.
- The HUD bit Boosts lists what is running, a row each with its minutes left,
  its kind (`tonic`, `pass`, `round`) and its bonus ("2x"); the HUD draws a
  gold ring each after the status effects, emptying with the time left (the
  pass a full ring). It closes when nothing is.

## Assumptions (design left these open)

- Spending order: bought first, then earned.
- Unknown policy answer counts as restricted.
- The tonic's hour is play time, not real time; a round's 15 minutes are real
  time and end with the session.
- Cosmetics are Inventory items (worn as looks, never traded), not a separate
  record. A cosmetic on sale must have a look, so nobody pays for something
  that doesn't show; the shop's checks refuse one without. The Silverbelly Hat
  (a recolour of the existing hat) is the one on sale; the rest wait. A
  cosmetic needs a free bag slot.
- The Respec Token isn't sold for Eagles: respecs cost Robux (user decision).
- Pack Robux prices are read on the server (base price); the real Store
  screen should read them on the client so price tests show each player
  theirs.

```lua
services.Eagles.balance(player)                            -- the one total, or nil
services.Eagles.canAfford(player, 100, true)               -- ok, error? ("not enough earned")
services.Eagles.charge(player, 100, Flows.buy("BrandRoll"), true) -- split, or nil, error
services.Eagles.refund(player, split)
services.Eagles.earn(player, "miningCache", 12)            -- Eagles credited, or nil, error
services.XpBoosts.multiplier(player)                       -- 1 with no boost
```

**Testing.** `dev/Tests/Cases/Eagles_Test` (balance, income, shop table,
packs, dashboard reasons, boosts, saloon floors); runs in Lune with
`lune run tools/tests/run_case.luau Eagles_Test`.
