# Horses and caravans

Added 2026-12-01 (user: "a wild west caravan cart ... a horse that will look
kinda realistic, and will be able to be mounted by NPC's players, and ...
another asset to strap them to the caravan so they can pull it. the caravan
will be pulled by 2 horses"). Not played yet.

**Art** (tools/caravan, Blender 5.2 headless; ids in Shared/Tables/MountArt):

- `horse.py` builds three Model assets that share the horse's standing pose:
  `Horse` (skinned `Body` and `Hair` on one 25-bone armature, hooves, eyes),
  `Saddle` (blanket, western saddle, fenders and stirrups, bridle) and
  `Harness` (collar, hames, back pad and belly band, breeching, blinker
  bridle). It also writes Tables/HorseMesh (joints, bones, which bone each
  piece rides, the seat, the hame rings and bit rings).
- `wagon.py` builds `Caravan`: a Conestoga-style covered wagon (blue bed,
  red running gear, canvas on bows, bench, barrel, toolbox) and the wagon
  end of the hitch: the front gear with its tongue, the doubletree, one
  singletree (cloned per horse) and the neck yoke; plus spoked wheels and
  tires. It writes Tables/CaravanMesh (frames, axle and hitch points, where
  the team stands).
- Run either with `blender.exe --background --factory-startup --python
  tools/caravan/<script>.py -- <out> [render] [export]`; `wagon.py ... render
  team` also hitches two exported horses for a check render. Upload the glb
  as a Model asset and change the id in MountArt. A piece must never share a
  bone's name (the importer then moves the bone onto the piece).

**A horse** (Shared/Mounts/Horse) is a server hull (`HumanoidRootPart`, a box
round the barrel, legless Humanoid with WalkSpeed 0), a hidden `Saddle` Seat
and a `StridePush` LinearVelocity. Everything that moves a horse goes through
`Horse.steer` (forward only, turn rate falls with speed, checks to a walk to
come round), then writes the hull's turn and the push's velocity:

- a player: `Ride` prompt (G, d-pad down), jump to get off. While seated
  on a saddle the movement simulation runs `Movement/Ride` instead of the
  on-foot moves (no Facing, dash, roll, slide or Brand: they would turn or
  push the horse), so the horse is predicted on the rider's device. Walk /
  trot by stick, gallop on Sprint (Left Shift) while stamina lasts
  (RideStamina / RideWinded on the rider). Pistols still draw, aim and fire.
- an NPC: `Horses.mount(record, humanoid)`, then `Horses.drive(record,
  goal, gait)` from its brain.
- nobody: wanders round its home at a walk and grazes in between.

A rider's character carries `Riding` (the horse's name); Animate plays the
`ride` slot (RideSit) for it and the chair `sit` for any other seat.

**The caravan** (Server Mounts/Caravans, Shared/Mounts/Caravan) moves
kinematically: the team walks the route, the kingpin is dragged behind it at
the tongue's length and the rear axle behind that at the wheelbase, so the
wagon tracks inside its team on a bend. The wagon hull, the gear and both
hitched horses are anchored and placed each Heartbeat; the devices ease
toward them. `Horses.hitch` turns a horse into a draft horse (anchored,
Tack = harness, no prompt); `Caravans.hitch/unhitch` pair a team with a
wagon. CaravanRenderer draws the traces (hames to singletree hooks) and the
reins (bits to the driver's hands), and poses the hitched team with the
wagon (HorseRenderer.update).

**Test setup**: three saddled horses at a hitching rail 24 studs right of
the spawn; a freight wagon with a teamster driving a long oval behind the
spawn, halting at the top of each bend,
and an outrider on a grey escorting it.

**Not built yet**: a player driving the wagon (the bench is the teamster's),
passengers, robbing (Caravans and holdups in the design), horse health,
calling a horse, shooting a horse out from under a rider.
