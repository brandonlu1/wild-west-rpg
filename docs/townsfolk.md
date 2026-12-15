# Townsfolk

Town NPCs are R6 bodies built on the server by `Shared/Avatar/NpcBody`
(drawn Shirt and Pants, a face, a few welded 3D pieces: hats, hair, gear) and
placed by `Server/Services/Npc/Townsfolk`; each model carries the tag
`TownNpc.TAG` and streams in whole. Each device hides a townsperson's 3D
pieces (marked `TownNpc.PIECE` by NpcBody) and their shadows past
`NpcLod.far()` studs from its camera (by quality tier) and brings them back
within `far - BAND`, checked every `NpcLod.TICK` seconds (client
`TownsfolkLod`).
Townsfolk with a talk (`Tables/Dialogues`) get a Talk prompt, and a `!` or
`?` over their heads when they have a quest for the player: see
[dialogue](dialogue.md). `NpcBody.ROOT_HEIGHT` (the root over the feet) is
where the talk camera finds their feet.
Test: `NpcLod_Test`.
