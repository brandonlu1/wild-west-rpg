# Money and vendors

Built 2026-12-06 (feature F08, the backend). The Shop screen's counters
became talks with their keepers on 2026-12-14; the other screens come
later. Not played yet.

| Piece | Where | What it does |
| --- | --- | --- |
| Money | `Shared/Tables/Money` | starting purse ($50), the purse's bound, dollars per kill by level and rank |
| Vendors | `Shared/Tables/Vendors` | each counter's screen, stock, prices, level gates and buy-back prices |
| Economy | `Shared/Economy` (`Purse`, `Income`, `Vendor`) | the rules as plain functions (tests: `dev/Tests/Cases/Economy_Test`) |
| Wallet | `Server/Services/Economy/Wallet` | the saved Dollars (section `wallet`), the HUD's Money bit and the chips for money earned (both currencies, not refunds), pay and charge |
| Vendors | `Server/Services/Economy/Vendors` | the UiBridge handlers for every counter |
| Stables | `Server/Services/Mounts/Stables` | horses a player owns (section `stable`, six stalls) |

- **Counters:** General Store (tools and bags; buys back tools, bags and gear at about a
  quarter), Gunsmith (guns; long guns at level 15), Tailor and Hatter (plain
  gear), Stables (horses by coat), Assay Office (ore). The tools design p5
  sells elsewhere have their own counters on the Shop screen: Doctor (field
  tonic), Stage office (spyglass, level 5), Trapper (bear trap, level 10),
  Saddler (saddlebags) and the outlaw fence camp (lockpicks, level 8), each
  buying back at about a quarter ([tools](tools.md)). Eagle goods are in
  the Store tab ([eagles](eagles.md)). A test checks no counter pays more for anything than
  another sells it for. The level to buy is the highest of the row's, the
  item's and its slot's (long guns wait for the level-15 slot).
- **Keepers:** every Shop-screen counter has a `keeper` (name and role, on the
  name plate) and a `called` ("the general store", for "the trapper does").
  A townsperson keeps a counter when its spot in `Tables/TownsfolkSpots` names
  the vendor (`vendor`, the model's `Vendor` attribute): its prompt says Shop,
  and `Npc/Dialogue` opens the counter as a talk (stand still, the talk
  camera, ends on a hit, out of reach or Leave). The General Store's clerk
  and the Saddler in the Saddlery stand in town so far; the other keepers'
  names are placeholders (2026-12-14). The client's counter is in [dialogue](dialogue.md).
- **The Shop view:** buy rows carry `owned` (how many the player has); sell
  rows list the whole bag, sellable first, with `price` 0 for what this
  counter doesn't buy (the keeper names one that does). A row's `pitch` in
  `Tables/Vendors` is the keeper's line about it. A counter with `crafts`
  also sends `make` rows: the fee, level, `owned` and each material's
  `needs` with `have` (unlocked bag items, what the craft can take).
- **Crafting** (user, 2026-12-14): a keeper makes an item from creature drops
  for a fee, at once (`Shop.Craft { shop, item }`, the MAKE tab). A recipe in
  `Tables/Vendors` `crafts` is `{ item, needs = { { item, count } }, fee,
  level?, pitch? }`. The server checks the recipe, level, materials, fee and
  bag room in that order (`not made here`, `level`, `materials`, `not
  enough`, `bag full`), then charges the fee (`craft:{item}` in Flows), takes
  the materials from unlocked bag records and grants one item, without
  yielding; if any step fails it gives every taken record back and refunds.
  The fee is at least the item's best buy-back anywhere, so making and
  selling can't print money (a test checks it). The Saddler makes the
  Drifter's Hat and the three hide bags (the General Store still sells the
  bags; making them is the cheaper way). Coyote hide, wolf pelts, tarantula
  silk and rattler skin have stand-in pictures until their models exist.
- **At the counter only:** `Vendors.open(player, vendorId, keeper?)` (from the
  keeper's prompt; `keeper = { at, model }` aims the talk camera) shows its
  screen with live data, `Vendors.leave(player, tellClient)` ends the visit,
  and that player may trade there while within 24 studs. Each button goes to the counter the
  player has open on its screen, so a second Gunsmith or Stables is only a
  row in `Tables.Vendors`. Trades are at most four a second, and
  each checks, charges and delivers without yielding, so a double-sent Buy
  can't spend twice. A purchase that wouldn't fit the bag is refused rather
  than sent to overflow.
- **Kills pay** `(2 + level / 2) x worth` dollars to every player credited
  with the kill (`Entities.onKilled`), where worth is the creature's reward
  tier in `Tables.Experience` (grind 1, elite 4, miniboss 15, boss 40), the
  same worth its XP uses. Practice targets and players pay nothing.

```lua
services.Wallet.balance(player)                  -- number? (nil until the save is in)
services.Wallet.pay(player, 40, "bounty")        -- ok, error?  ("purse full")
services.Wallet.charge(player, 120, "respec")    -- ok, error?  ("not enough"), all or nothing
services.Wallet.onChanged(fn(player, dollars, delta, why))
services.Vendors.open(player, "GeneralStore", { at = cframe, model = keeper })
services.Vendors.leave(player, true)
services.Vendors.onPurchased(fn(player, what)) -- paid for and handed over
```

Prices are first guesses (preview with a level slider:
https://claude.ai/artifact/FnEyPjJNfajbSyPckEZnEn).

Live settings (`KillDollarsScale`, `VendorsOpen`) and the economy events: [analytics](analytics.md).
