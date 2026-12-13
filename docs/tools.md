# Tools

The 11 launch tools of design p5 as real items (T43, F44): bought at their
counters, worn in the Inventory's Tool slot, taken out and used from the
hotbar, checked by the server.

## Files

| Part | File |
| --- | --- |
| Items (name, level, stack) | `Shared/Tables/Items` (kind `Tool`, slot `Tool`) |
| What each does in the hands | `Shared/Tables/Tools` (same keys) |
| Rules both sides share | `Shared/Tools/Rules` (attributes, the hotbar press, healing, prop spots over time) |
| Where props sit on the body | `Shared/Util/PropSpot` (also LongGunProp and the review reel) |
| Shops | `Shared/Tables/Vendors` (GeneralStore, Doctor, StageOffice, Trapper, Saddler, FenceCamp) |
| Server | `Server/Services/World/Tools`; the pick check in `World/Mining` |
| Client | `Client/Controllers/ToolController` (hotbar slot, `Props`, clips, lantern light, spyglass lens); the bar in `MiningController` |
| Remote | `ToolRequest` (op: `hold`, `stow`, `use`) |
| Tests | `Tools_Test`, `InventoryModel_Test` (carried, useWorn), `AttributeBudget_Test` |

## The hands

The server writes two character attributes; every client draws from them.

| Attribute | Meaning |
| --- | --- |
| `Tool` | item key in the hands (nil: none) |
| `ToolAt` | server time it came out or its use began |

A tool comes out only while the player is up, not stunned, carries it (bag or
worn: `Inventory.carries`; never the Vault), is at the item's level, and has
neither gun out (`Armed`, `LongOut`). Drawing a gun puts it away; clients hide
it at once. It also goes away when it leaves the bag (sold, vaulted, traded).
The simulation never reads `Tool`.

## The hotbar

One slot (order 7, after DASH; key T, d-pad down, a tap on phones) stands for
the tool worn in the Tool slot, or the one in the hands if that is another (a
pick a vein took out of the bag). D-pad down is also the horses' Ride
prompt: while a prompt on that button shows, a gamepad press goes to the
prompt only, so mounting never drinks a tonic. A press (`Rules.press`):

| Worn | In the hands | Press |
| --- | --- | --- |
| a tool that is held | nothing | `hold`: take it out |
| the tonic | nothing | `use`: drink one |
| anything | a tool | `stow`: put it away |
| anything | mid-drink | nothing |

Buying a tool puts it in the bag; the player wears it from the Satchel (click
it), as with any gear. The tool wheel (design p5) will later pick among all
tools; until then the slot holds one.

## What each does now

| Tool | Shop, level | Use |
| --- | --- | --- |
| Pick | General Store, 3 | Ore veins take it out of the bag; a swing needs it in the hands |
| Field tonic | Doctor | Drunk from the slot: one used up at once, 40 health back over 4 s from the chug (0.78 s), more with the apothecary's Potent; a new one restarts the heal; never past MaxHealth |
| Lantern | General Store | A warm light in the hands; nearest 4/2/1 lit by quality tier |
| Spyglass | Stage office, 5 | Narrows the holder's view to 24 degrees (AimController takes `ToolController.lensZoom()` off the FOV) |
| Gold pan | General Store | Held; panning comes with F12 |
| Shovel | General Store | Held; treasure maps with F31 |
| Lockpicks | Fence camp, 8 | Held; holdups and heists with F47, F30 |
| Lasso | none (Act 1 quest), 8 | Held; the lasso and its quest come later |
| Camp kit | General Store, 6 | Held; T46 |
| Bear trap | Trapper, 10 | Held; T46 |
| Saddlebags | Saddler | Never held; horses read `Inventory.carries(player, "Saddlebags")` (F45) |

Props are the review reel's box shapes (`Tables/TestKit.props`): placeholders
until each tool's model is made (ART). No tool has its own hotbar icon yet;
the slot shows the item's initials.

## For a feature that uses a tool

- `Tools.takeOut(player, key)` puts it in the hands, or tells the player why
  not (gun out, none carried, level) and returns false. Call it from your
  prompt, as Mining does.
- `Tools.inHand(player)` is the key in the hands (nil while drinking). Check
  it on every use the client sends.
- `Tools.putAway(player)` empties the hands.
- `Rules.held(character)` reads the hands on either side (key, `ToolAt`).
- `Inventory.carries(player, key)` counts copies in the bag and worn, locked
  ones too.
- A use that spends the worn stack: `Inventory.useWorn(player, "Tool", why)`
  (refills the slot from the bag's next stack).

Locks guard against selling, trading, quests and crafting, not the player's
own use: a locked worn tonic can still be drunk.
