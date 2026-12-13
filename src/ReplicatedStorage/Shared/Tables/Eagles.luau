--!strict
--[[
	Eagles: the paid currency free players also earn (design p6). Earned and
	bought Eagles are two balances shown as one; the rules are
	Shared/Economy/EagleBalance and EagleIncome, the service
	Server/Services/Economy/Eagles.

	  ROLL        what one Brand roll costs; every pack buys whole rolls
	  MOST        the most either balance holds (a sanity bound, never reached in play)
	  packs       the developer products, by their key in Tables.Purchases.products.
	              `eagles` includes the free bonus. Robux prices are Roblox's, never here
	  SMALLEST    the pack every Eagle price is also shown in, as Robux
	  levelUps    `eagles` for each level reached, up to `toLevel` (580 on the way to 30)
	  MILESTONE   each story milestone: a fact marked `milestone` in Tables.Facts, paid once
	  earnings    sources other systems pay through Eagles.earn(player, key, amount?):
	              a fixed `eagles`, or `least` to `most` when the caller picks the amount
	              (a mining cache). Their own limits (3 jobs a day, one bounty a week) are
	              theirs to keep.
]]

export type Pack = { eagles: number }
export type Earning = { eagles: number?, least: number?, most: number? }

return table.freeze({
	ROLL = 100,
	MOST = 1_000_000_000,
	packs = table.freeze({
		Pouch = { eagles = 100 },
		Purse = { eagles = 500 },
		Strongbox = { eagles = 1100 }, -- 1,000 plus 100 free
		BankVault = { eagles = 2400 }, -- 2,000 plus 400 free
	}) :: { [string]: Pack },
	SMALLEST = "Pouch",
	levelUps = table.freeze({ eagles = 20, toLevel = 30 }),
	MILESTONE = 50,
	earnings = table.freeze({
		dailyJob = { eagles = 15 },
		weeklyBounty = { eagles = 150 },
		legendHunt = { eagles = 25 },
		miningCache = { least = 5, most = 25 },
		seasonFreeTrack = { eagles = 300 },
	}) :: { [string]: Earning },
})
