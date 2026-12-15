# NPCs: creatures and bosses

The "NPCs move" box of the architecture diagram, in detail. The core services
(NpcDirector, Perception, Brain, Navigation, NpcMovement, InterestManager) are listed in the README's Box to file.
NpcDirector, Perception, Brain, Navigation and Groups run the den creatures (below);
NpcMovement and InterestManager are still shells. `NpcDirector.activeCount()` is
the NPCs awake now, for the `ActiveNpcs` server sample ([analytics](analytics.md));
every living Entities record until NPCs sleep far from players.

## Shared creature system

Canines, Scorpions, Snakes and Tarantulas (Server `Services/Npc`) keep only what
makes each creature itself: its moves, its timings, its body. The rest is shared:

| Service | What it does for a creature |
| --- | --- |
| `NpcDirector` | its life: `spawn(npc, life)` makes the Entities record, tags it and hands it to Brain; knocked out, it lies `downFor` seconds, vanishes, waits `respawnAfter` and comes back where `place` puts it (no `respawnAfter`: gone for good, as the snake boss's brood); `remove(npc)` takes one away now |
| `Brain` | runs every creature (one Heartbeat connection per mind, so an error in one kind stops only that kind): `define(name, {think, frame, interrupt, before?, after?})` makes a mind (named in its NpcTypes row's `brain`); each frame it skips the knocked out and gone, applies stuns and slows (Shared/Util/NpcStatus), thinks `thinkRate` times a second and runs `frame` |
| `Perception` | `look(npc, from?)`: the player it goes for inside its `home` (centre, radius, leash, aggro); `healIfCalm`: back to full after a calm spell |
| `Navigation` | walk, stop, turn (Shared/Util/NpcTurn), a wander spot in its home circle, which way it is going and whether it faces that way |
| `Groups` (Services/Groups) | packs: who is in one and whether another member is already attacking (canines take turns) |

A new den creature: a module with `think`, `frame`, `interrupt`, a `brain` name in
its NpcTypes row, and `NpcDirector.spawn` with its life hooks. Anything random in
shared code takes the creature's own `Random`, so its draws stay in order (see
Testing). Gunslingers and the three bosses still run their own loops. The shared
services' own rules: `dev/Tests/Cases/CreatureCore_Test`.

## Shared creature core

Code every creature and boss needs once lives in `Shared/Util`; use it instead
of writing another copy (tests: `dev/Tests/Cases/NpcCore_Test`).

| Module | What it does | Used by |
| --- | --- | --- |
| `NpcHull` | builds the invisible body the server moves: model, root, the Head the health bar anchors to, the Humanoid | Canines, Scorpions, Snakes, Tarantulas, Armadillo, SnakeBoss |
| `NpcTargets` | living players near a point inside a height band (`GROUND_BAND`, `ANY_HEIGHT` or the service's own), and the nearest one to chase (named options: leash, aggro, stickiness; `BOSS_STICKINESS` for bosses) | the same six, plus Judge |
| `NpcGround` | raycast params that see only the world (pass the service registry), the ground's height under a point, clamping into and random spots in a home circle | the same six, plus Judge and Gunslingers |
| `NpcLooks` | on a device: one drawn look per tagged model, drawn whenever its root streams in (however late) and dropped when the root streams out or the tag goes; its RenderLod gate; rebuilding it when the Blender pieces arrive | Canine, Scorpion, Snake, Tarantula, Horse and Armadillo renderers |

Each service keeps its own numbers (bands, floors, timings) and passes them in.
A den's home and how far its creatures roam and chase (circle, aggro, leash)
live in its `Shared/Monsters` module (`Canine.DENS`, `Scorpion.DEN`,
`Snake.PIT`, `Tarantula.NEST`), so the demo key's stations
(`Tables/DemoStations`) can stand you just past them. The Judge's ground cast
(other heights, its hall), the Gunslingers' ray filter and the Snake Boss and
Judge renderers' tracking keep their own versions.

## Device (client)

NpcRenderer, ScorpionRenderer, SnakeRenderer, CanineRenderer, SnakeBossRenderer (also the boss bar), ArmadilloRenderer (Ironsides: its bar, warnings, cannonballs, dust), JudgeRenderer (his bar, warnings, effects, sounds, the hall cut scene); how often each creature is posed: Shared/Util/RenderLod (every frame near or on screen close by, less often far away or off screen)

The place streams (target radius 1,024 studs). A den creature far from you
reaches your device as its model and tag with no parts, and its parts come and
go as you move, each time as new instances; NpcLooks draws it whenever its
root arrives. The three bosses' models are Persistent (sent whole at join and
never streamed out), since their bars and renderers need them from anywhere.

## Network

NpcEvents, NpcSnapshots

## Server: creatures and bosses

Stand-ins: Gunslingers, Scorpions (a Mother Scorpion and her brood), Snakes (rattlesnakes and a Giant Rattlesnake; one skinned, painted Blender body), Canines (coyotes and wolves on a furred wolf body, a hunched desert Dire Wolf on its own; skinned Blender bodies the client walks, trots and gallops), SnakeBoss (Old Rattlebarrel, the first boss fight, in a sand arena at its home in Shared/Tables/WorldMap (Homes.SnakeBoss): a gatling-gun tail aimed just behind you, a venom volley that leaves burning puddles, a charge into a half-circle tail sweep that throws you through Shared/Movement/Knock; it slithers stretched out in an S along its trail and coils only to taunt, fire and sweep, the body and its hitboxes laid alike on devices and the server by Shared/Monsters/SnakeBossBody; its skinned Blender body from tools/monsters/snakeboss.py, plain parts only until that loads), Judge (The Judge, the second boss: a giant R6 body scaled 2.6 in Blender clothes with the user's own faces, at a desert water hole at his home in Shared/Tables/WorldMap (Homes.Judge); a rifle, an ink ledger that bursts the rock you hide behind, a lunge that hurls you, a thrown lump of starsteel; beaten once he kneels, the screen goes black and everyone is moved through Shared/Movement/Warp into a sealed hall 300 studs under the desert for a fiddle cut scene and a second half of jumpable rings, shade lanes and a coin-flip quick draw; R6 clips from tools/animations/judge_clips.py, body from tools/monsters/judge.py, faces from tools/monsters/judge_face.py), Armadillo (Ironsides, the third boss: a reared starsteel armadillo in a hat and spiked boots on temporary sand 600 studs ahead of the spawn, ringed by posts; a hand-loaded cannon clamped under its arm that fires straight along an aim line, claw combos ending in a held overhead slam, a lunge, a tail sweep, a rolling charge that bounces off the posts and smashes into the last, throwing it back dazed with its belly open, a cannonball pound onto you, a curl against fire that bursts outward, and at half health a roar that blasts everyone back into phase two; its shell turns most of a shot (DamageChain armour, Entities weak points) and its starsteel crystals break, cracking the shell further; body, pieces and ball from tools/monsters/armadillo.py); kinds, shapes and timings in Shared/Monsters, Blender pieces from tools/monsters, loaded by ArtService from Tables/MonsterArt

## Testing

`tools/tests/creature_traces.luau` (Lune, from the repo root) boots the real
creature services on `tools/tests/FakeWorld`, a deterministic stand-in engine
(flat ground, straight-line walking, a virtual clock, one seeded Random per
module), and plays the fights in `tools/tests/CreatureScenarios`: players walk
in, run past the leash and come back, creatures are hit, stunned, slowed,
killed and respawn, a player dashes out of a latch and one leaves mid-fight.
Each frame's attribute changes, new MoveTo points, damage, status effects and
remotes, and four position samples a second, go in a trace compared with
`tools/tests/golden/<scenario>.trace`. A mismatch prints the first differing
line and writes the new trace beside the old one (`.got`, not committed).
Re-record with `--update` only when the behaviour change is meant.

The traces only match while every creature draws its random numbers in the
same order from its own `Random`; shared code takes the creature's generator
as an argument instead of making its own.
