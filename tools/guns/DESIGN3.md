# Wild West RPG guns, round 3: the brief

The user (2026-12-04), after round 2's 24 themed guns: "i still want the guns to be wild west themed, but they
dont have to be historically accurate. since its pretty anime-like and fantasy, we can have cooler gun types. look
at wild west games and literature and red dead redemption ... I want these guns to have COOL designs, not goofy
ones. i also want them to be kinda detailed, and polished looking. the ones you made look really bad right now.
we can make some goofy but also some cool."

## What "good" means here

- **Wild West first.** Every gun is a frontier gun: real western types (single-actions, top-breaks, lever guns,
  coach guns, buffalo rifles) and real 19th-century oddities (LeMat, Volcanic, Evans spiral magazine, duck's-foot,
  punt gun). Fantasy lives in the details: engraving, gold and silver, odd materials, a little starsteel glow
  (the game's Brand metal, #7FE3FF) on the rare ones. No ice, cactus, ghosts or random themes.
- **Cool, not goofy.** Real proportions (about 0.145 studs to the inch for pistols, the barrel and cylinder a touch
  fatter), clean confident silhouettes, nothing stuck on. Two guns are allowed to be fun: Duckfoot and Punt Gun.
- **Detailed and polished.** Detail comes from real parts and form: bored chambers and flutes, crowned bores,
  screws, pins, sights, loading gates, levers with real loops, lofted grips and stocks, buttplates, bands.
  Polish comes from the kit: bevels, weighted normals, physically based finishes, Cycles + studio HDRI.
- **Fantasy flair grows with rarity.** Common: plain blued/case-hardened steel and walnut. Rare: a twist (nickel,
  brass, ivory, stag, an odd mechanism). Epic: engraving, gold or silver, a strong signature shape. Legendary:
  everything plus starsteel glow (GlowStar) used sparingly.

## Kit (gunkit3.py) and the references already built

- Read `gunkit3.py`, then `guns_pistols3.py` (Peacekeeper, Gunslinger's Oath; `single_action()` builds any
  single-action layout) and `guns_long3.py` (Trailboss Repeater, Messenger Gun).
- Shapes: `outline` (spline outline extruded, 'c' marks sharp corners), `band` (a strip along a centre line:
  levers, guards, loops), `lathe`, `loft`, `grip`, `stock`, `barrel` (real bore, crown, octagon with sides=8),
  `revolver_cylinder`, `cyl`, `box`, `sphere`, `sweep`, `screw`, `scroll`, and `cut(part, *bmeshes)` for Boolean
  cuts (bm_box, bm_cyl, bm_sphere, bm_extrude(spline(...))). Bevels and normals go on in `finish()`.
- Finishes (FINISHES): Blued, BluedWorn, CaseHard, Steel, Gunmetal, BlackIron, Nickel, Silver, Brass, Gold, Copper,
  Walnut, WalnutGrip, WalnutChecker, Rosewood, RosewoodGrip, Ebony, EbonyChecker, Sandalwood, Maple, Ivory, Pearl,
  Stag, Bone, Leather, Dark, Bore, Glass, Red, Enamel, SilverEngraved, NickelEngraved, GoldEngraved, BluedEngraved;
  glows GlowStar, GlowEmber, GlowGold. "...Grip" woods run their grain along the grip.
- Grip space, studs: origin in the hand, +Y the muzzle, +Z up, +X the gun's right.
  Pistols: bore 0.32 above the hand, muzzle about 1.2 to 1.5 ahead.
  Long guns (the game's animation layout, `tools/animations/weapons/longguns.py`): the hand on the stock's wrist at
  the origin, the butt 0.8 behind it, the sights about 0.22 above it, the forend from 0.55 to 1.25 ahead (the left
  hand holds it at 0.62), the loading gate on the right of the receiver. Muzzle about 1.9 to 3.4 ahead.
- Budget: aim under 12,000 triangles a gun (the STATS line), never over 18,000.
- Render: `blender.exe -b --factory-startup -P render3.py -- --module <module> --out <dir> [--only Key]`
  writes `side_<Key>.jpg` and `hero_<Key>.jpg`. About 10 s a gun on the RTX 3060.

## The roster

Two guns per tier per class. Tier I level 1, II 10, III 20, IV 30 (long guns also need the level-15 slot).

### Pistols (guns_pistols3.py)
| Key | Name | Tier | Rarity | Build | Reference |
|---|---|---|---|---|---|
| Peacekeeper | Peacekeeper | I | Common | DONE: plain single-action | SAA; RDR2 Cattleman |
| LawmansBreaktop | Lawman's Breaktop | I | Rare | Nickel top-break: barrel and cylinder hinge at the frame's front bottom, stirrup latch over the hammer, ribbed barrel, no ejector housing, ivory grips, light engraving on the frame | Schofield; RDR2 Calloway's / Otis Miller's revolvers |
| Brasslever | Brasslever | II | Rare | Lever-action pistol: brass frame, long round barrel with a magazine tube under it, a ring lever behind the trigger, no cylinder, walnut grip | Volcanic pistol (RDR2) |
| Duckfoot | Duckfoot | II | Rare (fun) | Flintlock with four short barrels splayed like a duck's foot from one breech, brass furniture, a bird's-head walnut grip; the fun one, still well made | the duck's-foot pistol |
| BigIron | Big Iron | III | Epic | Huge open-top horse pistol: no top strap, octagon-to-round barrel, loading lever under it, a long cylinder with an engraved band, square-back brass guard, gold-washed accents | Walker / Dragoon; True Grit's Rooster Cogburn; the song |
| Broomhandle | Broomhandle | III | Rare | Box magazine ahead of the trigger, slim barrel, ring hammer, tangent rear sight, round broomhandle grip with grooves, a wooden holster-stock not attached | Mauser C96 (RDR2's Mauser) |
| Grapeshot | Grapeshot | IV | Epic | Nine-shot cylinder round a fat 20-gauge shot barrel that is also its axis, octagon top barrel, loading lever, lanyard ring, engraved, a selector on the hammer nose | LeMat (RDR2, Hunt: Showdown) |
| GunslingersOath | Gunslinger's Oath | IV | Legendary | DONE: engraved silver long single-action, starsteel chambers and rib, sandalwood grip, gold star | The Dark Tower, Trigun |

### Rifles (guns_rifles3.py)
| Key | Name | Tier | Rarity | Build | Reference |
|---|---|---|---|---|---|
| TrailbossRepeater | Trailboss Repeater | I | Common | DONE (guns_long3.py) | 1873 lever; RDR2 Lancaster |
| Brassback | Brassback | I | Rare | Brass-framed lever repeater: no forend, the magazine is the slotted tube under the barrel with a follower, brass crescent butt, saddle ring | Henry 1860 (RDR2 Litchfield/Henry) |
| Plainsbreaker | Plainsbreaker | II | Common | Single-shot rolling-block buffalo rifle: long heavy octagon barrel, a long brass tube scope on two mounts (or a tall tang sight), rolling breech with its hammer, plain walnut | Rolling Block (RDR2); Quigley Down Under |
| SpiralRepeater | Spiral Repeater | II | Rare | Lever rifle whose stock holds a spiral (Archimedes screw) magazine, shown through a window cut in the stock; a brass end cap with a crank, case-hardened receiver | Evans repeater (RDR2) |
| WheelRifle | Wheel Rifle | III | Rare | Revolving rifle: a six-shot cylinder in a revolver frame on a long gun, side hammer, loading lever, forend under the barrel | Colt 1855 revolving rifle |
| BullHunter | Bull Hunter | III | Epic | Big-game double rifle: two massive side-by-side barrels with a quarter rib and express sights, rounded action with gold-inlaid engraving, pistol-grip stock with a cheek piece, a recoil pad | RDR2 Elephant Rifle; Hunt's Nitro Express |
| LongSermon | Long Sermon | IV | Epic | Sharpshooter's rifle: long hexagonal barrel, a full-length scope mounted on the LEFT side, side-lock hammer, ebony and silver with engraving | Whitworth rifle |
| Stormcaller | Stormcaller | IV | Legendary | A lever rifle made into a legend: big-loop lever for spin-cocking, an etched barrel with a starsteel line, a short starsteel blade under the muzzle, gold receiver with engraving, black walnut | Rooster Cogburn's spin-cock, the Dark Tower |

### Shotguns (guns_shotguns3.py)
| Key | Name | Tier | Rarity | Build | Reference |
|---|---|---|---|---|---|
| MessengerGun | Messenger Gun | I | Common | DONE (guns_long3.py) | Wells Fargo coach gun |
| Coachwhip | Coachwhip | I | Rare | Sawed-off double: barrels cut short, a bird's-head pistol grip instead of a stock, engraved hammers, brass and stag | RDR2 sawed-off |
| HomesteadPump | Homestead Pump | II | Common | Hammer pump: exposed hammer, ridged wooden slide on the magazine, ejection port, heat-shield-free classic, pistol-grip stock | 1897 trench pump (RDR2 pump-action) |
| Stampede | Stampede | II | Rare | Lever shotgun: big rounded rolling-block action, big-loop lever, magazine tube, short barrel | 1887 lever shotgun |
| Thunderwheel | Thunderwheel | III | Rare | Revolving shotgun: big five-shot cylinder in a revolver frame on a shotgun, forend under the barrel, loading lever | Colt revolving shotgun |
| PuntGun | Punt Gun | III | Epic (fun) | Absurdly long, fat-bored duck gun meant to be fired from a boat, a swivel yoke under it, brass bands, the player hip-fires it anyway | the punt gun |
| Dragonmouth | Dragonmouth | IV | Epic | Brass blunderbuss whose flared muzzle is a cast dragon's head (open jaws, horns swept back), flintlock, engraved | the 17th-century "dragon" blunderbusses |
| FourHorsemen | Four Horsemen | IV | Legendary | Four-barrel cluster that turns on its axis, blackened steel and gold, four horsemen engraved on the action, starsteel glow in the bores | Hunt: Showdown's oddities; the four riders |
