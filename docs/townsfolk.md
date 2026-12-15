# Townsfolk

Town NPCs are R6 bodies built on the server by `Shared/Avatar/NpcBody`
(drawn Shirt and Pants, a face, a few welded 3D pieces: hats, hair, gear) and
placed by `Server/Services/Npc/Townsfolk`; each model carries the tag
`TownNpc.TAG` and streams in whole. Each device hides a townsperson's 3D
pieces (marked `TownNpc.PIECE` by NpcBody) and their shadows past
`NpcLod.far()` studs from its camera (by quality tier) and brings them back
within `far - BAND`, checked every `NpcLod.TICK` seconds (client
`TownsfolkLod`).
Every townsperson is scaled by `NpcBody.SCALE` (5.5 / 5.08, about 1.08) to
the players' height: Avatar Settings (Consistent Gameplay) scales every R15
avatar evenly to 5.5 studs, and a classic R6 body is 5.08 to the top of its
head. Pieces welded on later take the model's scale.
Townsfolk with a talk (`Tables/Dialogues`) get a Talk prompt, and a `!` or
`?` over their heads when they have a quest for the player: see
[dialogue](dialogue.md). `NpcBody.ROOT_HEIGHT` (the root over the feet) is
where the talk camera finds their feet, and `NpcBody.HEAD_TOP` (the head's
top over the root) where the marker floats.
A spot's `vendor` makes its townsperson keep that counter (a Shop prompt that
opens the counter talk: [money-and-vendors](money-and-vendors.md)).
An outdoor spot's `tickets` (made with `ticketClerk`) makes its townsperson a
station's ticket clerk (a Tickets prompt: [railway](railway.md)).
Test: `NpcLod_Test`.
