# Saves

`Saves` (service) and `Cloud/PlayerStore` are the diagram's "Saves" and
"Player saves" boxes. One DataStore key per player (`PlayerSaves_v1`,
`player_<UserId>`) holds `{ data, lock = { job, at }, saved, mail }`, and
every read or write is a single `UpdateAsync` (retried with backoff by
`Cloud/StoreUpdate`, which `Cloud/TradeStore` shares), so the lock check and
the write can't be split:

- **Join:** take the lock unless another server holds a fresh one. If it does
  (the player just came from there), retry every 6 s; that server lets go as
  its last save lands, and a crashed server's lock goes stale after
  `LOCK_SECONDS` (150). A player who can't be loaded is kicked, never handed
  an empty save that would overwrite theirs.
- **Play:** an autosave every 60 s refreshes the lock.
- **Leave:** `onReleasing` listeners run, then a last save releases the lock.
  A rejoin to the same server waits for that save first.
- **Shutdown:** `BindToClose` saves everyone (up to 25 s).
- **Lost lock:** if another server has taken the key, this one stops writing
  and kicks the player, so two copies never merge (no dupes).

A save is `{ version, <section>, ... }`. A service owns a section:
`Saves.section("inventory", makeDefault)` in `init`, then edits
`Saves.get(player).inventory` directly and calls `Saves.dirty(player)`.
`Saves.onLoaded(fn)` runs once the save is in. Bump `VERSION` and add
`MIGRATIONS[n]` when a save's shape changes. Saves from a newer game version
are refused, never downgraded.

**Mail** is the one thing a server writes to a key it doesn't hold:
`Saves.post(userId, name, value)` adds it without touching the save or the
lock, and the player's next load has it in `Saves.mail(player)`. A name keeps
its first value, so posting twice is harmless. Gifted passes use it
([robux](robux.md)).

In Studio without "Enable Studio Access to API Services", Saves runs
**offline**: everyone starts fresh, nothing is written, one warning in Output.
