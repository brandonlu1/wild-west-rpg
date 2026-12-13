# Armor and status effects

Everything that hurts a player goes through `DamageChain.hurtPlayer`
(creatures, NPC bullets, Brands, venom puddles, status ticks). The character's `Armor` attribute (gear)
turns part of each blow by `Shared/Combat/Armor.luau`: at 20 points a blow
does half, and more armor always helps a little less, never to immunity.

Poison, burning, stun and slow are one system for players and creatures:
numbers in `Shared/Tables/StatusEffects.luau`, rules (stacking, renewing,
ticks, holds, stun immunity) in `Shared/Combat/Status.luau`, and the server
service `Combat/StatusEffects` running them. It sets `SpeedScale` and
`Stunned` on the character or creature model, sends a player's effects to
the HUD's Effects plates, and clears everything on death, respawn and
leaving. Armor turns only blows: poison and burning ticks and venom
puddles (damage kinds "venom" and "fire") go through it.

| Source today | Effect |
| --- | --- |
| A rattlesnake's bite or lunge (`Npc/Snakes`) | 1 stack of Poison |
| Wolves hanging on (`Npc/Canines`), a tarantula clinging (`Npc/Tarantulas`) | a held Slow while attached; the strongest counts |
| A player's bear trap (`World/BearTraps`) | on a creature: Stun then Slow, by rank; a boss only Slow |

**Who obeys them.** A stunned player (`Shared/Movement/Stun.luau`, read
inside the simulation so the predicting client blocks the same frames)
can't dash, roll, slide, crouch, jump, draw or holster (a dash or roll
already under way finishes at full speed), the legs stop at once
(`Momentum`), and the guns can't aim or reload (`Gun`, `LongGun`).
Attacks are buffered, not lost: a shot, Burst Fire, the long gun's
signature or the Brand pressed during the stun goes off the moment it ends
(`Stun.press`). A slow scales walking and running only; a dash and a
roll keep their distance. Creatures go through `Shared/Util/NpcStatus.luau`
in each AI's Heartbeat loop: stunned, they skip thinking and their frame,
hold still and drop the move under way (no hit lands, holds on players let
go); slowed, the walk the AI asks for is scaled and attack cooldowns
stretch, while pounces, leaps and charges keep their speed so devices'
timelines stay in step.

The bear trap stuns and slows creatures ([tools](tools.md)). Burning has no
source yet, and nothing stuns a player. **Testing
in Studio:** in Play, set Workspace's `DevStatus` attribute to an effect
name (`Stun`, `Slow`, `Poison`, `Burning`) to put it on every creature
within 40 studs of a player, or `DevStatusSelf` to put it on every player
(each clears itself). Not built: icons and coloured tick numbers. Tests:
`dev/Tests/Cases/Armor_Test`, `Status_Test`, `Stun_Test`, `NpcStatus_Test`.
