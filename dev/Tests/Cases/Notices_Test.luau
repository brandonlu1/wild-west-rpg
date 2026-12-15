-- Tests for ReplicatedStorage.Shared.Notices.Queue: when each popup over the
-- HUD shows, the rules the "Notifications & popups" canvas checks
-- (check_notices.py), on a clock the test turns by hand.
return function(t)
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local Queue = require(ReplicatedStorage.Shared.Notices.Queue)
	local T = require(ReplicatedStorage.Shared.Notices.Times)
	local expect = t.expect

	-- moneyInFeed: PC shows money chips unless asked (its layout since 2026-12-14 has none).
	local function pc(moneyInFeed: boolean?)
		return Queue.new({ device = "pc", moneyInFeed = moneyInFeed == true, feedRows = 5, toastsShown = 2 })
	end

	local function phone()
		return Queue.new({ device = "phone", moneyInFeed = true, feedRows = 3, toastsShown = 2 })
	end

	-- The toasts showing at `now`, top to bottom, each with its xN when it has one.
	local function toastsAt(q, now: number, level: string?): string
		q:settle(now, level or "full")
		local out = {}
		for _, shown in q:shownToasts(now, level or "full") do
			local toast = shown.item
			table.insert(out, toast.text .. (if toast.count > 1 then ` x{toast.count}` else ""))
		end
		return table.concat(out, " | ")
	end

	local function rowsAt(q, now: number, level: string?): string
		q:settle(now, level or "full")
		local out = {}
		for _, shown in q:shownRows(now, level or "full") do
			table.insert(out, `+{shown.item.n} {shown.item.name}`)
		end
		return table.concat(out, " | ")
	end

	local function momentAt(q, now: number, level: string?): string?
		q:settle(now, level or "full")
		local m = q:currentMoment(now)
		if m == nil then
			return nil
		end
		return m.data.title .. (if m.compact then " (compact)" else "")
	end

	local function cardAt(q, now: number, kind: string?): string?
		q:settle(now, "full")
		local c = q:visibleCard(now, kind)
		return if c then c.data.text else nil
	end

	t.test("toasts: two at a time, newest on top, a third waits for a place", function()
		local q = pc()
		q:toast(0, "One", "plain", "pin")
		q:toast(0.1, "Two", "plain", "pin")
		q:toast(0.2, "Three", "plain", "pin")
		expect.equal(toastsAt(q, 0.3), "Two | One")
		-- the first goes at its life's end plus its fade; the third takes the free place
		local firstGone = T.toastIn + T.toastLife + T.toastFade
		expect.equal(toastsAt(q, firstGone + 0.01), "Three | Two")
	end)

	t.test("toasts: the same words again count up and stay longer", function()
		local q = pc()
		q:toast(0, "Bag full", "bad", "warn")
		expect.equal(toastsAt(q, 0.1), "Bag full")
		q:toast(2, "Bag full", "bad", "warn")
		expect.equal(toastsAt(q, 2.01), "Bag full x2")
		-- it would have gone at 3.9; the repeat keeps it for a whole life from 2
		expect.equal(toastsAt(q, T.toastIn + T.toastLife + T.toastFade + 0.1), "Bag full x2")
		expect.equal(toastsAt(q, 2 + T.toastLife + T.toastFade + 0.01), "")
	end)

	t.test("toasts: a keyed toast changes its words in place, so no stale count waits behind it", function()
		local q = pc()
		q:toast(0, "Wolf 4/6", "plain", "quest", "step wolves")
		q:toast(0.5, "Wolf 5/6", "plain", "quest", "step wolves")
		q:toast(1, "Quest done: tell the trapper", "good", "quest", "step wolves")
		expect.equal(toastsAt(q, 1.01, "quiet"), "Quest done: tell the trapper")
	end)

	t.test("toasts: with the HUD off only bad ones show", function()
		local q = pc()
		q:toast(0, "Sold: Lucky Horseshoe", "good", "coin")
		q:toast(0, "You need a Pick", "bad", "warn")
		expect.equal(toastsAt(q, 0.5, "off"), "You need a Pick")
		expect.equal(toastsAt(q, 0.5, "full"), "You need a Pick | Sold: Lucky Horseshoe")
	end)

	t.test("pick-ups: the same thing adds to its row, newest first, five at most", function()
		local q = pc()
		q:pickup(0, { key = "Wolf Pelt", kind = "item", name = "Wolf Pelt", item = "WolfPelt", n = 1 }, "full")
		q:pickup(0.5, { key = "Copper Ore", kind = "item", name = "Copper Ore", item = "CopperOre", n = 3 }, "full")
		q:pickup(1, { key = "Wolf Pelt", kind = "item", name = "Wolf Pelt", item = "WolfPelt", n = 1 }, "full")
		expect.equal(rowsAt(q, 1.01), "+3 Copper Ore | +2 Wolf Pelt")
		for i = 1, 6 do
			q:pickup(1 + i * 0.1, { key = `thing {i}`, kind = "item", name = `Thing {i}`, item = `Thing{i}`, n = 1 }, "full")
		end
		local rows = q:shownRows(1.7, "full")
		expect.equal(#rows, 5)
		expect.equal(rows[1].item.name, "Thing 6")
	end)

	t.test("pick-ups: a row leaves sooner with the HUD quiet", function()
		local q = pc()
		q:pickup(0, { key = "a", kind = "item", name = "A", item = "A", n = 1 }, "quiet")
		expect.equal(rowsAt(q, T.feedQuietLife + T.feedOut - 0.01, "quiet"), "+1 A")
		expect.equal(rowsAt(q, T.feedQuietLife + T.feedOut + 0.01, "quiet"), "")
	end)

	t.test("pick-ups: an item's row names its item, a money row none", function()
		local q = phone()
		expect.throws(function()
			q:pickup(0, { key = "a", kind = "item", name = "A", n = 1 }, "full")
		end)
		expect.throws(function()
			q:pickup(0, { key = "full a", kind = "full", name = "A", n = 1 }, "full")
		end)
		expect.throws(function()
			q:pickup(0, { key = "dollars", kind = "dollars", name = "Dollars", item = "A", n = 1 }, "full")
		end)
		local full = q:pickup(0, { key = "full a", kind = "full", name = "A", item = "A", n = 2 }, "full")
		expect.equal(full.item, "A")
		q:gain(0, "eagles", 5, "full", "Eagles")
		expect.equal(rowsAt(q, 0.1), "+5 Eagles | +2 A")
		local eagles = q:shownRows(0.1, "full")[1].item
		expect.equal(eagles.kind, "eagles")
		expect.equal(eagles.item, nil)
	end)

	t.test("gains add up while their chip shows, then start over", function()
		local q = pc()
		q:gain(0, "xp", 40, "full")
		q:gain(0.5, "xp", 40, "full")
		expect.equal(q.gains.xp.amount, 80)
		expect.equal(q.gains.xp.born, 0)
		q:gain(0.5 + T.xpLife + 0.01, "xp", 10, "full")
		expect.equal(q.gains.xp.amount, 10)
	end)

	t.test("money gains join the pick-ups where the HUD has no money chips", function()
		local q = phone()
		q:gain(0, "dollars", 120, "full", "Dollars")
		q:gain(0.2, "dollars", 30, "full", "Dollars")
		expect.equal(rowsAt(q, 0.3), "+150 Dollars")
		local chips = pc(false)
		chips:gain(0, "dollars", 120, "full", "Dollars")
		expect.equal(rowsAt(chips, 0.3), "")
		local noChips = pc(true)
		noChips:gain(0, "eagles", 5, "full", "Eagles")
		expect.equal(rowsAt(noChips, 0.3), "+5 Eagles")
		expect.throws(function()
			Queue.new({ device = "pc", feedRows = 5, toastsShown = 2 } :: any)
		end)
	end)

	t.test("moments: one at a time, a gap apart; compact in a fight or with the HUD quiet", function()
		local q = pc()
		q:moment(0, { title = "Level 13" })
		q:moment(0.1, { title = "Cactus Pete" })
		expect.equal(momentAt(q, 0.2), "Level 13")
		local secondStart = T.momentIn + T.momentHold + T.momentOut + T.momentGap
		expect.equal(momentAt(q, secondStart - 0.05), nil)
		expect.equal(momentAt(q, secondStart + 0.01), "Cactus Pete")
		local f = pc()
		f:setFight(0, true)
		f:moment(0, { title = "Level 14" })
		expect.equal(momentAt(f, 0.01), "Level 14 (compact)")
		local quiet = pc()
		quiet:moment(0, { title = "Level 15" })
		expect.equal(momentAt(quiet, 0.01, "quiet"), "Level 15 (compact)")
	end)

	t.test("phone: a big moment holds the toast lane; a toast under it shows the rest after", function()
		local moment = T.momentIn + T.momentHold + T.momentOut
		local life = T.toastIn + T.toastLife + T.toastFade
		local q = phone()
		q:toast(0, "One", "plain", "pin")
		expect.equal(toastsAt(q, 0.5), "One")
		q:moment(1, { title = "Level 13" })
		expect.equal(momentAt(q, 1.01), "Level 13")
		expect.truthy(q:laneCover(1.01))
		-- a repeat under the moment counts up but never cuts the wait short
		q:toast(1.5, "One", "plain", "pin")
		q:toast(2, "Two", "plain", "pin")
		expect.equal(toastsAt(q, 2.5), "One x2")
		expect.equal(toastsAt(q, life + 0.1), "One x2")
		expect.equal(toastsAt(q, 1 + moment + 0.01), "Two | One x2")
		expect.equal(toastsAt(q, life + moment - 0.05), "Two | One x2")
		expect.equal(toastsAt(q, life + moment + 0.05), "Two")
		expect.falsy(q:laneCover(1 + moment + 0.01))

		-- settled in one step, a toast that started first still waits under the moment
		local s = phone()
		s:toast(1, "Three", "plain", "pin")
		s:moment(1.01, { title = "Level 14" })
		expect.equal(toastsAt(s, 1 + life + 0.1), "Three")
		expect.equal(toastsAt(s, 1 + life + moment + 0.05), "")

		-- a compact moment leaves the lane open, and a PC's toasts sit elsewhere
		local f = phone()
		f:setFight(0, true)
		f:toast(0, "Four", "plain", "pin")
		f:moment(0.5, { title = "Level 15" })
		expect.equal(momentAt(f, 0.6), "Level 15 (compact)")
		expect.falsy(f:laneCover(0.6))
		expect.equal(toastsAt(f, life + 0.01), "")
		local p = pc()
		p:toast(0, "One", "plain", "pin")
		p:moment(1, { title = "Level 13" })
		p:toast(2, "Two", "plain", "pin")
		expect.equal(toastsAt(p, 2.01), "Two | One")
		expect.falsy(p:laneCover(2.01))
		expect.equal(toastsAt(p, life + 0.01), "Two")
	end)

	t.test("invites: one at a time; one left alone tucks away, and reopen gives them back in order", function()
		local q = pc()
		q:ask(0, { text = "Sam wants to trade." })
		q:ask(0.5, { text = "Rosa calls you out." })
		expect.equal(cardAt(q, 0.6, "ask"), "Sam wants to trade.")
		expect.equal(q:asksWaiting(), 1)
		-- Sam's tucks at 12 s; Rosa's comes after its tuck and the gap
		local rosaAt = T.askWait + T.tuck + T.cardGap
		expect.equal(cardAt(q, rosaAt + 0.01, "ask"), "Rosa calls you out.")
		expect.equal(#q:tucked(rosaAt + 0.01), 1)
		-- answered, Rosa's closes; nothing else waits
		expect.equal(q:answer(rosaAt + 1, true).answer, "yes")
		expect.equal(cardAt(q, rosaAt + 1 + T.askOut + 0.01, "ask"), nil)
		expect.equal(q:reopen(rosaAt + 2), 1)
		expect.equal(cardAt(q, rosaAt + 2.01, "ask"), "Sam wants to trade.")
		expect.equal(#q:tucked(rosaAt + 2.01), 0)
	end)

	t.test("phone: the card hides the pick-ups; a fight tucks the invite away and holds the lane", function()
		local q = phone()
		q:pickup(0, { key = "a", kind = "item", name = "A", item = "A", n = 1 }, "full")
		q:ask(0, { text = "Eli wants you in their posse." })
		q:toast(0.1, "One", "plain", "pin")
		q:toast(0.2, "Two", "plain", "pin")
		q:settle(0.5, "full")
		expect.truthy(q:cardOverFeed(0.5))
		expect.equal(rowsAt(q, 0.5), "") -- the card sits where the pick-ups go
		expect.equal(toastsAt(q, 0.5), "Two | One") -- and leaves the toasts alone
		q:setFight(1, true)
		q:settle(1 + T.tuck + 0.01, "full")
		expect.equal(#q:tucked(1 + T.tuck + 0.01), 1)
		q:event(2, { text = "Star-fall" })
		expect.equal(cardAt(q, 3), nil) -- the lane waits out the fight
		q:setFight(4, false)
		expect.equal(cardAt(q, 4.01), "Star-fall")
	end)

	t.test("PC: a fight closes the world event and holds the next; invites keep their place", function()
		local q = pc()
		q:event(0, { text = "Star-fall" })
		q:ask(0, { text = "Sam wants to trade." })
		expect.equal(cardAt(q, 0.1, "event"), "Star-fall")
		expect.equal(cardAt(q, 0.1, "ask"), "Sam wants to trade.")
		q:setFight(1, true)
		expect.equal(cardAt(q, 1 + T.eventOut + 0.01, "event"), nil)
		expect.equal(cardAt(q, 1 + T.eventOut + 0.01, "ask"), "Sam wants to trade.")
		q:event(2, { text = "Gold rush" })
		expect.equal(cardAt(q, 5, "event"), nil)
		q:setFight(6, false)
		expect.equal(cardAt(q, 6.01, "event"), "Gold rush")
	end)

	t.test("a world event waits for every moment ahead of it", function()
		local q = pc()
		q:moment(0, { title = "Level 13" })
		q:event(0.1, { text = "Star-fall" })
		local free = T.momentIn + T.momentHold + T.momentOut + T.momentGap
		expect.equal(cardAt(q, free - 0.05, "event"), nil)
		expect.equal(cardAt(q, free + 0.01, "event"), "Star-fall")
	end)

	t.test("M marks the event showing, once", function()
		local q = pc()
		q:event(0, { text = "Star-fall" })
		q:settle(0.5, "full")
		expect.equal(q:markEvent(0.5).answer, "mapped")
		expect.equal(q:markEvent(0.6), nil)
	end)

	t.test("the window holds everything behind it, until a gap after it closes", function()
		local q = pc()
		q:openWindow(0, { item = "Lucky Horseshoe" })
		q:toast(0.2, "Sold: Lucky Horseshoe", "good", "coin")
		q:moment(0.3, { title = "Level 13" })
		q:ask(0.4, { text = "Sam wants to trade." })
		expect.equal(toastsAt(q, 1), "")
		expect.equal(momentAt(q, 1), nil)
		expect.equal(cardAt(q, 1, "ask"), nil)
		expect.truthy(q:closeWindow(2, "sell"))
		expect.falsy(q:closeWindow(2.1, "sell"))
		expect.equal(toastsAt(q, 2 + T.momentGap - 0.01), "")
		expect.equal(toastsAt(q, 2 + T.momentGap + 0.01), "Sold: Lucky Horseshoe")
		expect.equal(momentAt(q, 2 + T.momentGap + 0.01), "Level 13")
		expect.equal(cardAt(q, 2 + T.momentGap + 0.01, "ask"), "Sam wants to trade.")
	end)

	t.test("what started before the window keeps going under it", function()
		local q = pc()
		q:toast(0, "One", "plain", "pin")
		q:openWindow(0.5, { item = "x" })
		expect.equal(toastsAt(q, 1), "One")
	end)

	t.test("a second window takes the open one's place", function()
		local q = pc()
		local first = q:openWindow(0, { item = "a" })
		local second = q:openWindow(1, { item = "b" })
		expect.truthy(first == second)
		expect.equal(second.data.item, "b")
		expect.truthy(q:windowOpen())
	end)

	t.test("Y answers only an invite that shows, not one tucked away", function()
		local q = pc()
		q:ask(0, { text = "Sam wants to trade." })
		q:settle(T.askWait + 0.01, "full")
		expect.equal(q:answer(T.askWait + 0.01, true), nil)
	end)

	t.test("withdrawn invites leave: waiting ones go, a showing one closes, tucked ones go", function()
		local q = pc()
		q:ask(0, { text = "a", token = "1" })
		q:ask(0, { text = "b", token = "2" })
		q:settle(0.1, "full")
		expect.equal(q:withdraw(0.1, function(c)
			return c.data.token == "2"
		end), 1)
		expect.equal(q:asksWaiting(), 0)
		expect.equal(q:withdraw(0.2, function(c)
			return c.data.token == "1"
		end), 1)
		expect.equal(q:visibleCard(0.2, "ask").answer, "gone")
		local r = pc()
		r:ask(0, { text = "c", token = "3" })
		r:settle(T.askWait + T.tuck + 0.01, "full")
		expect.equal(#r:tucked(T.askWait + T.tuck + 0.01), 1)
		r:withdraw(T.askWait + 1, function()
			return true
		end)
		expect.equal(#r:tucked(T.askWait + T.tuck + 1), 0)
	end)

	t.test("a tone or a gain kind sent from elsewhere is one the popups can draw", function()
		for _, tone in { "plain", "good", "gift", "bad" } do
			expect.truthy(Queue.isTone(tone))
		end
		for _, kind in { "xp", "dollars", "eagles" } do
			expect.truthy(Queue.isGainKind(kind))
		end
		for _, wrong in { "warn", "Good", "", 1, false } do
			expect.falsy(Queue.isTone(wrong))
			expect.falsy(Queue.isGainKind(wrong))
		end
		expect.falsy(Queue.isTone(nil))
		expect.falsy(Queue.isGainKind(nil))
	end)

	t.test("many at once, then the queue rests and keeps nothing it doesn't need", function()
		for _, q in { pc(), phone() } do
			q:moment(0, { title = "Cactus Pete" })
			q:moment(0, { title = "Level 13" })
			q:toast(0, "Eli sent you 2 Field Tonic", "gift", "gift")
			q:toast(0, "You need a Pick", "bad", "warn")
			q:ask(0, { text = "Sam wants to trade." })
			q:event(0, { text = "Star-fall" })
			q:pickup(0, { key = "Wolf Pelt", kind = "item", name = "Wolf Pelt", item = "WolfPelt", n = 1 }, "full")
			q:gain(0, "xp", 40, "full")
			q:gain(0, "dollars", 120, "full", "Dollars")
			for now = 0, 60, 0.05 do
				q:settle(now, "full")
			end
			expect.falsy(q:busy(60))
			expect.equal(#q.toasts + #q.moments + #q.feed, 0)
			expect.equal(#q:tucked(60), 1) -- the invite nobody answered waits in the Inventory button
		end
	end)
end
