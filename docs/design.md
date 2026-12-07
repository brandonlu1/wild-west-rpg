# Design digest

The source is the user's design chat export, "Roblox Earnings per Player + Game Ideas - Claude.pdf" (9 pages, 27 to 29 Nov 2026: p1 market data, p2 RPG research, p3 world and story, p4 systems, p5 weapons, p6 money, p7 anime look, p8 buildings, p9 UI). This is a summary for coding sessions; its numbers are first drafts to tune in playtests. Open the PDF page given in brackets for the full text: `C:\Users\brand\Downloads\Roblox Earnings per Player + Game Ideas - Claude.pdf`; extract one page with `pdftotext -f N -l N`.

## Later decisions that override the PDF

- Robux may buy power (user, 2026-12-06): the design's "no pay to win" rule is void; a 5th skill slot and skill respecs are sold.
- Phones are landscape only (user, 2026-12-06): no portrait layouts.
- Inventory (user, 2026-12-07): a 30-slot bag plus a worn bag (crafted or bought); a Robux-only Vault (game pass plus expansions); locking items is free; no dollar storage upgrade.
- Quests (user, 2026-12-06): live checklists, kill tallies, prerequisites and repeatable quests; missions are instanced; dialogue is a separate system.
- Skill trees (user, 2026-12-06): Body, Combat, Mining and Crafting; slots 1/1/5/10, a 5th slot for Robux, Robux respec, +2 health per level.
- Content rules: no tobacco of any kind; guns start from real western guns (cool, not goofy); hair is one smooth cartoon piece.
- Newer decisions live in the team board's Decisions log (`C:\Users\brand\wild-west-team\BOARD.md`) and in the docs/ file of each system.

## Premise, tone and content rules

- 1879, the Meridian Territory. A fallen star's iron, starsteel, burns a mark into whoever handles it, and the mark is a power: a Brand. Things climb out of Starfall Crater at midnight. The villain is the Magistrate, a smiling stranger buying every contract. [p3]
- At high noon every Brand switches off for the hour (the law's hour); at midnight the crater opens and hordes come out. [p3, p6]
- Honor and Notoriety track what you do with bounties. The Territory Gazette prints what players do; enough Notoriety puts your avatar on wanted posters. [p3]
- Rating target Mild: bloodless, knocked-out enemies vanish in a puff of dust and starlight. Rob the company, never families. [p3, p5]
- Original names only (the Darlings, not Bonnie and Clyde). Native people appear as people of specific nations, never as grind enemies, sacred-site dungeons, shamans or shop headdresses. No real massacres as gameplay. [p3]
- Guns are frontier designs from 1875 or earlier under original names, no maker names in game, no pump or semi-auto guns. Only starsteel legendaries break the rules. [p5]

## Market notes

- RPGs earn the most Robux per concurrent player (2.19x the chart median); turn-based (3.84x) and action RPGs (2.76x) lead, hence an RPG. Top earners sell collection depth (storage, luck, notifiers) and repeat buys (currency packs, rolls with pity, seasons). [p1, p2]

## World, regions and travel

- 9 regions of 2,048 studs in a 3x3 grid, 6,144 studs a side; 9 towns, 9 stations, 23 places to explore. Launch with the middle region, then one per update; the launched map is open from the start. [p3]
- Dustwater and the Salt Flats (launch), Boot Hill ghost town (U1), The Iron Line with Meridian City (U2), San Lázaro (U3), The Lost Mountains with Bonanza (U4), The Hollow under the crater (endgame). Later: Tallgrass, Timberline, The Badlands (Perdition, the fence town), Saguaro Basin. [p3]
- Trains run a timetable at 60 studs/s; ride along or pay to skip. Main line 86 s end to end (launch); Boot Hill spur 39 s (U1, midnight only); others 28 to 76 s. [p3, p4]
- Launch region crossing: 128 s on foot, 51 s on horseback. Map grid square 256 studs, 16 s on foot. [p3]
- Heightmap 1,536 px square at 4 studs a pixel (6,144 x 1,176 x 6,144). Regions stream in as players near them. [p3, p4]

## PvP zones and what you lose

- Zone parts carry `PvPRule` (Safe, Outlaw, Lawless) and `Priority` for overlaps. [p3]
- Safe (towns, stations): no PvP, spawn protection. Outlaw (open land): only players with a bounty can be attacked, and they can attack anyone. Lawless (crater, later The Hollow): anyone, and the best loot. [p3]
- Knocked out in Lawless ground: drop some starsteel, cash, half your carried ore and the gun in hand, unless it is engraved, bought, starter gear or a quest reward. Elsewhere: some cash or materials at most; guns never drop. [p3, p4, p6]
- Duels are agreed and risk only the wager; ranked ladder at noon. No PvP in dungeons, heists or on trains. Stolen loot marks its carrier on every map until a fence or the law. [p3, p4]
- Killing far lower players pays nothing and adds Notoriety. Player kills give no XP; PvP pays bounty money and titles. [p3, p4]
- Open: does a caught outlaw player serve jail time or pay a fine? [p8]

## Story, factions and quests

- Full launch: 57 hand-written quests, about 9.9 h (smallest launch 23, 3.9 h; 23 more per update). Main story 12, tall tales 15, faction chains 15 (5 steps each for 3 factions), Brand trials 9, relic gun chain 6. [p3]
- At launch: 20 bounty templates plus a weekly Most Wanted, 20 daily jobs, 10 weekly contracts, 10 duelists, 2 dungeons, 2 heists, 4 world events, 4 legend hunts, 8 treasure maps, 50 collections. [p3]
- Objectives: kill, collect, talk, deliver, escort. Vary the setting, not the verbs; bounties and dailies come from templates. [p3, p4]
- Act 1 is 12 quests that double as the tutorial, one system each, from the train robbery to the Magistrate. Quest 8 splits law or gang; both meet at the bank heist; quest 11 is the noon duel with Silas Crane. [p3]
- 22 set pieces (16 at launch), such as Blow the Trestle, Crack the Vault and Bronco Buster (stay on 8 s). They count toward the quest totals. [p3]
- Factions: Marshals (Honor), Sundown Gang (Notoriety), Meridian Pacific Rail & Mining, Order of the Noon Bell (blessed rounds), the Hollow Court (enemies), the Border Towns. [p3]

## Combat and guns

- The server decides hits, rewards and purchases; every client message is checked and rate-limited. [p4]
- Aim help on phones, headshots, auto reload when empty (tap the ammo counter to reload early), endless reserve ammo. Only special starsteel rounds are crafted. [p4, p5]
- Everyone can dash: a burst every 3 s, no invincibility. Each gun has a signature move on its own button (8 to 14 s cooldowns). [p5]
- Loadout: one gun until level 15, then a sidearm and a long gun, plus a blade and one throwable. Tools sit on their own wheel. [p5]
- Effects: armor, poison, burning, stun, slow. [p4]
- Range is where damage falls to half. The starter Peacekeeper: 22 damage, 2.5 shots/s, 6 rounds, 2.4 s reload, range 60, 27.5 DPS. p5 lists 20 weapons with full stats, but the repo's gun set (`Shared/Tables/Guns.luau`, tools/guns) was redone since. [p5]

## Gear, rarity and inventory

- Gear is guns, hats, coats and charms. Every item has a serial number so trades can be traced and copies removed. [p4, p5]
- Rarity (damage, perk slots, upgrade ranks): Common x1.00, 0, 2; Uncommon x1.08, 1, 3; Rare x1.16, 1, 4; Epic x1.25, 2, 5; Legendary (starsteel only) x1.25, 2 plus its own effect, 5. [p5]
- Each rank adds 4% of the rarity's damage and costs ore, with starsteel for the last ranks; a full Epic or Legendary is x1.50. [p5]
- The PDF's storage (bank stash, horse saddlebags, a Big Saddlebags pass doubling both) is replaced by the 2026-12-07 inventory decision. [p5, p6, p8]

## Brands

- Rolled powers: every outcome's odds on screen before buying, a pity counter, mastery that levels through use, starsteel rerolls. [p4]
- Odds: Common 55% (small passive), Rare 33% (second effect), Epic 10% (active power with a button), Legendary 2% (signature power with its own look and sound). [p6]
- Legendary guaranteed by roll 50; every 10th roll is Epic or better. Average Legendary 31.8 rolls (3,180 Eagles); free players need about 32 days. [p6]
- Brands are sidegrades and all switch off at high noon. A pass adds a second Brand slot (swap outside a fight). The Brand Seal sells any Epic outright. [p6]

## Experience and levels

- Level cap 30 after about 16.8 h; after it, Renown levels pay cosmetics and titles. [p4]
- Enemy XP = 10 + 3 x enemy level. Level L to L+1 takes 40 + 12 x (L - 1) kills. Pacing: 6 kills' worth a minute; level 10 at 2.2 h, level 20 at 7.8 h. [p4]
- In kills' worth: elite 4, mini-boss 15, boss 40 (full for each posse member), story quest 25, side quest 15, bounty 10, daily job 20 (3 a day), set piece 30, dungeon 60 (once a day), world event 20, discovery 5, mining 1 per vein or pan, player kill 0. [p4]
- Full enemy XP up to 4 levels below you, a quarter at 5 to 7 below, none at 8 or more. [p4]

## Skill tree (PDF version, superseded)

- PDF: Gunslinger, Desperado and Frontier branches, 32 points at cap, tier gates up to 15 points and level 25, ultimates cost 3 points. Replaced by the user's tree above; see docs/skill-trees.md. [p4]
- PDF action bar: three skills and an ultimate beside dash, signature, fire, aim and jump. [p4, p9]

## Enemies and bosses

- 44 planned; launch has 18 grind enemies, 5 elites and mini-bosses, 7 bosses. [p3]
- Time of day: shadowless enemies are tough at night and weak at noon; midnight brimstone enemies fall to blessed rounds. Argus agents hunt high-Notoriety players. [p3]
- Launch bosses: the Foreman (Glass Mine), the Darlings (hideout, enrage when one falls), Old Rattler, the Starsteel Bull, the Dust Titan, the Scorpion Queen, Silas Crane (beatable only at noon). The raid: the Magistrate. [p3]
- Bosses have phases, telegraphed attacks, arenas and shared loot. [p4]

## Tools, mining and crafting

- 13 tools, 11 at launch, mostly from the general store: lasso (Act 1, level 8), pan, pick, shovel, lantern, camp kit, spyglass, lockpicks, bear trap, field tonic, saddlebags. [p5]
- Mining from day one: pan, pick or blast, each a short timing game, never auto-mining. About half the XP a minute of fighting, steadier money. Rich veins sit in Lawless ground; blasting is loud. [p4]
- Ore sells at the assay office, crafts, or goes to the auction house. Bonanza claims (U4) build gold while you play; claim jumpers raid them. [p4]
- Crafting comes after launch: ore, starsteel and parts into gear upgrades. [p4]

## Caravans and holdups

- Steps: scout, stop it, beat the guards (more for bigger posses), crack the strongbox (dynamite fast and loud, lockpicks slow), escape to a fence. [p4]
- Stagecoach: solo-sized, one every few minutes per road. Freight wagons: for 2 to 3 players. Express car: biggest repeatable payout; passenger cars stay safe. Gold coach (U4): server-wide event. Settler wagons can't be robbed. [p4]
- Lawful side: escort jobs; stopping a robbery pays the robbers' bounty. Hauling your own freight pays double at risk. [p4]

## Horses, posses and other systems

- Horses: summon, ride, gallop on stamina, shoot from the saddle. Lasso ropes enemies, horses, cattle and loot bags; roped outlaws go to the jail for the full bounty. [p4, p8]
- Posses: up to 4, shared XP, quest credit and loot rules. Dungeons are private copies scaled to the group. [p4]
- A scheduler runs noon, midnight, events, boss windows and duels. Saves use session locking against duplication. [p4]
- After launch: gangs; trades with two confirmations and a 3-second lock reset by any change; a cross-server auction house with escrow. [p4, p9]

## Money and Eagles

- Dollars: everyday money for guns, upgrades, horses, train tickets and repairs. [p4, p6]
- Eagles: the paid currency free players also earn; spent on Brand rolls, engravings, special-edition guns, boosts and cosmetics. Earned and bought Eagles are two balances shown as one; where paid random items are restricted, roll only with earned Eagles. Eagles and Robux buys can't be traded. [p6]
- Packs: 100 for R$99, 500 for R$449, 1,100 for R$899, 2,400 for R$1,749. A roll is 100 Eagles; packs buy whole rolls. [p6]
- Free Eagles, about 100 a day at the cap: daily jobs 15 each (3 a day), weekly bounty 150, legend hunts 25, mining caches 5 to 25, free pass 300 a season. Plus 20 per level-up and 50 per story milestone. [p6]

## Monetization

- Passes: Starter Pack R$199, Second Brand Slot R$799, Big Saddlebags R$399, 2x XP R$449, 2x Brand Mastery R$399, Star Chart R$1,499 (starsteel and legend hunt pings), Prospector's License R$349 (+25% ore), Wanted Poster Kit R$149, Emote Pack R$125, Frontier Pass R$499 a season, Gang Banner R$199. [p6]
- Eagle items: Brand Roll 100, x10 for 1,000, Brand Seal 1,300, Owner's Engraving 150 (gun never drops), special-edition guns 400 to 900 (same stats), XP Tonic 50, Respec Token 80, Job Board Refresh 25, cosmetics 150 to 700. [p6]
- Also: private servers R$150 a month, a later $4.99 subscription, rewarded ads for 13+ only (+25% XP for 15 min, 3 a day). No entry fee. [p6]
- Roblox rules: list every outcome and real odds for paid random items; explain pity and luck first; offer a non-random path via PolicyService; no paid timers; no pushy shop words; script prices for regional pricing. [p2, p6]

## Towns and buildings

- 19 buildings (18 at launch, 4 hero landmarks) plus 8 fillers. Each is a Roblox Package dropped on a lot; its shop, staff and doors just work. [p8]
- Lots 24, 32, 40 or 48 studs wide, all 40 deep. Doors 6 x 9 studs, rooms about 1.3x real size, 14 studs a story. Interiors load only for players inside. [p8]
- Code finds named spots, not positions: `Door_`, `NPC_<Role>`, `Prompt_`, `Board_`, `Spawn_`, `Window_`, `Hitch_`, `Cell_`, `Break_`, `Vault_`, `Light_`. [p8]
- Versions: Town, Weathered (Boot Hill), event copies (heist bank, brawl saloon), Canvas (Bonanza). [p8]
- The hotel holds home spawn and wardrobe, the bank the stash, auction and mail, the marshal the bounty board, the clock tower the noon duel spot. [p8]
- Open: hotel rooms as housing, doctor at launch, card table social only, more buildings. [p8]

## Art, animation and effects

- Players are R15 only (Consistent Gameplay preset, fixed hitboxes); horses and bosses use custom rigs. [p7]
- Cel look without shaders: flat colors with painted shadows, Highlight outlines (players, bosses, Legendary drops), Soft lighting. [p7]
- Feel: 3 to 6 frame hitstop, a 2 to 4 frame strike, sound and effect on animation markers, FOV punch on dash. Impact frames only on finishers. Drawn flipbooks up to 1,024 px at 30 fps. [p7]
- The server sends which effect and where; clients build it. Budgets: 20,000 triangles and 1 material a mesh, textures 512 to 1,024. [p7]

## UI

- Phone first: safe area, touch targets 44 to 48 pt, separate HUD layouts per device. [p9]
- Every screen: flat text backgrounds, 4.5:1 contrast, rarity shown by label and frame too, closes on Back, B or Escape. One screen at a time. No countdown timers. [p9]
- One framework (PDF picks React Lua; src/ has none as of 2026-12-07, so follow existing Screens code), one token file, five ScreenGuis. [p9]
- Phone HUD (1280 x 720 reference): thumbstick on the left half; Skill 1 to 3, Signature, Dash, Fire, Ultimate, Aim, Jump on the right. In town the pad shrinks to Jump and Interact. [p9]
- Colors: ink #2A211B, paper #F1E4C8, brass #C9A24B, ember #D9483B, starsteel #7FE3FF; rarity Common #C9C2B6, Rare #6FB7FF, Epic #B07CFF, Legendary #FFC94A. Fonts: Builder Sans, Roboto Slab Bold. [p9]
- The Satchel (Tab) is the menu hub. Dialogue shows up to 4 choices. [p9]
- Open: display font, Satchel as book or wheel, minimap or compass only. [p9]

## Build order

- 32 systems. First playable, 10: saves, server checks, HUD, gun combat, health, enemies, XP, skill tree, quests, shops. The loop: shoot, earn XP, spend a point, finish a quest, find it saved. [p4]
- Launch adds 18, among them Brands, gear, bosses, horses, trains, dungeons, PvP zones, caravans, mining, duels, monetization and analytics. After launch: gangs, claims, crafting, trading. [p4]
