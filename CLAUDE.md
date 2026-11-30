# Wild West RPG: project rules

- Layout, the service pattern and the Rojo setup are in README.md. The design
  lives outside the repo: the exported chat PDF ("Roblox Earnings per Player +
  Game Ideas") and "Meridian Territory architecture.png" in the user's Downloads.
- Rojo is one-way (files to Studio) on port 34873. A script edited in Studio is
  not pulled back and the next sync overwrites it, so edit the files.
- Rojo deletes unknown children inside `Shared`, `Server` and `Client`. Never
  keep Studio-made instances there.
- New service or controller: one ModuleScript in a Folder under `Services` or
  `Controllers`, with `Needs`, `init(registry)` and `start()`. No other wiring.
- New remote: add it to `Shared/Net/Remotes.luau` only. Never create remotes
  anywhere else.
- Players are R15 only (Consistent Gameplay avatar preset). Hits use fixed
  hitboxes, not body parts.
