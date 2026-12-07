# UI

The UI kit is `Client/Ui` (not a controller; the Loader skips it):

| Module | What it is |
| --- | --- |
| `Tokens` | every colour, font, size and timing (the design doc's page 9 palette) |
| `Skin` | how each part looks: one row per part, **drawn** in code or an uploaded **image** |
| `Face` | paints one Skin row into a frame; `face:set("lit")` swaps to a state |
| `Icons` | icons by name (drawn shapes, images, or a Brand's initials) |
| `Surfaces` | `slot`, `bar`, `panel`, `button`, `touchButton`, `titleCard`: what screens use |
| `Gallery` | one of everything on one screen, to review the look |

Screens only call `Surfaces`; only `Surfaces` and `Face` read the `Skin`. To
put art in place of a drawn part (a Higgsfield frame, say), upload the PNG
and change that part's row, e.g.

```lua
panel = { image = "rbxassetid://123", slice = Rect.new(24, 24, 104, 104), sliceScale = 0.5 },
```

Nothing else changes. Draw images white where a state should tint them, at
2x the size they show at (`sliceScale = 0.5`). Icons swap the same way in
`Skin.icons` (a Brand's icon is keyed by its name). `art/ui/` holds the
review screenshots, including a test with two rows swapped to images.

Touch devices play in landscape only, either side up (`ScreenOrientation`
in `default.project.json` and `Main.client.luau`). Design and check phone
layouts in landscape.

The fight HUD is the `Hud` controller: the hotbar row along the bottom and
your health bar (top left on phones). Other controllers add their own slot
with `controllers.Hud.slot(id, { name, icon, key, order, action })` from
`start()` and drive it (`setLit`, `setCooldown`, `setName`, `setIcon`,
`setRarity`): PISTOLS (LoadoutController), the Brand (BrandController),
DASH (Hud itself). Phone buttons are `Surfaces.touchButton`
(MovementController).

## Placeholder screens (build the backends first)

Every UI surface the design document names has a plain stand-in screen, so a
backend can be built and tried before the real UI is drawn (user,
2026-12-03: "dont try to make it look good ... add them so i can build the
backends"). The look is throwaway; the wiring is what stays.

- `Shared/Screens` lists all 95 surfaces as data, one file per part:
  - `Hud`: 18 bits around the edges.
  - `Satchel`: 8 tabs. Inventory is the working InventoryController screen.
  - `Town`: 41 screens opened from the world.
  - `Popups`: 14.
  - `Moments`: 6 title cards.
  - `World`: 8 labels over heads.

  Each entry is a Spec. It holds what the surface shows (`blocks`), what its buttons ask for (`actions`, each an
  **intent** such as `Gunsmith.Buy` with typed args), how it opens, the design
  doc page, and `sample` data. The sample is shown until a backend sends real data,
  and it is also the shape that data must have.
- `ScreenController` (client) draws any Spec. It owns the Satchel hub (Tab,
  the gamepad's View button, a SATCHEL button on phones; K, J, M jump to
  Skills, Journal, Map). Rules from p9:
  - One screen at a time; popups sit above screens.
  - HUD bits show once the server sends their data. In Studio every bit starts
    with its sample, titled "(sample)", so they show before their backends exist.
  - Toasts show two at a time, and title cards queue.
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
UiBridge.moment(player, "LEVEL UP", "Level 13")
```

- A button with no handler answers "No backend yet for X". In Studio the
  server output prints it too, so it doubles as the to-do list.
- Satchel tabs send `<Tab>.Open` when opened; answer with `UiBridge.set`.
- Popups carry a `token` so a "yes" can't be replayed for something else.
- World labels need no remote: tag a part or model `WorldLabel`, set its
  attribute `Label` (e.g. `"EnemyLabel"`) and one attribute per field.
- A button marked `Make.here` is handled on the client with
  `ScreenController.handle(intent, fn)`. Compass and tracked quest already
  open the Map and Journal tabs.

In Studio (or as the game's owner) **F6** lists every surface: a click
shows it with its sample data, and each placeholder's first line says how
it opens and which doc page asks for it. `dev/Tests/Cases/Screens_Test`
checks the list hangs together: every button's args can be filled, ids
are unique, and lists have rows.

Already built, so not placeholders:
- health, the hotbar and the Brand button
- touch buttons, the crosshair, boss bars, damage numbers and enemy health bars
- the inventory screen
- the trade stations' screens (StationScreens, through `ScreenController.claimScreen`)

To add a surface, add a Spec to the right part with `Make.screen{...}` (or
`hud`, `tab`, `popup`, `moment`, `world`) and run the test. A real
screen can later replace a placeholder and keep the same intents: a
controller calls `ScreenController.claimScreen(id, { root, show, hide })`
and draws it; `ScreenController.dismiss(id)` closes it as the X would.
