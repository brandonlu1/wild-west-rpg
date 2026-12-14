# Analytics and live config

Built 2026-12-07 (T30, feature F69; code only, not played). Roblox's own
dashboards: Economy, Funnels and Custom events (Creator Dashboard >
Analytics), and Configs for live values.

| Piece | Where | What it does |
| --- | --- | --- |
| Metrics | `Server/Services/Core/Metrics` | the one caller of `AnalyticsService`: `economy`, `custom`, `serverCustom`, `onboardingStep` |
| Server samples | `Server/Services/Core/ServerHealth` (arithmetic in `ServerHealth/Samples`), `Shared/Net/WireSize` | frame time, active NPCs and bytes per player each minute; Net's estimate of the bytes it sends |
| Economy log | `Server/Services/Economy/EconomyLog`, `Shared/Economy/Flows` | every Wallet change becomes one economy event |
| Onboarding | `Server/Services/Progression/Onboarding`, `Shared/Progression/OnboardingSteps` | the onboarding funnel, each step once per player (save section `onboarding`) |
| Live config | `Server/Services/Core/LiveConfig`, `Shared/Tables/LiveSettings` | numbers and switches read from Roblox's live config, with safe defaults |

Tests: `dev/Tests/Cases/LiveOps_Test`, `dev/Tests/Cases/ServerHealth_Test`.

**Rules of the door (Metrics).** Studio never sends (Roblox drops it anyway);
set the Workspace attribute `AnalyticsEcho = true` to print each event instead.
The game's testers (`Shared/Util/Tester`: the owner in a live server) never
send: each player is asked once on join (a failed check counts as not a
tester), events wait for that answer, and it is kept to the end of the frame
they leave in. A bad event warns and is dropped, never thrown into gameplay. Roblox's
limits: 100 custom event names, 10 funnels, 20 transaction types and 100 item
skus per dashboard before the rest show as "Other".

**Dollars (currency `Dollars`).** Wallet is the only place dollars change, so
EconomyLog hears them all (`Wallet.onChanged`). Every reason is built by
`Flows` (`Flows.KILL`, `Flows.quest(id)`, `Flows.buy(what)`, ...), so writers and
the log agree. Each event carries the amount, the purse after it and the
player's level (CustomField01). Kill pay, the busiest, is added up per player
and sent once a minute, when they leave, at shutdown and before any other
event of theirs, so the balances stay in order (same totals, far fewer calls
against Roblox's limit of about 120 + 20 x players a minute):

| Wallet reason | Flow | Transaction type | Item sku |
| --- | --- | --- | --- |
| `kill` | Source | Gameplay | Kill |
| `quest:<id>` | Source | Quest | the quest id |
| `buy:<what>` | Sink | Shop | what was bought |
| `sell:<key>` | Source | Sell | the item sold (a Sell all pays a line per item, so ore shows by kind) |
| `refund` | Source | Shop | Refund |
| `levelup` | Source | Gameplay | LevelUp (Eagles) |
| `story:<fact>` | Source | Quest | the milestone fact (Eagles) |
| `earn:<source>` | Source | Gameplay | the earning source (Eagles) |
| `pack:<key>` | Source | IAP | the Eagle pack bought with Robux |
| anything else | by sign | Other | the reason (warns once: build it in `Flows`) |

The starting purse ($50) is part of a new save, not a payment, so it sends no
event; each event's balance still shows the true purse. Eagles changes
(Eagles.onChanged) go out the same way in the currency `Eagles`, each at
once, with the total after as the balance; `buy:<what>` is an Eagle shop
buy and `refund` a delivery that failed.

**Onboarding funnel.** Joined (first load), FirstKill, FirstLevelUp (level 2),
FirstQuest (`Quests.onCompleted`), FirstPurchase (`Vendors.onPurchased`: paid
for and handed over, never a refunded one). Roblox counts a later step as
reaching every earlier one. A player past level 1 with nothing reached played
before the funnel existed: every step is marked reached without sending
(`OnboardingSteps.backfill`).

**Server samples** (T39; Custom events dashboard). Once a minute ServerHealth
sends four custom events about the server's health through Metrics, so a slow
or busy server shows after a publish. Fixed names, 4 of the 100:

| Event | Value | Logged against |
| --- | --- | --- |
| `ServerFrameMs` | the average server frame that minute, in ms (each Heartbeat step; about 16.7 at full speed) | the carrier |
| `ServerWorstFrameMs` | the longest frame that minute, in ms (spikes) | the carrier |
| `ActiveNpcs` | NPCs awake at the sample (`NpcDirector.activeCount`; today every living Entities record: creatures, bosses and practice targets; townsfolk aren't records) | the carrier |
| `NetKBSent` | kilobytes (1,024 bytes) the game's remotes sent that player that minute | each player in the server the whole minute |

Roblox logs every event against a player, so the three server-wide ones ride
on a carrier (`Metrics.serverCustom`): the first player in the server known not
to be a tester. A server
with nobody, or only testers, sends none; testers never send their own bytes
(the door's rule). A player's first, partial minute and their last one are
left out, so `NetKBSent` is always a whole minute. That's 3 + players calls a
minute, far inside the limit. On the dashboard read Average value (Max value of
`ServerWorstFrameMs` for the worst spike).

Bytes are counted by Net (`Net.takeBytesSent`, ServerHealth its one reader),
the only place remotes are fired: every `toPlayer`, `toAll` (each player),
`toNear` (each player reached) and RemoteFunction reply. Roblox doesn't publish its wire format, so
`Net/WireSize` estimates each payload (a type tag plus the data: a number 8
bytes, a Vector3 12, a string its length then its bytes, a table its count then
its entries); packet headers, compression and Roblox's own replication (parts,
properties, physics) aren't in it. Read it as a trend: if players are
suddenly sent far more, something new is chatty (the total isn't split by remote).

**Brand rolls** (T44): 11 more custom event names for rolls, pity and the
Brand Seal, listed in [brands](brands.md).

**Places found** (Custom events dashboard). `PlaceFound`, value 1, once per
player per place, sent by Progression/Discovery on the first visit. The
place's id (`Tables/Places`) is CustomField01, so break the event down by it;
one name of the 100 covers every place.

**Live settings** (`Tables/LiveSettings`; set them under Configs on the
dashboard, keys exactly as here). The default is today's behaviour and is used
while the config is unset, unreachable or holds a wrong or out-of-range value
(that warns once). The config loads in the background at server start and
retries every minute until it does; changes arrive by themselves.

| Key | Default | What it does |
| --- | --- | --- |
| `XpScale` | 1 (0 to 10) | multiplies every XP award, character and profession (2 for a double-XP event) |
| `KillDollarsScale` | 1 (0 to 10) | multiplies the dollars a creature's kill pays |
| `VendorsOpen` | true | false closes every vendor counter at once |

Add a key in `LiveSettings` first, then read it with `services.LiveConfig.scale(key, amount)`
(numbers, rounded) or `services.LiveConfig.isOn(key)` (switches).

**Not built yet:** more funnels (Act 1 story), custom events for fights and
deaths.
