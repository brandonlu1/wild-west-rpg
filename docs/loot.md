# Loot drops

Creatures drop items by the user's design (2026-12-06). Each creature's
table is its row in `Shared/Tables/Drops.luau`; the rules are
`Shared/Loot.luau`; the server's `Economy/Loot` service pays them out from
`Entities.onKilled`.

- **Who gets loot:** Realm of the Mad God's damage share. A player must
  have dealt at least their creature's reward-tier share of the fight's
  health (every phase's, and a boss's growth with the group; `Drops.SHARE`:
  10% for grind mobs, 3% for elites, minibosses and bosses). XP and Dollars
  still pay any hit.
- **Personal rolls:** every eligible player rolls the whole table for
  themselves; each entry rolls on its own, so a kill can drop several
  things or nothing. Grind mobs drop the design's materials and rarely a
  Rare or Epic; minibosses and bosses drop materials for sure plus a few
  pieces of gear, none certain.
- **Bad-luck protection** on miniboss and boss gear (`pity`): each miss
  raises that item's chance by `Drops.PITY` (a tenth) of its own chance
  until it drops, then it resets. Saved per player (section `loot`).
- **Into the bag:** `Inventory.grant`; a full bag keeps drops in overflow,
  topping up a waiting stack from the same source first. Overflow is capped
  (`Model.OVERFLOW_MOST` entries, a bound on the save's size); a drop
  refused past it counts as a miss for bad-luck protection.
- A drop shows as a row in the pick-up feed (`UiBridge.pickup`; what waits
  in overflow as a "Bag full" row). Nothing shows in the world yet.
  Tests: `Loot_Test`.
