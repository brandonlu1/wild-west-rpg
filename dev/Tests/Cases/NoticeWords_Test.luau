-- Tests for ReplicatedStorage.Shared.Notices.Words (what the popups say) and
-- Notices.Motion (their curves).
return function(t)
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local Words = require(ReplicatedStorage.Shared.Notices.Words)
	local Motion = require(ReplicatedStorage.Shared.Notices.Motion)
	local expect = t.expect

	local function rewardTexts(moment): string
		local out = {}
		for _, r in moment.rewards or {} do
			table.insert(out, `{r.icon or "-"}:{r.label}:{r.value}:{r.tone or "plain"}`)
		end
		return table.concat(out, " | ")
	end

	t.test("money groups thousands and rounds", function()
		expect.equal(Words.money(0), "0")
		expect.equal(Words.money(80), "80")
		expect.equal(Words.money(1250), "1,250")
		expect.equal(Words.money(1234567), "1,234,567")
		expect.equal(Words.money(99.6), "100")
		expect.equal(Words.money(-1250), "-1,250")
	end)

	t.test("an invite's line follows the asker's name, and its yes names them", function()
		expect.equal(Words.askWhat("Wants to trade with you."), "wants to trade with you")
		expect.equal(Words.askWhat("Calls you out for $50 at noon."), "calls you out for $50 at noon")
		expect.equal(Words.askWhat("wants a duel"), "wants a duel")
		expect.equal(Words.fill(Words.ASKS.PosseInvite.yes, "Sam"), "You joined Sam's posse")
		-- a name with pattern characters stays as it is
		expect.equal(Words.fill(Words.ASKS.TradeRequest.yes, "100%_Sam"), "Trading with 100%_Sam")
	end)

	t.test("the sell window says the price and the item's level", function()
		expect.equal(Words.sellFor(80), "Sell for $80")
		expect.equal(Words.sellFor(1250), "Sell for $1,250")
		expect.equal(Words.itemLevel(10, false), "Level 10")
		expect.equal(Words.itemLevel(10, true), "Lv 10")
	end)

	t.test("what something paid reads money, then XP, then Eagles, and skips nothing paid", function()
		expect.equal(
			rewardTexts({ rewards = Words.rewardsFor({ eagles = 20, xp = 1380, dollars = 120 }) }),
			"coin:Money:+$120:gold | -:XP:+1,380:plain | eagle:Eagles:+20:steel"
		)
		expect.equal(rewardTexts({ rewards = Words.rewardsFor({ xp = 0, dollars = 50 }) }), "coin:Money:+$50:gold")
		expect.equal(#Words.rewardsFor({}), 0)
	end)

	t.test("every invite popup has a card", function()
		for _, id in { "TradeRequest", "DuelChallenge", "PosseInvite", "GangInvite" } do
			local ask = Words.ASKS[id]
			expect.truthy(ask)
			expect.truthy(ask.label ~= "" and ask.icon ~= "" and string.find(ask.yes, "{from}", 1, true))
		end
	end)

	t.test("level up lists only what it gave, as the canvas orders it, singular or plural", function()
		local up = Words.levelUp(13, { points = 1, health = 15, eagles = 20 })
		expect.equal(up.look, "banner")
		expect.equal(up.kicker, "Level up")
		expect.equal(up.title, "Level 13")
		expect.equal(rewardTexts(up), "heart:Max health:+15:heart | skills:Skill point:+1:gold | eagle:Eagles:+20:steel")
		local bare = Words.levelUp(2, { points = 2, health = 0, eagles = 0 })
		expect.equal(rewardTexts(bare), "skills:Skill points:+2:gold")
	end)

	t.test("a quest's pay becomes rewards beside its item; without one, a banner; nothing paid, none", function()
		local done = Words.questDone("The Iron Mesa", { xp = 1250, dollars = 120, eagles = 5 }, "DrifterHat")
		expect.equal(done.look, "reward")
		expect.equal(done.kicker, "Quest complete")
		expect.equal(done.title, "The Iron Mesa")
		expect.equal(done.label, "Rewards")
		expect.equal(done.item, "DrifterHat")
		expect.equal(rewardTexts(done), "coin:Money:+$120:gold | -:XP:+1,250:plain | eagle:Eagles:+5:steel")
		local plain = Words.questDone("Fence mending", { xp = 80 })
		expect.equal(plain.look, "banner")
		expect.equal(plain.label, nil)
		expect.equal(rewardTexts(plain), "-:XP:+80:plain")
		expect.equal(rewardTexts(Words.questDone("Fence mending", {})), "")
	end)

	t.test("a skill up names the trade and the points waiting to be spent", function()
		local up = Words.skillUp("Mining", 4, 1)
		expect.equal(up.look, "banner")
		expect.equal(up.title, "Mining 4")
		expect.equal(up.sub, "1 mining point to spend")
		expect.equal(Words.skillUp("Gunsmithing", 6, 3).sub, "3 gunsmithing points to spend")
		expect.equal(Words.skillUp("Mining", 5, 0).sub, nil)
		expect.equal(rewardTexts(up), "")
	end)

	t.test("a place, renown and a new find use the banner and find looks", function()
		local place = Words.discovered("Dry Lake")
		expect.equal(place.look, "banner")
		expect.equal(place.title, "Dry Lake")
		expect.truthy(place.sub ~= nil)
		expect.equal(Words.renown(4, "Title: Trail Boss").sub, "Title: Trail Boss")
		local find = Words.newFind("StarsteelShard", "Starsteel Shard")
		expect.equal(find.look, "find")
		expect.equal(find.title, "Starsteel Shard")
		expect.equal(find.item, "StarsteelShard")
		for _, m in { place, find, Words.levelUp(2, { points = 1, health = 0, eagles = 0 }) } do
			expect.truthy(table.find(Words.LOOKS, m.look))
		end
	end)

	t.test("every builder's moment passes the check; broken ones say why", function()
		local built = {
			Words.levelUp(13, { points = 1, health = 15, eagles = 20 }),
			Words.skillUp("Mining", 4, 1),
			Words.skillUp("Mining", 5, 0),
			Words.questDone("The Iron Mesa", { xp = 250, dollars = 120 }, "DrifterHat"),
			Words.questDone("Fence mending", { xp = 80 }),
			Words.discovered("Dry Lake"),
			Words.renown(4),
			Words.newFind("StarsteelShard", "Starsteel Shard"),
		}
		for _, m in built do
			local ok, why = Words.check(m)
			expect.truthy(ok)
			expect.equal(why, nil)
		end
		local function why(m): string
			local ok, reason = Words.check(m)
			expect.equal(ok, false)
			return reason :: string
		end
		expect.truthy(string.find(why("LEVEL UP"), "table", 1, true))
		expect.truthy(string.find(why({ look = "level", kicker = "Level up", title = "Level 2" }), "look", 1, true))
		expect.truthy(string.find(why({ look = "banner", kicker = "", title = "Level 2" }), "kicker", 1, true))
		expect.truthy(string.find(why({ look = "find", kicker = "New find", title = "Shard" }), "item", 1, true))
		local badReward = { look = "banner", kicker = "Level up", title = "Level 2", rewards = { { label = "XP" } } }
		expect.truthy(string.find(why(badReward), "reward 1", 1, true))
		local badTone = { look = "banner", kicker = "K", title = "T", rewards = { { label = "XP", value = "+1", tone = "pink" } } }
		expect.truthy(string.find(why(badTone), "tone", 1, true))
	end)

	t.test("a full bag's row says what waits for room", function()
		expect.equal(Words.waitingForRoom(1, "Gold Ore"), "Gold Ore waits for room")
		expect.equal(Words.waitingForRoom(1200, "Gold Ore"), "1,200 Gold Ore wait for room")
	end)

	t.test("a world event needs a kicker, a title and a sub; the rest are optional strings", function()
		local function why(e: any): string
			local ok, reason = Words.checkEvent(e)
			expect.equal(ok, false)
			return reason :: string
		end
		expect.equal(Words.checkEvent({ kicker = "World event", title = "Star-fall", sub = "For 5 minutes" }), true)
		local full = { kicker = "K", title = "T", sub = "S", item = "StarsteelShard", icon = "shard", mapped = "M", place = "P" }
		expect.equal(Words.checkEvent(full), true)
		expect.truthy(string.find(why({ kicker = "K", title = "T" }), "sub", 1, true))
		expect.truthy(string.find(why({ kicker = "K", title = "T", sub = "S", place = 3 }), "place", 1, true))
		expect.truthy(string.find(why("event"), "table", 1, true))
	end)

	t.test("ease runs 0 to 1 and stays in bounds", function()
		expect.equal(Motion.ease(-1), 0)
		expect.equal(Motion.ease(0), 0)
		expect.equal(Motion.ease(1), 1)
		expect.equal(Motion.ease(2), 1)
		expect.truthy(Motion.ease(0.5) > 0.5) -- out: fast first
	end)

	t.test("life fades in, holds, fades out; nothing before it starts", function()
		expect.equal(Motion.life(-0.1, 0.2, 1, 0.5), 0)
		expect.equal(Motion.life(0, 0.2, 1, 0.5), 0)
		expect.equal(Motion.life(0.6, 0.2, 1, 0.5), 1)
		expect.near(Motion.life(1.45, 0.2, 1, 0.5), 0.5, 1e-9)
		expect.equal(Motion.life(5, 0.2, 1, 0.5), 0)
	end)

	t.test("pop starts big and settles at 1", function()
		expect.near(Motion.pop(0, 0.5, 0.2), 1.2, 1e-9)
		expect.equal(Motion.pop(0.5, 0.5, 0.2), 1)
		expect.equal(Motion.pop(-0.1, 0.5, 0.2), 1)
		local mid = Motion.pop(0.25, 0.5, 0.2)
		expect.truthy(mid > 1 and mid < 1.2)
	end)

	t.test("a ring grows and fades, then is gone", function()
		local alpha, scale = Motion.ring(0, 1)
		expect.equal(alpha, 1)
		expect.equal(scale, 1)
		alpha, scale = Motion.ring(0.5, 1)
		expect.near(alpha, 0.5, 1e-9)
		expect.truthy(scale > 1)
		alpha = Motion.ring(1, 1)
		expect.equal(alpha, 0)
	end)

	t.test("toward counts from one number to another", function()
		expect.equal(Motion.toward(100, 220, 0, 0.7), 100)
		expect.equal(Motion.toward(100, 220, 0.7, 0.7), 220)
		expect.equal(Motion.toward(100, 220, 9, 0.7), 220)
	end)
end
