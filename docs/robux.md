# Robux passes and products

One service, `Server/Services/Economy/Purchases`, for every game pass and
developer product in `Shared/Tables/Purchases` (details in its header):

| Key | Kind | What it does |
| --- | --- | --- |
| VaultUnlock | pass | opens the Vault with 20 slots (Inventory) |
| FifthSlot | pass | a fifth loadout slot (Skills) |
| VaultExpansion | product | +10 Vault slots, five at most (Inventory) |
| Respec | product | one respec token (Skills) |
| Pouch, Purse, Strongbox, BankVault | product | 100, 500, 1,100 or 2,400 bought Eagles ([eagles](eagles.md)) |

- **Ids** are the game owner's: each pass and product is created on Roblox
  with its price, and its id goes in the table. An id of 0 is never offered
  or granted. Prices are Roblox's, never in code: `Purchases.price(kind, key)`
  is the last price read from Roblox (`GetProductInfoAsync`, at start and
  every 10 minutes, in the background), or nil before the first answer.
  It's the base price; Roblox's price tests show each player their own on
  the client, so the real Store screen reads it there.
- **Passes:** once the save is in, the last answer that worked (save section
  `purchases`) applies, then Roblox's answer wins; a failed check is retried
  every 30 s, up to 10 times. A pass bought in game applies at once.
- **Products** go through one `ProcessReceipt`. A receipt is granted and
  recorded in the player's save in one step that can't yield
  (`Shared/Economy/Receipts`), then `Saves.saveNow` writes it; only then is
  Roblox told PurchaseGranted. Rejoins, shutdowns and two servers can't
  grant twice; a crash before the write loses the grant and its record
  together, so Roblox asks again. A refusal for good (the Vault is already
  as big as it gets) is recorded and warned as "PAID BUT NOT GRANTED"; a
  product isn't offered again while its prompt is open or its receipt is on
  the way, so that should never happen.
- **Prompts:** `Purchases.prompt(player, "pass" | "product", key)` checks
  it may be offered, then shows Roblox's prompt. The Store tab's
  `Store.BuyPass` intent uses it, and EagleShop's `Store.BuyPack` for the
  packs; product buttons on later screens call it from their own intents.

```lua
services.Purchases.owns(player, "VaultUnlock")              -- this session's answer
services.Purchases.prompt(player, "product", "VaultExpansion") -- ok, error?
services.Purchases.price("product", "Pouch")                 -- Robux, or nil before Roblox answers
```
