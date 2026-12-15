# UI

The UI kit is `Client/Ui` (not a controller; the Loader skips it):

| Module | What it is |
| --- | --- |
| `Tokens` | every colour, font, size and timing (the design doc's page 9 palette) |
| `Glass` | the glass look: `Core` (colours, fonts, timings and the small parts: plate, keyBadge, button, icon, sprite, text, rule, fader), `Pools` (the soft light in a plate's corners), `Bars` (`tube`, `sweep`), `Window` (the menu shell's window), `Close` (its close button, for any glass window with an X), `Pane` (that window's glass at any size: popups too), `Tile` (an item on glass in its rarity: the bag's cells, popups), `Moments` (`bossBar`, and `titleCard` for a boss's name), `MenuButton` (the HUD's glass button into a hub tab, its key in a cap below), `Buttons` (the talk screen's gold, glass, ember and off button faces: the talk, the shop counter, the trade window) |
| `GlassArt` | the glass pictures' asset ids (written by `tools/ui/draw_glass.py`) |
| `ItemArt` | each item's render (its real model) by Tables/Items key (written by `tools/items/item_art.py`) |
| `ItemIcons` | the line icon for an item with no render yet, and for an empty slot |
| `HudLayout` | where every HUD piece sits on PC and phones; `screen()` and `group()` |
| `Keys` | the key caps of the input actions, for the HUD and the talk screen |
| `PromptGate` | the world's prompts off while the menu or a talk owns their key, E |
| `Skin` | how each paper part looks: one row per part, **drawn** in code or an uploaded **image** |
| `Face` | paints one Skin row into a frame; `face:set("lit")` swaps to a state |
| `Icons` | icons by name (drawn shapes, images, or a Brand's initials) |
| `Surfaces` | the paper parts: `slot`, `bar`, `panel`, `button`, `touchButton`, `titleCard` |
| `Gallery` | one of every paper part on one screen, to review that look |

Two looks live side by side. The **glass** look (`Glass`) draws what is on
screen while playing: the menu shell, the HUD, the popups over it and boss
bars. The **paper** look (`Surfaces`, `Skin`, `Face`) still draws the
placeholder screens and popups until each gets its real look.

Touch devices play in landscape only, either side up (`ScreenOrientation`
in `default.project.json` and `Main.client.luau`). Design and check phone
layouts in landscape.

## The glass look

Style A of the menu shell canvas (user's pick, 2026-12-13), also used for
the HUD canvas. `tools/ui/draw_glass.py draw` draws every picture into
`art/ui/glass/`, white on transparent so code tints it:

- `plate` and `window` 9-slice families (fill, rim, glow), drawn at 2x
  (`SliceScale` 0.5). Their big top-left and bottom-right corners differ
  from the other two, which `UICorner` can't draw.
- the items sheet: the inventory page's item and control icons
  (`ITEM_ICONS`), apart because the atlas is full. Its `GlassArt.icons`
  entries carry `sheet = "items"`; `Core.setIcon` reads either. The Map
  page's icons are a third sheet, `mapicons` (`MAP_ICONS`), and the popups'
  a fourth, `notices` (`NOTICE_ICONS`), the same way.
- the floor sheet: an item stage's floor in the popups, a ring and its shade.
- one atlas: the line icons (rendered from the canvas's SVG paths by
  headless Chrome or Edge), the needle star, twinkle and cross sprites, a
  round glow, a vignette, the window's corner folds and an ink wash.
  Texture filtering reads past a region's edge, so `draw` refuses an atlas
  where another picture sits within 4 px of one (it showed as faint lines
  under the phone pad's round glows).

After uploading the PNGs, put their ids in `art/ui/glass/uploaded.json` and
run `draw_glass.py luau` to rewrite `GlassArt`. Icons go by atlas name
(`revolver`, `dash`, `quests`...); an unknown name is an error, not a blank.

Item renders are the game's real models: `tools/items/render_items.py` draws
each in Blender (guns from `tools/guns`, the hat from `art/gear/Gear.glb`, the
ores and the shard built there) and `tools/items/item_art.py cut` trims them
into `art/items/` with a soft shadow drawn in (Roblox can't blur an image).
After uploading, put their ids in `art/items/uploaded.json` and run
`item_art.py luau` to rewrite `ItemArt`. An item with no render shows its line
icon (`ItemIcons`).

`Core.plate` gives `{ root, look, setLook, ring }`. `setLook` takes a named
look (`idle`, `hover`, `selected`, `cast`, `warn`) or a `LookSpec` from
`Core.lookFrom(base, changes)`, a named look with some colours changed. A
look holds up to two pools of light in the glass (`Core.POOL.tone`,
`toneLow`, `gold`, or `Glass.Pools.radial` with the canvas's numbers), laid
out again whenever the plate's size changes.

Fonts (`Core.F`):
- `display` is Roman Antique, the shell's headings. It stands in for the
  canvases' Cinzel, which Roblox lacks.
- `body`, `semibold` and `bold` are Builder Sans, every screen's words, the
  talk screen's too (user, 2026-12-14: its lines and answers must match the
  rest of the UI). The canvases draw them in Inter.
- The talk screen's headings are `heading` (Libre Baskerville Bold), as are
  the station screens'. It is nearer to Cinzel in weight and width than
  Roman Antique (see [dialogue](dialogue.md) for the sizes).

`Core.text`'s `tracking` is CSS letter-spacing (em). `Core.styled` draws it
as rich-text spaces between the letters, sized from the font's own space
width, measured with TextService (`SPACE_EM`: Libre Baskerville Bold). Roman Antique and Builder Sans still use an old guess of
0.27 em, while they measure 0.19 to 0.21. So the shell's tracking comes out
22 to 29% short of its canvases. Its approved pages were tuned with the
guess, so changing it is waiting on a decision.

`HudLayout` holds both HUD canvases' positions in design pixels: PC at
1920x1080, phones at 844x390. `HudLayout.current()` picks one once, from
`UserInputService.PreferredInput` as the session starts (touch: phone; a
gamepad uses the PC layout). A later change of input swaps the key caps
only, so a phone that picks up a gamepad keeps its pad. Every ScreenGui that shows HUD-like pieces is made with
`HudLayout.screen(name, displayOrder)` (the whole screen, Roblox's top bar
included), so the HUD, the popups and boss bars line up.
`HudLayout.group(parent, anchor)` is a design-size frame pinned to a screen
corner and scaled to the screen.

## The HUD

The `Hud` controller, as on the HUD canvas and the "HUD, the remaining
pieces" canvas (https://claude.ai/artifact/1fpLzKq5qv9APKfwBYfNvh, user's
yes 2026-12-14; the horse's pieces wait). Two changes from the canvases,
both the user's (2026-12-14): PC's minimap moved to the top right with only
the tracked quest under it, so PC has no money plate or menu buttons (keys
open the tabs, money gains join the pick-ups, and tucked invites wait in a
bag left of the minimap); and the minimap is round (its map sits in a
CanvasGroup, as only that clips to a UICorner's circle).

| Where | What | Module |
| --- | --- | --- |
| bottom left (top left on phones) | level badge (or the trade being worked), health, stamina (a horseshoe while riding), the XP line, status effects and boosts (XP Tonic, the pass) above it, each ringed by its time left | `Vitals` |
| bottom middle | the hotbar: items, a starred divider, moves; a slot can wear a cover (the Brand at high noon) | `Hotbar` |
| bottom right | the magazine of the gun in hand; a click reloads | `Ammo` (the pad's Load button on phones) |
| top middle | the compass with the quest pin, the zone chip with the clock at its end, the zone banner, a live event's chip under them (a tap asks for a waypoint) | `Compass` |
| top right | PC: the round minimap (the Map's picture centred on you, marks, mates, the quest's mark held at the rim; a click opens the Map) over the tracked quest. Phones: money, the menu buttons and the tracked quest. A run's objective takes the quest's place (title, time left over a gold line, its steps) | `Minimap`, `Corner`, `Objective` |
| top left | the posse (rows on PC, round heads on phones) | `Posse` |
| phones | round touch buttons by the jump button, shown whatever the input; in town, 5 s out of a fight, the fight buttons step aside and TALK takes Fire's place while a prompt shows | `Pad`, `TownPad` |
| middle | the tool wheel (hold the Tool input) and the spyglass's view: the world dark round the glass, its rim, what it rests on, Mark and Put away (MARK and CLOSE on phones); only the vitals stay up | `ToolWheel`, `Spyglass` (driven by ToolController) |

Key caps are the input actions' own keys (`Ui/Keys`): keyboard keys, gamepad
buttons when a gamepad is the preferred input, none on touch. While the
menu shell is open everything but the hotbar steps aside, and
`Hud.hide(reason, hidden)` hides the whole HUD while any reason holds it (a
talk). Hud also turns off Roblox's own health bar and player list (the list
opened over the minimap on PC, and on Tab, the hub's key).

Health, stamina, the dash and the magazine are read from the character
every frame, and the clock from `DayClock` (words in `Shared/Util/ClockWords`).
Everything else is the server's hud bits (`Shared/Screens/Hud`: Level,
Working, StatusEffects, Boosts, Money, Compass, ZoneStatus, EventBanner,
TrackedQuest, Objective, Minimap, PosseBar, Spyglass, TownPad), claimed from
ScreenController, so `UiBridge.set(player, id, data)` lands in the HUD; each
bit's doc and sample there give its data's shape. Clock and ToolWheel are
claimed with nothing to draw (the client's own), StarChart is Notices'.
In Studio the dev list (F6) shows a bit's sample. No backend sends the new
bits yet, and the Mark, waypoint and Map intents get UiBridge's "no backend
yet".

The tool wheel and the spyglass are ToolController's to drive:
`Hud.toolWheel()` (`open(entries, pointed)`, `update()`, `close() -> key?`;
pointed by the mouse, the right stick or the finger, past the hub's edge)
and `Hud.setLens(share)` as the glass comes to the eye (0 to 1), with
`Hud.spyglass().onClose(fn)` for the phone's CLOSE. `Kit.flow` is the
plate that fits a row of words (the event chip, key hints, the spyglass's
reading); it takes its row's width, as AutomaticSize would count the plate's
shadow and grow without end.

Other controllers add their own hotbar slot from `start()` and drive it:

```lua
local slot = controllers.Hud.slot("Brand", { name = "Brand", order = 5, side = "moves", tint = "steel", action = "Brand" })
slot.setCooldown(left, total); slot.setLit(true); slot.setIcon("dash"); slot.setRarity("Epic"); slot.setCover(true)
```

- `side` is `"items"` (left of the divider) or `"moves"`; `order` sorts
  within a side. Taken: items 1 the pistols and 2 the long gun
  (LoadoutController), 3 and 4 kept for the blade and the throwable, 7 the
  tool (ToolController); moves 5 the Brand (BrandController), 6 Dodge (Hud; named and drawn as the player's pick, Dash or Roll).
- `action` names an input action: its keys show on the cap, and a click or
  tap on the slot is that input (its Touch binding).
- On phones a move whose action has a pad spot (`HudLayout.PHONE.pad`) is a
  round pad button instead, driven the same way.

`controllers.Hud.padButton(action, { icon?, label?, fire?, tint?, binding? })`
makes a phone pad button (nil on PC). MovementController makes Crouch
and Sprint, plus Fire, Aim and Burst shown while a gun is out.

## The menu shell

ScreenController draws the Satchel hub as the glass menu shell
(`ScreenController/Shell`):

- Tab, the gamepad's View button or the HUD's menu buttons (phones; PC has
  none) open it; B, K, J and M go straight to Inventory, Skills, Quests and
  Map (B is the user's, 2026-12-14; Roblox's own backpack is off); Q and E
  (LB and RB, the arrow keys) move along the tabs. Each menu button's cap is
  its tab's key; the Inventory button's gamepad cap is View.
- The close button, the gamepad's B or opening Roblox's menu close it.
- The Inventory tab is InventoryController's page, the Map tab MapController's
  ([places](places.md)), the Quests tab QuestController's ([quests](quests.md))
  and the Skills tab SkillsController's ([skill trees](skill-trees.md)); every
  other tab draws its placeholder in the glass look.
- While it is open, a sinking InputContext takes the game's keys (so Q and E
  change tabs instead of casting), the world's prompts, also on E, are off
  (`PromptGate`), a full-screen catcher under the window
  takes stray clicks and frees the mouse, and the camera gets a BlurEffect
  (Lighting is never touched).

The talk screen (`DialogueController`, [dialogue](dialogue.md)) is built
from the same glass parts, and so are the shop counters, which are talks
with their keepers (the Shop screen, option B, 2026-12-14).

`ScreenController.keysFor(tab?)` gives the keys for the HUD's caps;
`isMenuOpen()` and `onMenu(fn)` let the HUD step aside. The popups over the
HUD are the Notices controller's (below). Boss bars are
`Ui.Glass.bossBar(gui, { title })` in a `HudLayout.screen` gui
(ArmadilloRenderer, SnakeBossRenderer, JudgeRenderer), with
`Ui.Glass.titleCard` for the boss's name as it appears; on phones the
compass makes room for one, and while one shows the popups treat it as a
fight.

## Popups over the HUD

The `Notices` controller draws the small popups as on the "Popups, restyled
from the shell" canvas (user's yes, 2026-12-14). They are built from the menu
shell's parts (`Glass.Pane`, `Glass.Tile`, `Core.button`), with no stars,
glows or ink, and an item shows as its render, big and in the middle.

| Popup | What | Module |
| --- | --- | --- |
| pick-ups | what came into the bag, a row each; the same item again adds to its row; what the bag had no room for is a red "Bag full" row with the item's render dulled ("3 Gold Ore wait for room", shrunk to fit) | `Feed` |
| gains | "+380 XP" by the XP line; money joins the pick-ups (chips under the money plate, `notices.purse`, need room neither layout has now); close ones add up | `Gains` |
| toasts | short notes, two at a time; the same words again count up (x2) | `Toasts` |
| moments | level up, a skill up, a quest done, a place found, a new find: one at a time, as one glass line instead in a fight or with the HUD quiet, sized to its measured words (a long title shrinks, then cuts) | `Moments` |
| cards | invites that wait (one left alone tucks into the Inventory button on phones, or on PC into a bag left of the minimap, there while any wait) and world events, Star Chart pings too (the hud bit StarChart: the event card with STAR CHART its kicker, once per ping) | `Cards` |
| the sell window | the one popup that stops play: the item on its stage, its facts, Sell and Keep | `Window` |

When each shows is `Shared/Notices/Queue` (pure rules on a clock the client
passes in, tested by `Notices_Test`); what they say is `Shared/Notices/Words`
(`NoticeWords_Test`), with timings in `Times` and easing in `Motion`. Where
each sits is the `notices` block of `HudLayout.PC` and `HudLayout.PHONE`. The
views are drawn from the queue every frame while something moves, and nothing
runs while nothing does.

Phones have little room. The pick-ups and an invite sit under the XP gain,
over the thumbstick. The big moments share the level-up window's span:
between the pick-ups and the quest tracker, under the zone chip, above the
hotbar. They cover only the thumb pad's inner buttons, and in a fight a moment
is the glass line. While a big moment shows it holds the toast lane: a toast
waits for it, and one already showing waits under it and shows the rest after.

A backend sends them through UiBridge:

```lua
UiBridge.toast(player, "Bounty paid", "good")               -- tone "good" | "gift" | "bad", or nil for plain
UiBridge.moment(player, Words.levelUp(13, reward))          -- or skillUp, questDone, discovered, renown, newFind
UiBridge.gain(player, "xp", 380)                             -- "xp" | "dollars" | "eagles"
UiBridge.pickup(player, "CopperOre", 3, result.overflowed)  -- after Inventory.grant, for what came from the world
UiBridge.event(player, event)                                -- a world event's card (Words.Event)
```

A moment or an event the client couldn't draw fails in UiBridge
(`Words.check`, `Words.checkEvent`), not on the screen. Who sends what:

- Experience: every XP grant's chip, and the level up and Renown moments.
- Wallet: a chip for money earned, in either currency (not a refund:
  `Flows.isEarned`).
- Loot and Mining: pick-ups. Skills: a trade's skill up. Quests: "Quest
  complete" with what it paid. Discovery: a place found. TesterCommands:
  /max's banner.
- Nothing sends a world event or a new find (`Words.newFind`) yet.

On the client, `ScreenController.toast(text, tone?, icon?)` shows a note, the
invite popups (`Words.ASKS`) and SellConfirm are claimed popups, and
`Notices.setHudLevel("full" | "quiet" | "off")` waits for the Settings page.
Y and N answer the invite showing or the sell window (the gamepad's A and B
too while the window is open), M marks a world event on the map, and Tab, B,
the View button, the Inventory button or the bag give tucked invites back
(the bag's cap shows B, or View on a gamepad). F6 lists
samples of each, a burst of everything at once and a fight toggle.

## Paper parts

Screens built on the paper look only call `Surfaces`; only `Surfaces` and
`Face` read the `Skin`. To put art in place of a drawn part (a Higgsfield
frame, say), upload the PNG and change that part's row, e.g.

```lua
panel = { image = "rbxassetid://123", slice = Rect.new(24, 24, 104, 104), sliceScale = 0.5 },
```

Nothing else changes. Draw images white where a state should tint them, at
2x the size they show at (`sliceScale = 0.5`). Icons swap the same way in
`Skin.icons` (a Brand's icon is keyed by its name). `art/ui/` holds the
review screenshots, including a test with two rows swapped to images.

## Placeholder screens (build the backends first)

Every UI surface the design document names has a plain stand-in screen, so a
backend can be built and tried before the real UI is drawn (user,
2026-12-03: "dont try to make it look good ... add them so i can build the
backends"). The look is throwaway; the wiring is what stays.

- `Shared/Screens` lists all 102 surfaces as data, one file per part:
  - `Hud`: 19 bits around the edges.
  - `Satchel`: 8 tabs (the Store's spec is kept off the menu with `inMenu = false`, so nothing opens it yet). Inventory is InventoryController's page ([inventory](inventory.md#the-page)).
  - `Town`: 43 screens opened from the world.
  - `Popups`: 14.
  - `Moments`: 10 moments, each sample a Words moment that Notices shows.
  - `World`: 8 labels over heads.

  Each entry is a Spec. It holds what the surface shows (`blocks`), what its buttons ask for (`actions`, each an
  **intent** such as `Gunsmith.Buy` with typed args), how it opens, the design
  doc page, and `sample` data. The sample is shown until a backend sends real data,
  and it is also the shape that data must have.
- `ScreenController` (client) draws any Spec. It owns the Satchel hub (the
  menu shell above). Rules from p9:
  - One screen at a time; popups sit above screens.
  - HUD bits show once the server sends their data. In Studio every bit starts
    with its sample, titled "(sample)", so they show before their backends exist.
  - The popups over the HUD are Notices' (above).
- `UiBridge` (server, `Services/Core`) is the one door: every button arrives
  as `UiIntents (requestId, intent, payload)`, is checked against the Spec by
  `Screens.clean` (declared args only, each of its type), and goes to the
  handler a backend registered. The answer comes back on `UiPush`.

A backend needs nothing else:

```lua
-- in a service's init or start
UiBridge.on("Gunsmith.Buy", function(player, payload) -- payload = { item = "..." }
	if not canAfford(player, payload.item) then
		return false, "Not enough money." -- shown under the buttons
	end
	...
	UiBridge.set(player, "Money", { dollars = 1100, eagles = 85 }) -- a HUD bit
	UiBridge.toast(player, "Bought a Peacekeeper", "good")
	return true
end)
UiBridge.open(player, "Gunsmith", data) -- e.g. from the counter's ProximityPrompt
UiBridge.moment(player, Words.levelUp(13, { points = 1, health = 2 })) -- a moment (Shared/Notices/Words)
```

- A button with no handler answers "No backend yet for X". In Studio the
  server output prints it too, so it doubles as the to-do list.
- Satchel tabs send `<Tab>.Open` when opened; answer with `UiBridge.set`.
- Popups carry a `token` so a "yes" can't be replayed for something else.
- World labels need no remote: tag a part or model `WorldLabel`, set its
  attribute `Label` (e.g. `"EnemyLabel"`) and one attribute per field.
- A button marked `Make.here` is handled on the client with
  `ScreenController.handle(intent, fn)`. Compass and tracked quest already
  open the Map and Quests tabs.

In Studio (or as the game's owner) **F6** lists every surface: a click
shows it with its sample data, and each placeholder's first line says how
it opens and which doc page asks for it. `dev/Tests/Cases/Screens_Test`
checks the list hangs together: every button's args can be filled, ids
are unique, and lists have rows.

Already built, so not placeholders:
- the HUD (Controllers/Hud) and the hud bits it claims, and the phone pad;
  of the hud bits only HorseBar is still a placeholder
- the crosshair, boss bars, damage numbers and enemy health bars
- the menu shell and its Inventory, Map, Quests and Skills pages
- the popups over the HUD (Notices), the invite popups and SellConfirm
- the trade stations' screens (StationScreens) and the job board
  (QuestController), both through `ScreenController.claimScreen`

To add a surface, add a Spec to the right part with `Make.screen{...}` (or
`hud`, `tab`, `popup`, `moment`, `world`) and run the test. A real
screen can later replace a placeholder and keep the same intents: a
controller calls `ScreenController.claimScreen(id, { root, show, hide })`
and draws it; `ScreenController.dismiss(id)` closes it as the X would. A
Satchel tab is claimed with `ScreenController.claimPage(id, { show, hide })`,
which returns a frame in the shell's content area to build into (1504x700
design px on PC, 720x240 on phones). A screen opened from a spot in the
world takes its scrim, gamepad B and walk-off close from `Ui/WorldModal`.
