# Wild West RPG: project rules

- README.md holds the layout, the service pattern, tests, Rojo and an index of
  `docs/`. Read only the doc of the system you touch; `docs/map.md` says where
  things are. When you change a system, update its doc in the same commit.
- The design: read `docs/design.md` (a digest with page refs), not the whole
  PDF. Open a single page of the exported chat PDF ("Roblox Earnings per Player
  + Game Ideas", user's Downloads) only for detail the digest leaves out. The
  architecture picture is "Meridian Territory architecture.png" there too.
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

## Git: worktrees and merging

Several sessions work on this repo at once. The background guard is off
(`worktree.bgIsolation: "none"`, user 2026-12-06), so this rule replaces it.

- Do every change in your own worktree (EnterWorktree), on your own branch.
  Never edit files in the main checkout (the repo root, branch `main`):
  another session's or the user's uncommitted work may be there.
- Keep your branch current inside your worktree (`git rebase main` or
  `git merge main`) whenever you like.
- Merge into `main` only when the user asks. In the main checkout run
  `git merge --ff-only <branch>`, or `git merge --no-edit <branch>` if main has
  moved. If git refuses (uncommitted changes, conflicts), stop and report:
  never stash, reset, force or discard anything in the main checkout.
- Rojo serves the main checkout, so merging is what reaches Studio. Push
  `main` only when the user asks.
