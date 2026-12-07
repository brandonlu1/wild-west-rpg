# Townsfolk

Town NPCs are R6 bodies built on the server by `Shared/Avatar/NpcBody`
(drawn Shirt and Pants, a face, a few welded 3D pieces: hats, hair, gear) and
placed by `Server/Services/Npc/Townsfolk`; each model carries the tag
`TownNpc.TAG` and streams in whole. Each device hides a townsperson's 3D
pieces (marked `TownNpc.PIECE` by NpcBody) and their shadows past
`NpcLod.far()` studs from its camera (by quality tier) and brings them back
within `far - BAND`, checked every `NpcLod.TICK` seconds (client
`TownsfolkLod`).
Test: `NpcLod_Test`.
