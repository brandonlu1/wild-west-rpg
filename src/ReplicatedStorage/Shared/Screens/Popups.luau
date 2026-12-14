--!strict
--[[
	Popups: small windows over a screen (the "confirmations" layer, p9). The
	server opens each with the facts the player must see before saying yes
	(a price, a wager, what is lost), and gives it a token so the yes can't
	be replayed for something else. A popup closes itself when a button
	succeeds; its X sends the "no" intent.

	Simple "Are you sure?" questions with no server facts don't need one of
	these: a button's `confirm` text asks on the client first.
]]

local Make = require(script.Parent.Make)

local act, list, stat, text, note = Make.act, Make.list, Make.stat, Make.text, Make.note
local S = Make.S

local SMALL = Vector2.new(440, 280)

local function invite(id: string, title: string, doc: string, what: string): any
	return Make.popup({
		id = id,
		title = title,
		doc = doc,
		size = SMALL,
		blocks = { stat("from", "From"), text("what") },
		actions = { act(`{id}.Accept`, "Accept", { token = S }), act(`{id}.Decline`, "Decline", { token = S }) },
		closeIntent = `{id}.Decline`,
		sample = { from = "Sam", what = what, token = "t1" },
	})
end

return {
	Make.popup({
		id = "PurchaseConfirm",
		title = "Buy?",
		doc = "p6: every Eagle price also shows its Robux cost in the smallest pack; prices come from the server",
		size = SMALL,
		blocks = {
			stat("item", "Item"),
			stat("eagles", "Price (Eagles)"),
			stat("robux", "In Robux (smallest pack)"),
			stat("after", "Eagles after"),
		},
		actions = { act("PurchaseConfirm.Yes", "Buy", { token = S }) },
		closeIntent = "PurchaseConfirm.No",
		sample = { item = "Brand Seal", eagles = 1300, robux = 1287, after = 200, token = "p1" },
	}),
	Make.popup({
		id = "RespecConfirm",
		title = "Respec?",
		doc = "p4: the first respec is free, later ones cost in-game money that rises each time; p6: or a Respec Token",
		size = SMALL,
		blocks = { stat("price", "Price"), stat("tokens", "Respec Tokens"), note("Every skill point comes back to spend again.") },
		actions = { act("RespecConfirm.Yes", "Respec", { token = S }), act("RespecConfirm.UseToken", "Use a token", { token = S }) },
		closeIntent = "RespecConfirm.No",
		sample = { price = "$300", tokens = 0, token = "r1" },
	}),
	Make.popup({
		id = "EngraveConfirm",
		title = "Engrave?",
		doc = "p6 Owner's Engraving (150 Eagles): the gun can no longer be traded and stays with you when knocked out",
		size = SMALL,
		blocks = { stat("gun", "Gun"), stat("eagles", "Price (Eagles)"), note("It can no longer be traded. It stays with you when you're knocked out.") },
		actions = { act("EngraveConfirm.Yes", "Engrave", { token = S }) },
		closeIntent = "EngraveConfirm.No",
		sample = { gun = "Peacekeeper P-0001", eagles = 150, token = "e1" },
	}),
	Make.popup({
		id = "SellConfirm",
		title = "Sell?",
		doc = "Implied by the shop's Sell tab (p9) for anything rare or worn",
		size = SMALL,
		-- Notices draws it as the sell window, everything else from the item's key (Tables/Items)
		blocks = { stat("key", "Item"), stat("price", "You get") },
		actions = { act("SellConfirm.Yes", "Sell", { token = S }) },
		closeIntent = "SellConfirm.No",
		sample = { key = "TrailbossRepeater", price = 80, token = "s1" },
	}),
	invite("DuelChallenge", "Duel?", "p3: both players accept; nothing is lost except an agreed wager", "Calls you out for $50 at noon."),
	invite("PosseInvite", "Posse invite", "p4: posses of up to four", "Wants you in their posse."),
	invite("TradeRequest", "Trade?", "p9 (after launch): trades between players on the same server", "Wants to trade."),
	invite("GangInvite", "Gang invite", "p4 (after launch): named gangs", "Invites you to the Red Hand gang."),
	Make.popup({
		id = "SkipTrip",
		title = "Skip the trip?",
		doc = "p3: ride along, or pay to skip the trip",
		size = SMALL,
		blocks = { stat("to", "To"), stat("price", "Price") },
		actions = { act("SkipTrip.Yes", "Pay", { token = S }) },
		closeIntent = "SkipTrip.No",
		sample = { to = "Meridian City", price = "$40", token = "k1" },
	}),
	Make.popup({
		id = "HomeSpawn",
		title = "Home spawn",
		doc = "p8 Hotel: set your home spawn",
		size = SMALL,
		blocks = { stat("spawn", "New home spawn") },
		actions = { act("HomeSpawn.Yes", "Set it", { token = S }) },
		closeIntent = "HomeSpawn.No",
		sample = { spawn = "Dustwater Hotel", token = "h1" },
	}),
	Make.popup({
		id = "NotorietyPayoff",
		title = "Pay off Notoriety?",
		doc = "p8 Marshal's Office: pay off your own Notoriety",
		size = SMALL,
		blocks = { stat("notoriety", "Notoriety"), stat("price", "Price") },
		actions = { act("NotorietyPayoff.Yes", "Pay", { token = S }) },
		closeIntent = "NotorietyPayoff.No",
		sample = { notoriety = 25, price = "$250", token = "n1" },
	}),
	Make.popup({
		id = "FreightOptIn",
		title = "Haul freight?",
		doc = "p4: haul your own freight wagon for double pay, knowing other players may rob it",
		size = SMALL,
		blocks = { stat("route", "Route"), stat("pay", "Pay"), note("Other players may rob it on the way.") },
		actions = { act("FreightOptIn.Yes", "Haul it", { token = S }) },
		closeIntent = "FreightOptIn.No",
		sample = { route = "Dustwater to the mine", pay = "$360", token = "f1" },
	}),
	Make.popup({
		id = "RewardedAd",
		title = "Watch an ad?",
		doc = "p6 (after launch): a 6 to 30 second ad for 15 minutes of +25% XP, three times a day, players 13 and over only. p9: the player opens it, never a timed popup",
		size = SMALL,
		blocks = { text("reward"), stat("leftToday", "Left today") },
		actions = { act("RewardedAd.Watch", "Watch", { token = S }) },
		closeIntent = "RewardedAd.No",
		sample = { reward = "15 minutes of +25% XP", leftToday = 3, token = "a1" },
	}),
	Make.popup({
		id = "GiftPass",
		title = "Gift a pass",
		doc = "p6: buy any pass for a friend; guarded with GetUsersPriceLevelsAsync",
		size = Vector2.new(460, 340),
		blocks = { stat("passName", "Pass"), list("friends", "Friends here", { "name" }, { act("GiftPass.Send", "Gift", { friend = S, pass = S }) }) },
		closeIntent = "GiftPass.No",
		sample = { pass = "WantedPosterKit", passName = "Wanted Poster Kit", friends = { { friend = "1001", name = "Sam" } } },
	}),
}
