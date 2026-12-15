# Dialogue

Talking with the townsfolk. E on a townsperson with a talk swings the camera
in. Each line types into a glass bubble along the bottom of the screen, and
NEXT goes on. Some lines ask the player's opinion (2 to 4 answers), and an
offer shows a quest card with ACCEPT and REJECT. This is the approved talk
screen (user, 2026-12-14): the "NPC dialogue" design canvas,
artifact APB8vw9x97DWkdnWk3BSA7, boards Main (PC), Phone and Flow.

| Part | Where | What |
| --- | --- | --- |
| Lines | `Shared/Tables/Dialogues` | the talks, keyed by the townsperson's `Tables.Townsfolk` looks key (as quest givers are) |
| Rules | `Shared/Dialogue` | where a talk opens, the marker over a head, the server's checks, the data checks; `Typing` (child) times each letter |
| Standing still | `Shared/Movement/Talk` | the "Talking" attribute stops the legs inside the movement simulation |
| Server | `Server/Services/Npc/Dialogue` | the Talk prompts, opening a talk, the quest actions, the TalkMarks hud bit |
| Quests | `Server/Services/Quests/Quests` | `status`, `card`, `claim` (error `NO_ROOM` when the reward won't fit) |
| Screen | `Client/Controllers/DialogueController` | the camera, the talk screen, the keys, the Talk pill and the markers |
| Prompts | `Shared/Tables/PromptKeys`, `Client/Ui/PromptGate` | E for every world prompt; prompts go off while the menu or a talk owns E |
| Test | `Dialogue_Test` | the rules, and every talk in the table checked |

## A talk

```lua
sheriff = {
	speaker = "Sheriff Hale", role = "DUSTWATER JAIL", -- the name plate
	opens = { -- the first that fits this player wins
		{ quest = "SundownGang", offer = "hello", back = "back", taken = "again", ready = "report", done = "after" },
	},
	idle = "after", -- when none of `opens` fits
	nodes = {
		hello = line("Hold it, stranger...", "ask"), -- NEXT goes to "ask"; no go: GOODBYE
		ask = choice("What do you make of our town?", { answer("Quiet place. I like it.", "quiet"), ... }),
		offer = offer("SundownGang", "You look like you can handle a pistol.", "thanks", "later"),
		paid = turnIn("SundownGang", "Here's your pay.", nil, "full"), -- "full": the reward won't fit
		...
	},
},
```

- `back` is the offer again after a REJECT, which the server remembers until
  the player leaves the server.
- `done` counts the last finished run of a repeating quest.
- Text has no dashes (the house rule for UI text).
- `Dialogue.check` (run by `Dialogue_Test`) fails on any of these:
  - an unknown node, quest or townsperson
  - a quest the townsperson doesn't give or take in
  - a choice without 2 to 4 answers
  - an offer without accept and reject, or a hand-in without `full`
  - text that is missing, too long or has a dash
  - a node nothing leads to, or NEXT going round in a circle

## The flow

1. The server gives every townsperson with a talk (outside the gallery) a
   Talk prompt on its root: Style Custom, so the device draws it as a glass
   pill, placed exactly where Roblox draws its own prompt (centred on the
   root, moved by UIOffset, over the world; user 2026-12-14: "replace it
   1:1").
2. Pressing it opens the Dialogue screen (`Shared/Screens/Town`) at the node
   the player's quests choose (`Dialogue.opening`), with the quest cards the
   talk needs. The server sets "Talking" on the character, so the player
   stands still.
3. The device walks the nodes itself and asks the server only for the quest
   actions, as UiIntents. Each is checked against the open talk and its
   reach:
   - `Dialogue.Accept { quest }` takes a quest the talk offers.
   - `Dialogue.Reject { quest }` remembers the no.
   - `Dialogue.HandIn { quest }` hands one in. `NO_ROOM` sends the device on
     to the node's `full` line.
   - `Dialogue.Leave` ends the talk.
4. A talk also ends when the player steps out of reach, takes a hit, gets a
   new character or leaves. On the device it ends on GOODBYE, the X, gamepad
   B or Roblox's menu (Escape).

Story quests skip the quest log's cap, so a talk can always give the story's
next quest. The SundownGang quest is the first: the Sheriff gives it and
takes it in. Pip, the newsboy at Station Square, sends new players to the
Sheriff.

## The markers

A gold diamond floats over a townsperson with a quest for the player: `!`
for one to offer, `?` for one to hand in (`Dialogue.mark`). It is per player:
the server's TalkMarks hud bit, sent after the player's quests change, and
only when it did. It stays over the head while the Talk pill shows. Both
hide while a talk is up. The talk camera's shot (`Shot`) is the canvas's,
grown by `NpcBody.SCALE` with the body.

## The talk screen

`DialogueController` and its parts:

| Module | What |
| --- | --- |
| `Layout` | the canvas's boxes (PC 1920x1080, phones 844x390), text sizes, timings and plate looks |
| `Shot` | the camera: swings round the townsperson to a shot past the player's side, then back to where it was; the townsperson turns to face the player on this device |
| `PlayerHiding` | every player's character, yours too, hidden on this device while the camera is on the townsperson |
| `Screen` | the talk screen's ScreenGui: a night shade from the bottom edge, darkened lower corners, a catcher (a click goes on), the leave X |
| `Bubble` | the line's bubble, the name plate over its corner, NEXT (GOODBYE on the last line) |
| `Answers` | 2 to 4 answers under YOUR ANSWER |
| `Card` | the quest card, the ACCEPTED stamp and the QUEST ACCEPTED banner |
| `Counter` | a shop counter's list, picked item and button (below) |
| `Bought` | the YOU BOUGHT card after a purchase |
| `Prompt` | the Talk pill (where Roblox's own prompt goes) and the `!` / `?` markers |
| `Input` | the talk's keys, in an InputContext that sinks the game's keys |
| `Fade`, `Fit`, `KeyCap` | a piece that fades as a whole; a plate sized to its content; a button's key cap |

- **Keys:**
  - Advance is E, Space, Enter or gamepad A.
  - Leave is gamepad B, the dodge's button in play, which the talk's
    InputContext sinks. Escape opens Roblox's menu, which ends a talk.
  - The number keys pick an answer or a card button. A gamepad moves a
    highlight with the arrows or d-pad, and A picks it.
  - The walking keys stay free: one let go while sunk could stay held.
    Talk stops the legs instead.
- **Prompts and HUD:** while a talk is up, the world's prompts are off
  (`PromptGate`), the HUD hides (`Hud.hide`) and so do the touch controls.
- **Players:** once the camera is halfway into its swing, every player's
  character hides on this device, yours too, so nobody stands in the shot
  (user, 2026-12-14). They show again as the camera passes halfway back.
  - `PlayerHiding` stops drawing their parts, faces, worn and held things
    and effects (`LocalTransparencyModifier`), turns their shadows off and
    hides Roblox's name and health over their heads.
  - A character that spawns meanwhile hides as it comes; a piece taken off
    shows at once. Values something else wrote meanwhile are left alone.
  - A sample from the dev list has no shot, so nobody hides. A rider's
    horse is its own model and stays.
- **Text sizes:** written as the canvas's CSS px. `Layout` turns them into
  Roblox TextSize, which is a font's whole line height, so it is bigger:
  - Words by 1.31. The canvas draws them in Inter, the game in Builder Sans
    like every other screen (user, 2026-12-14), sized so its capitals are as
    tall: Inter's are 0.73 of a CSS px, Builder Sans's 0.556 of a TextSize
    (its font file: 0.70 of a 1.26 line).
  - Headings by 1.11. The canvas's headings are Cinzel, which Roblox lacks,
    so Libre Baskerville Bold (`Core.F.heading`) stands in, sized so its
    capitals are as tall.
  - These were measured in Studio against Chrome (2026-12-14). TextSize
    stops at 100, and so does the size TextService measures at.
- **Letter spacing:** `Layout.wordsTracking` and `Layout.headingTracking`
  turn the canvas's CSS letter-spacing into Glass tracking. Builder Sans is
  spaced with Glass's old guess, as on every screen (see [ui](ui.md)). A
  heading also names its letters, as the stand-in needs opposite fixes:
  - `"capitals"` (NEXT, ACCEPT, YOUR ANSWER) take spacing off, as Libre's
    capitals run a few % wider than Cinzel's. Short words heavy in T and E
    (NEXT, TALK) still run 6 to 10% wide.
  - `"smallCaps"` (names drawn with `caps`, such as Sheriff Hale) add it,
    as Glass's small capitals (capitals at 0.8) run about a tenth narrower
    than Cinzel's lowercase.
- **Line height:** wrapping words take the canvas's line-height through
  `Layout.lineHeight`. CSS puts half of each line's leading above it and
  half below, while Roblox starts the first line at the top, so it pads
  half the leading at each end.
- **Fonts:** Builder Sans SemiBold and Libre Baskerville download on first
  use. The controller fetches the talk's fonts at start, so the first talk
  doesn't show the fallback font.

## Shop counters

A counter is a talk with its keeper (option B, user 2026-12-14; canvas
`tools/vfx/out/shop-mock/screen_talkshop.py`). The controller claims the
Shop screen too: the keeper's Shop prompt opens it through `Npc/Dialogue`
and `Vendors.open`, with the same camera, player hiding, name plate and
bubble.

- **The list** (where answers go): BUY and SELL tabs (and MAKE where the
  keeper crafts; the counter opens on it then), the bag (used / room)
  and purse chips, and a scroll list of rows: picture on its rarity, name,
  a note (`Level 20` with a lock, `Own 1`, `x2`, the kind) and the price
  (red when short; `Not here` for what this counter doesn't buy). Rows are
  92 px tall on PC, 52 on phones (user, 2026-12-14). On phones the bag chip
  hides while MAKE shows: three 58 px tabs and both chips don't fit the
  list's width.
- **The pick:** its render on the bubble's left, its name, rarity and kind
  over the keeper's line, a row of facts under it, and one button: BUY $40
  or SELL $30 in gold, or why not (REACH LEVEL 20, $150 SHORT, BAG FULL,
  NOT BOUGHT HERE). The keeper's line is the row's `pitch` or says the
  same in words. A Rare or better sale asks once more (YES, SELL, ember).
- **Making:** a recipe's row note says `2/4 Wolf Pelt` (red) until it has
  everything, then `Ready to make` (green). Its facts are each material's
  picture and have / need (names dropped from three materials up) and the
  fee; the button is MAKE $15, or REACH LEVEL 20, NEED MATERIALS (the
  keeper says which), $X SHORT or BAG FULL.
- **After a buy** the YOU BOUGHT card (YOU MADE after a craft) shows the render big and centred with
  HOLD IT or WEAR IT (equips the bag record of that item) and KEEP SHOPPING.
  The server's refusals come back as the keeper's words.
- **Keys:** the arrows move down the list, 1, 2 and 3 pick BUY, SELL or MAKE, the
  advance key finishes the line and then presses the button, gamepad B
  closes the card first and then leaves.

## Ticket windows

The same counter talk opens on a ticket clerk (counter kind TICKETS, the
Train screen, `Tickets`): a DEPARTURES tab and purse chip, one row a
departure (where to, `Leaves in m:ss`, the ticket fare), and for the pick
the route drawn as a line, the leaving and ride times and two buttons:
RIDE (gold) and SKIP TRIP. Short of money they read `$X SHORT`. Paying
ends the talk and the trip begins (see [Railway](railway.md)).

## Adding a talk

1. Give the townsperson a looks key in `Tables/Townsfolk` and a spot.
2. Add the talk to `Tables/Dialogues` under that key. A quest it offers or
   takes in names the townsperson as its `giver` or `turnIn`
   (`Tables/Quests`).
3. Run `Dialogue_Test` and `Quests_Test`.
