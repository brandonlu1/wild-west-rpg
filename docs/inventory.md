# Inventory and gear

Built 2026-12-01 (user: our own inventory, not Roblox's backpack; gear slots
for hat, shirt, pants, boots etc.; a set bag size). Not played yet.

| Piece | Where | What it does |
| --- | --- | --- |
| Items | `Shared/Tables/Items` | one row per kind of item: kind (Gun, Gear, Cosmetic, Material, Tool), slot, rarity, stack, level, stats, space (bags), starter. Rows are placeholders |
| Slots | `Shared/Inventory/Slots` | Hat, Top, Hands (gloves), Pants, Boots, Bag, Charm (gear), Sidearm, LongGun (level 15), Blade, Throwable (weapons), Tool (the hotbar's tool key, [tools](tools.md)). Which slots take looks |
| Storage | `Shared/Tables/Storage` | bag and Vault sizes, the Vault pass and product ids |
| Model | `Shared/Inventory/Model` | every rule, as plain functions over the saved data (tests: `dev/Tests/Cases`) |
| Browse | `Shared/Inventory/Browse` | what the page shows: its worn slots and their words, search, slot filter, stat comparison |
| Snapshot | `Shared/Inventory/Snapshot` | the client's copy as changes: `diff` on the server, `apply` on the client |
| Sync | `Shared/Inventory/Sync` | numbers those messages and keeps the client's copy in step (the server's Sender, the client's Copy) |
| Inventory | `Server/Services/Trading/Inventory` | owns the data, answers requests, sends a snapshot then patches, wears the gear, logs owners |
| TradeLog | `Server/Services/Trading/TradeLog` | every item in or out, by serial (in memory); each trade also in `Cloud/TradeStore`, which outlives the server ([trading](trading.md)) |
| InventoryController | `Client/Controllers/InventoryController` | the latest snapshot, `request(op, args, done)`, error words; turns off Roblox's backpack |
| Satchel | `InventoryController/Satchel` | the inventory page, [below](#the-page) |

## The page

The Inventory tab of the menu shell ([ui](ui.md)), built 2026-12-14 from
the inventory page canvas
(https://claude.ai/artifact/MX9mt6dcdsignQfpjmXTuz). Not played yet. B, Tab
(the hub opens on it) or the HUD's Inventory button (phones) opens it; Roblox's own
backpack and its ` key are off.

- **Left:** search (name, kind or rarity), SORT, the bag count (and what
  waits in overflow), and the bag as a grid: one cell per bag slot, so the
  empty ones show the room left.
- **Right:** the character in a ViewportFrame (drag to turn; arrows on PC),
  a still copy of the real one, so worn gear shows by itself. Around it the
  worn slots: Head, Body, Pants, Feet, Charm; Hands, Item 1 and Item 2 (the
  `Sidearm` and `LongGun` slots, hotbar keys 1 and 2), Tool, Bag. Under it
  Level (PC), Health and Armor from gear. `Blade` and `Throwable` are left
  off until an item goes in them (`Browse_Test` fails when one does).
- **Picking** a bag item opens a card: its stats against what is worn there,
  EQUIP (WEAR for a look), LOCK, DROP (asks twice). Two quick clicks wear it.
  Picking a worn slot also narrows the bag to what fits it, and the card
  offers TAKE OFF, and LOOK OFF when a look is worn over gear.
- On PC the card docks at the end of the grid away from the picked item; on
  phones it covers the character.
- Files: `Satchel/init` (the page), `Layout` (both screens' numbers), `Card`,
  `Avatar`. The cells are `Ui.Glass.Tile` with `Ui.ItemIcons` (one line icon
  per slot or item), both shared with the popups; the bag doesn't show the
  item renders (`Ui.ItemArt`) yet.
- **Gloves:** `WorkGloves` is the only one and nothing sells or drops it yet;
  in Studio the page's TEST ITEMS grants it.

Rules the Model keeps:

- **Serials.** Every record has its own serial (a GUID); stackable materials
  share one record per stack. Serials survive overflow and trades.
- **Room** (user, 2026-12-06: play grows what you carry, Robux grows what
  you keep). **The bag** holds 30 (`Storage.BAG_BASE`) plus the `space` of
  the bag worn in the Bag slot (Possibles Bag +6, Haversack +12, Tooled
  Leather Satchel +20: crafted or bought with dollars); clothes add none.
  Worn items don't count. A grant that doesn't fit waits in **overflow** and
  moves in when room opens. Nothing is ever lost to a full bag.
- **The Vault** is Robux only: the Vault Unlock pass opens 20 slots, each
  Vault Expansion adds 10, five at most. Items always come back out, even
  without the pass. Vaulted items can't be worn, sold, dropped, traded or
  used up.
- **The lock** is free: a locked item can't be sold, dropped, traded or used
  up (quests, crafting), and new loot never tops up a locked stack. The lock
  stays through wearing, the Vault and overflow. Locked items don't show in a
  counter's sell list (`Inventory.bag` lists only what may leave).
- **Wearing** swaps with whatever was in the slot, so it works with a full
  bag. Item level and slot level are both checked (Player attribute `Level`,
  set by Experience). Taking off needs a free slot. A smaller bag (or none)
  sends what no longer fits to overflow, last items first, serials kept; a
  worn bag comes off even when the bag is full. Owning the Vault pass is
  kept per session (Roblox knows), never saved.
- **Looks.** A Cosmetic goes on as the slot's look, over the gear. Looks
  never give stats. Some are sold for Eagles ([eagles](eagles.md)).
- **Tools** (T43, [tools](tools.md)). `Model.carried` counts a key in the bag
  and worn, locked ones too (never the Vault or overflow): what a tool's use
  may count on. `Model.useWorn` uses up the worn stack (a tonic drunk, lock
  or not: the lock guards against selling and crafting, not the player's own
  use) and moves the bag's next stack of the key into the slot. A worn bag
  used up with no spare shrinks the bag like taking it off, and the use is
  refused if overflow can't take the rest.
- **Given back keeps its source.** What a vendor or quest takes and then can't
  pay for goes back with `Inventory.giveBack`: the records as they were taken,
  so bought stays bought and found stays found (`Model.takeKey` and
  `Inventory.take` return them). It never refuses: what no longer fits waits in
  overflow.
- **All or nothing.** Every change checks before it writes; a refused change
  leaves the data untouched and returns an error code the client puts into
  words.
- **Repair on load** fixes broken saves without deleting anything owned:
  bad places go back to the bag, oversized stacks spill to overflow, items
  whose key left `Items` stay in the bag until a migration handles them.

For other services (all return `nil`/`false, "not loaded"` until the save is in):

```lua
services.Inventory.grant(player, "SilverOre", 5, "mining")  -- { placed, overflowed, ids }
services.Inventory.take(player, "SilverOre", 3, "craft")    -- bag only, never locked; all or nothing
services.Inventory.countOf(player, key)                     -- anywhere: bag, worn, Vault
services.Inventory.bagCount(player, key)                    -- what take can take
services.Inventory.roomFor(player, key)                     -- how many fit, none to overflow
services.Inventory.bag(player)                              -- { { serial, key, count, from } } copies
services.Inventory.bagRecord(player, serial)                -- { key, count }? one bag record
services.Inventory.giveable(player, serial)                 -- { serial, key, count, from }? one record bag() would list
services.Inventory.removeFromBag(player, serial, "sold")    -- whole bag record, gone for good
services.Inventory.worn(player, "Sidearm")                  -- item key or nil
services.Inventory.stats(player)                            -- { maxHealth, armor }
services.Inventory.detach(player, serial, "trade") / attach(player, record, "trade")
services.Inventory.receive(player, record, "trade")         -- into the bag, or overflow when full; serial kept
services.Inventory.roomForRecords(player)                   -- records receive can still take (bag plus overflow)
services.Inventory.onChanged(fn)
-- The Vault's Robux items, called by Services/Economy/Purchases:
services.Inventory.setVaultUnlocked(player, owned)          -- on join and on purchase
services.Inventory.vaultExpansionsLeft(player)              -- gate the product prompt
services.Inventory.expandVault(player)                      -- one receipt; "maxed" at five
```

**To the client** (T22, trimmed in T50): one whole snapshot, then a patch
of only what changed, at most one a frame, each numbered (`Sync`). A drop
that tops up a stack sends just that stack's new count; a new stack sends
its record and the bag's new end; a gear swap sends the one bag place that
changed. A patch that doesn't follow the last message, or doesn't fit the
device's copy (a count for a record it lacks), makes the client ask once
with the `resync` request for a whole snapshot; a whole snapshot is
always taken (one remote's events arrive in order). Bytes on the wire for a
bag of 25 to 30 records (`InventorySync_Test` prints them):

| Change | Whole bag | Before T50 | Now |
| --- | --- | --- | --- |
| Drop: a stack topped up | 3,449 | 95 | 70 |
| Drop: a new stack | 3,551 | 146 | 146 |
| Boss drop: three items | 3,655 | 284 | 234 |
| Gear swap | 3,655 | 1,080 | 171 |
| Drop: bag full, into overflow | 3,861 | 37 | 37 |

Left as is: serials go out whole (32 characters). Short ids on the wire
would save about 45 bytes a drop, but vendors' sell lists and trades name
items by serial, so the client would hold two kinds of id.

On the character, through `Progression/PlayerBody` (see Body stats in
[skill-trees](skill-trees.md)): gear `maxHealth` goes into `Humanoid.MaxHealth`
with the level and Body ranks (health keeps its share when gear changes, so
swapping can't heal) and the `Armor` attribute = gear armor. Inventory sets the
Player attributes `Sidearm`, `LongGun`, `Blade`
and `Throwable` = the worn item's gun or item key.

New players get every `starter` item once, worn if its slot is free (today:
Peacekeeper, Drifter's Hat, Work Shirt, Denim Trousers, Riding Boots).

**Testing.** `InventorySync_Test` (Lune or Studio) plays join, rejoin,
drops, overflow, gear, the Vault and a lost message, plus 1,800 random
changes, and checks the client's copy equals the server's after each. In
Studio's Play, press Tab. In Studio only, **TEST ITEMS**
grants a few placeholder items. The Trail Duster and Lucky Horseshoe need
levels 5 and 10, so set the Player's `Level` attribute to try them. Model
and lock tests: once Rojo is restarted, `ServerStorage.UnitTest` holds them.
In Play (Server): `require(game.ServerStorage.UnitTest.RunUnitTest)()`.
38 cases pass (run 2026-12-01 in Edit through a loader).

**Checklist** (`[x]` built since, `[ ]` not built yet):

- [x] DamageChain armor step reading the `Armor` attribute (see
      [Armor and status effects](armor-and-status.md))
- [x] WeaponService firing the worn Sidearm and LongGun (T15, see [Shots and hits](shots-and-hits.md))
- [x] Gear and looks shown on the avatar: hats and boots (see [Worn gear](worn-gear.md))
- [ ] Looks for tops and pants (Work Shirt, Denim Trousers, Trail Duster)
- [x] Trades through `detach`/`receive` (T51, see [Trading](trading.md))
- [ ] Auctions through `detach`/`attach`
- [x] Trades written where they outlive the server (`Cloud/TradeStore`, T51)
- [ ] Every other change of owner written there too
- [x] Bags on sale at the General Store
- [ ] Bags as Leatherworking recipes (needs a crafting runtime)
- [x] The passes and receipts service calls `setVaultUnlocked` and `expandVault`
      (see [Robux passes and products](robux.md); ids in `Tables/Purchases` once created)
- [ ] Vault buttons on the inventory page
- [ ] How players get gloves (a vendor row, a drop or a recipe)
- [ ] 3D item previews on the card and tiles
