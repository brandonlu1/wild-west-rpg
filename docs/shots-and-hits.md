# Shots and hits

Every pistol shot is a real projectile, not an instant hit: it takes time to
arrive (200 studs a second for the starter pistol) and falls a little on the
way, so a moving target has to be led. `Shared/Combat/Ballistics.luau` holds
the arithmetic, shared by the server and the clients so both fly the same
path. A shot is aimed at whatever is under the crosshair and tilted up by
the drop over that distance, so a still target under the crosshair is hit.

| Step | Where |
| --- | --- |
| The pistol goes off in the clip; the client takes the crosshair's ray (bent by `Config.Aim.hipSpread` or `aimSpread`, narrowed by Focus and Steady Aim in `AimController.shotSpread`), flies its own tracer at once, and sends the ray | `WeaponController` -> `FireRequest` |
| Checks the request against the gun the player wears (pistols out, ray starts near the shooter, the gun's `minGap`; Burst Fire's shots come flagged and are checked as the pistol's signature), finds what the ray lands on, starts a bullet from the shooter's muzzle with that gun's numbers | `WeaponService` (`Loadout.take`, `Cadence`) |
| A long gun's shot sends every pellet's direction too; the server checks the long gun is out, the gun's own rate (`minGap`, the signature's cooldown and shot count), the pellet count and that each pellet is inside the gun's spread, then flies each pellet the same way | `WeaponController`, `WeaponService` |
| Moves each bullet every Heartbeat with one short raycast; the first hitbox or wall ends it | `Projectiles` |
| Rolls the damage, takes it off the target, shoves the target back | `DamageChain`, `Entities` |
| Tells the players within reach (below): `hit`, `impact`, or another player's `shot` | `Results` (`Net.toNear`) |
| Draws it | `EffectsHud` (bullets, impacts), `Feel` (the hit itself) |

**Who is told (T38).** Every `Results` message (a player's or an NPC's
shot, a hit, an impact, a status tick, a Brand's shot) goes only to the
players within reach of where it happens, through `Net.toNear` and the rule
in `Shared/Net/Reach.luau`. A hit, impact or tick is a point; a shot is the
path of its bullet's whole flight, muzzle to where its life runs out
(`Ballistics.flightEnd`), so players by its start, its end or anywhere
between are told, and a bullet's target is always on its path. The shooter
is always told of their own hits and impacts, however far (a sniper); their
own shot is never sent back to them (their device drew it). Reach is 1024
studs, where a tracer is under a pixel wide, or the place's streaming radius
if StreamingEnabled is on and that is larger (a device keeps parts it
streamed in earlier, so a smaller radius doesn't limit what it sees). A hit
or impact past reach draws nothing a watcher could see (health bars stop at
160 studs). A player is measured from their character's root (or their
ReplicationFocus, if set); one with no character yet, such as a player
still joining, is told everything. When everyone is in reach it is one
send to all. `Results` is marked `onlyNear` in `Net/Remotes`, so `Net.toAll`
refuses it. Test: `NetReach_Test`.

The server never takes a hit from a client, only where it was aiming.
Damage is the gun's (`Tables/Guns.luau`) at point blank, falling in a
straight line to half at the gun's range; a hit on the head hitbox doubles
it; each hit rolls 8% either side. Hitboxes are fixed boxes, not body parts:
`Entities.add(model, ...)` gives a model a "Body" and a "Head" box in
`Workspace.Hitboxes`, and its health as attributes on the model. No lag
rewind and no player-versus-player yet (bullets pass through other players;
only a Brand, below, hurts them).

**Ammo.** Each gun's magazine (`holds`) and reload time (`reloadSeconds`)
are its row in `Tables/Guns.luau`; reserve ammo never runs out. The
simulation predicts the magazine on both sides (`Movement/Gun.luau`
`Loaded`, `Movement/LongGun.luau` `LongLoaded`): a shot spends a round, a
signature's shot its `signature.rounds` (Burst Fire and Lever Rush fire only
as many shots as are loaded, Both Barrels needs both shells), an empty gun
reloads by itself, R reloads early, a finished reload fills it, and a swap
or a stun cuts a reload short. The HUD's ammo counter reads it on the device
and is the Reload input's `AmmoCounter` button. WeaponService checks every
shot against its own count (`WeaponService/Ledger.luau`), refilled only when
the server's simulation ran a reload: no shots from an empty magazine,
during a reload, or while `Stunned`. Each gun keeps its own count for the
character's life, so swapping guns never skips a reload. Tests:
`Magazine_Test`, `WeaponLedger_Test`, `WeaponLoadout_Test`.

**Which guns fire (T15).** The pistol and long gun a player fires are the
ones they wear: WeaponService reads `Inventory.worn` on every inventory
change and spawn (`WeaponService/Loadout.luau`) and puts the gun keys on the
character (`Sidearm`, `LongGun`) for the simulation (`Movement.Gun.of`,
`Movement.LongGun.of`). An empty Sidearm slot carries the starter
(`Movement.Gun.STARTER`, the Peacekeeper); an empty LongGun slot, none. A
gun that changes while it is out goes away at once and its reload is cut
short. Each gun's numbers are its `Tables/Guns` row (a row without `clips`
is a pistol). Guns without a finished model use today's props.
