# Robux passes and products

One service, `Server/Services/Economy/Purchases`, for every game pass and
developer product in `Shared/Tables/Purchases` (details in its header):

| Key | Kind | What it does |
| --- | --- | --- |
| VaultUnlock | pass | opens the Vault with 20 slots (Inventory) |
| FifthSlot | pass | a fifth loadout slot (Skills) |
| DoubleXp | pass, R$449 | doubles character XP for good (XpBoosts; a tonic on top makes triple) |
| DoubleMastery | pass, R$399 | doubles Brand mastery XP (OwnedBrands) |
| SecondBrandSlot | pass, R$799 | opens the second Brand slot (OwnedBrands) |
| StarterPack | pass, R$199 | once ever: Frontier Hat and Boots, a horse in the Roan coat, 300 Eagles, $2,000 |
| VaultExpansion | product | +10 Vault slots, five at most (Inventory) |
| Respec | product | one respec token (Skills) |
| Pouch, Purse, Strongbox, BankVault | product | 100, 500, 1,100 or 2,400 bought Eagles ([eagles](eagles.md)) |

Prices above are design p6's, to set on Roblox. Not built: Big Saddlebags
(Robux never adds bag slots without the user's say-so), Star Chart,
Prospector's License, Wanted Poster Kit and Emote Pack (their systems don't
exist yet).

## Creating them on Roblox (the game owner)

1. One game pass per pass row; its id goes in the row's `id`.
2. One developer product per pass for gifting it, at the pass's price (leave
   it unlisted so it's only sold in game); its id goes in the row's `giftId`.
3. One developer product per product row. Leave Vault Expansion unlisted too:
   a sale outside the game would skip the check that one more still fits.
4. Private servers: Creator Hub > Audience > Advanced Settings (R$150 a month
   in the design). Nothing in the game charges an entry fee, runs a paid
   timer or shows a join popup, so this is only that setting.

- **Ids** are the game owner's: each pass and product is created on Roblox
  with its price, and its id goes in the table. An id of 0 is never offered
  or granted. Prices are Roblox's, never in code: `Purchases.price(kind, key)`
  is the last price read from Roblox (`GetProductInfoAsync`, at start and
  every 10 minutes, in the background), or nil before the first answer.
  It's the base price; Roblox's price tests show each player their own on
  the client, so the real Store screen reads it there.
- **Passes:** once the save is in, the last answer that worked (save section
  `purchases`) applies, then Roblox's answer wins; a failed check is retried
  every 30 s, up to 10 times. A pass bought in game applies at once. A pass
  a friend gave is kept in the save and stays owned whatever Roblox says.
- **Free trials** (a per-pass setting on Roblox, off by default) count as
  owning, so a trial player gets the pass's effect for the session. Anything
  lasting asks `GetPassOwnershipAsync` for `Owned` instead: the fallback kept
  in the save, the Starter Pack's contents, and refusing a gift or a sale
  (a trial player can still buy). A trial of the Vault would let a player buy
  expansions they can't use afterwards: leave trials off for it.
- **Starter Pack** (`Services/Economy/StarterPack`, `Tables/StarterPack`,
  save section `starterPack`): each part is marked in the same save as its
  grant, so it arrives once ever; a part that can't land (a full purse, no
  room left for items) waits for the next join. The horse lands even in a full
  stable. Its Eagles count as bought.
- **Products** go through one `ProcessReceipt`. A receipt is granted and
  recorded in the player's save in one step that can't yield
  (`Shared/Economy/Receipts`), then `Saves.saveNow` writes it; only then is
  Roblox told PurchaseGranted. Rejoins, shutdowns and two servers can't
  grant twice; a crash before the write loses the grant and its record
  together, so Roblox asks again. A refusal for good (the Vault is already
  as big as it gets) is recorded and warned as "PAID BUT NOT GRANTED"; a
  product isn't offered again while its prompt is open or its receipt is on
  the way, so that should never happen.
- **A product with a most** (Vault Expansion) is marked in the save, and the
  save written, before its prompt shows; no mark saved, no prompt. Marks count
  against what's left, so after a crash or a server hop the last place isn't
  sold again while the first purchase can still arrive (Roblox never refunds
  an unsettled receipt; it sends it again when the buyer rejoins). A mark goes
  with a receipt (this visit's own mark first), when the prompt closes
  unbought, or 5 minutes into a later visit with no receipt. Only the places marked are held back, and only when
  they're the last.
- **Prompts:** `Purchases.prompt(player, "pass" | "product", key)` checks
  it may be offered, then shows Roblox's prompt. The Store tab's
  `Store.BuyPass` intent uses it, and EagleShop's `Store.BuyPack` for the
  packs; product buttons on later screens call it from their own intents.

## Gift a Pass

The Store tab's Gift button lists the friends in this server
(`Services/Economy/Gifts`). Picking one checks, on the server:

- they are friends;
- the friend hasn't paid for the pass or been given it (a trial doesn't
  count);
- **regional prices** (design p6): `GetUsersPriceLevelsAsync`, read fresh.
  The friend's price level must not be above the buyer's, taking the lower of
  the buyer's level now and when they bought the gift (`Economy/Gifting`).

A check Roblox can't answer refuses. Then the pass's gift product is
prompted. Its receipt goes through the same exactly-once path and records an
unsent gift in the **buyer's** own save. If it can't be sent (they left, or
bought the pass), the buyer keeps it, is told now and on each join, and sends
it from the same button with no new charge.

Sending it (`Shared/Economy/GiftDelivery`) is exactly once across any crash or
failed save:

1. The gift becomes a parcel for that one friend in the buyer's save, and the
   save is written. A failed write sends nothing and the buyer keeps the gift.
2. The pass is left in the **mail** of the friend's save key ([saves](saves.md)),
   which needs neither their lock nor their server; they have it at once if
   they're here, and on each join. If their save shows they've bought the pass
   meanwhile, the gift goes back to the buyer.
3. The parcel is dropped. If step 2 fails, or the server dies before step 3, it
   is delivered again (less and less often while the buyer is here, and when they next
   join), which changes nothing the second time. While it waits, the same pass
   for the same friend isn't sold again; both are told when it arrives.

```lua
services.Purchases.owns(player, "VaultUnlock")              -- bought, on trial or gifted
services.Purchases.prompt(player, "product", "VaultExpansion") -- ok, error?
services.Purchases.price("product", "Pouch")                 -- Robux, or nil before Roblox answers
```
