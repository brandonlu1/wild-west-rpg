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
| Setting a tool down | `Shared/Tools/Placement` (the spot, reach, who stands on a trap) |
| Where props sit on the body | `Shared/Util/PropSpot` (also LongGunProp and the review reel) |
| Shops | `Shared/Tables/Vendors` (GeneralStore, Doctor, StageOffice, Trapper, Saddler, FenceCamp) |
| Server | `Server/Services/World/Tools`; `World/Camps`, `World/BearTraps`; the pick check in `World/Mining` |
| Client | `Client/Controllers/ToolController` (hotbar slot, the tool wheel, `Props`, clips, lantern light, spyglass lens); `PlacedToolPrompts`; the bar in `MiningController`; the wheel and the lens view are drawn by `Hud` (`ToolWheel`, `Spyglass`) |
| Remote | `ToolRequest` (op: `hold`, `stow`, `use`) |
| Tests | `Tools_Test`, `Placement_Test`, `InventoryModel_Test` (carried, useWorn), `AttributeBudget_Test` |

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
| the tonic, camp kit or bear trap | nothing | `use`: drink one, or set it down |
| anything | a tool | `stow`: put it away |
| anything | mid-use | nothing |

That is a tap. Holding the input a quarter second opens the tool wheel
(design p5): every tool in `Tables/Tools`' `wheel` order (its `icon` and
`blurb` on the hub), those not in the bag dimmed. Point with the mouse, the
right stick or the finger and let go: the pointed tool is worn first if it
isn't (InventoryController's `equip`), then what is in the hands is put
away and it is taken out, or used from the slot (the tonic, camp kit, bear
trap). The caret starts on the worn tool and keeps the last one pointed at
while the pointer is over the hub; a tool not owned picks nothing. Buying a
tool puts it in the bag; it can also be worn from the Satchel, as any gear.

The slot shows the tool's own icon. While the spyglass is at the eye the
HUD shows its view (`Hud.setLens`): only the vitals stay up, the Fire input
marks for the posse (the `Spyglass.Mark` intent, no backend yet) and the Tool
input, or the phone's CLOSE, puts it away.

## What each does now

| Tool | Shop, level | Use |
| --- | --- | --- |
| Pick | General Store, 3 | Ore veins take it out of the bag; a swing needs it in the hands ([mining](mining.md)) |
| Field tonic | Doctor | Drunk from the slot: one used up at once, 40 health back over 4 s from the chug (0.78 s), more with the apothecary's Potent; a new one restarts the heal; never past MaxHealth |
| Lantern | General Store | A warm light in the hands; nearest 4/2/1 lit by quality tier |
| Spyglass | Stage office, 5 | Narrows the holder's view to 24 degrees (AimController takes `ToolController.lensZoom()` off the FOV) |
| Gold pan | General Store | Held; panning comes with F12 |
| Shovel | General Store | Held; treasure maps with F31 |
| Lockpicks | Fence camp, 8 | Held; holdups and heists with F47, F30 |
| Lasso | none (Act 1 quest), 8 | Held; the lasso and its quest come later |
| Camp kit | General Store, 6 | Pitched from the slot: a camp to respawn at ([below](#camp-kit-and-bear-trap)) |
| Bear trap | Trapper, 10 | Set from the slot: holds a creature that steps in ([below](#camp-kit-and-bear-trap)) |
| Saddlebags | Saddler | Never held; horses read `Inventory.carries(player, "Saddlebags")` (F45) |

Props are the review reel's box shapes (`Tables/TestKit.props`): placeholders
until each tool's model is made (ART). No tool has its own hotbar icon yet;
the slot shows the item's initials.

## Camp kit and bear trap

One press sets either down where the player stands; neither is used up. The
clip plays, and at the moment it puts the first piece on the ground the server
places it, where the clip puts it (`Placement.pieces`). Moving more than
`Placement.REACH` (8 studs) away, drawing a gun, a stun or death before then
cancels. The player must stand on firm, fairly level ground (not in the air,
in water or in the saddle), with nothing solid between them and where the
pieces go.

**Camp** (`World/Camps`): a bedroll and a cook fire, one per player; pitching
again moves it.

- Only in the wilds under open sky: not inside Dustwater's footprint
  (`WorldMap.Dustwater`) and not under terrain (caves, the Judge's sealed hall).
- While it stands its owner respawns at it (`Movement.Warp`).
- Its owner packs it up with the bedroll's prompt. It also goes when they
  leave or the kit leaves their bag.
- The fire cooks nothing yet.

**Bear trap** (`World/BearTraps`): up to 3 set per player; a fourth takes up
the oldest. The first creature to step in springs it (numbers in
`Tables/Tools`):

| Creature's rank | Held (Stun) | Then slowed |
| --- | --- | --- |
| mob | 4 s | 3 s |
| elite | 2.5 s | 3 s |
| boss, mini-boss | not held | 4 s |

A creature too freshly stunned to be stunned again leaves the trap armed. A
sprung trap shows shut while it holds, then is gone. Its owner takes up an
armed one with its prompt; all go when they leave or the trap leaves their
bag. Players are never caught (PvP zones aren't built).

Placed things are the review reel's box shapes (ART). Their prompts (E, d-pad
right; hold) show only to their owner, and the server refuses anyone else.

A tool set down this way is `use = "place"` in `Tables/Tools`, with a service
that registers `Tools.onPlace(key, placer)` from its `init`. Tools calls the
placer's `clear` when its owner leaves or the tool leaves their bag.

## For a feature that uses a tool

- `Tools.takeOut(player, key)` puts it in the hands, or tells the player why
  not (gun out, none carried, level) and returns false. Call it from your
  prompt, as Mining does.
- `Tools.inHand(player)` is the key in the hands (nil during a use). Check
  it on every use the client sends.
- `Tools.putAway(player)` empties the hands.
- `Rules.held(character)` reads the hands on either side (key, `ToolAt`).
- `Inventory.carries(player, key)` counts copies in the bag and worn, locked
  ones too.
- A use that spends the worn stack: `Inventory.useWorn(player, "Tool", why)`
  (refills the slot from the bag's next stack).

Locks guard against selling, trading, quests and crafting, not the player's
own use: a locked worn tonic can still be drunk.
