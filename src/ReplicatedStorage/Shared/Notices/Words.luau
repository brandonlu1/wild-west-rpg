--!strict
--[[
	Notices.Words: what the popups say, in one place (the "Popups, restyled
	from the shell" canvas's words). Short, no full stops on one-line notes.

	  Moment builders (the server sends these through UiBridge.moment):
	    Words.levelUp(level, reward)      "Level up" / "Level 13" + what it gave
	    Words.skillUp(name, level, free)  a trade's level ("Mining 4") and its points to spend
	    Words.questDone(title, paid, item?)       "Quest complete" + its pay
	    Words.rewardsFor(paid)                     what something paid, as rewards
	    Words.discovered(place)                    a place found
	    Words.renown(renown, what?)
	    Words.newFind(key, name)                   an item risen on the stage
	  Words.check(moment)  whether a moment (from the server) can be drawn, and why not
	  Words.checkEvent(event)  the same for a world event's card (Words.Event)
	  Words.ASKS        the invite popups' cards, by Shared/Screens popup id
	  Words.askWhat(what)  "Wants to trade." -> "wants to trade"
	  Words.waitingForRoom(n, name)  "Gold Ore waits for room" (the bag was full)
	  Words.sellFor(price)       "Sell for $80"
	  Words.itemLevel(level, short)  "Level 10", or "Lv 10"
	  Words.money(n)    "1,250"

	A moment is the menu's window, small, in one of three looks: "banner" (a
	kicker over a big title, the window's line, then up to MOST_REWARDS
	rewards or a line), "reward" (the same with "Rewards" over them and the
	reward item's render in a tile) and "find" (an item's render on the
	stage, its name and rarity).
]]

local Words = {}

export type Tone = "plain" | "gold" | "steel" | "heart"
-- One thing a moment gave: its icon (none for XP), what it is ("Max health"), how much ("+15").
export type Reward = { icon: string?, label: string, value: string, tone: Tone? }
export type Look = "banner" | "reward" | "find"
-- `item` is a Tables/Items key: a reward look's item, or a find.
export type Moment = {
	look: Look,
	kicker: string,
	title: string,
	sub: string?, -- under the line when there are no rewards
	label: string?, -- over the rewards ("Rewards")
	rewards: { Reward }?,
	item: string?,
}

-- A world event's card: `item` (a Tables/Items key) on its stage, else `icon` (an atlas
-- name); `mapped` is the toast once it's marked on the map, `place` the Places key it marks.
export type Event = {
	kicker: string,
	title: string,
	sub: string,
	item: string?,
	icon: string?,
	mapped: string?,
	place: string?,
}

Words.LOOKS = table.freeze({ "banner", "reward", "find" }) :: { Look }

-- More rewards than this on one card read as noise; the rest stay in the bag and on the HUD.
Words.MOST_REWARDS = 3

Words.DOLLARS = "Dollars"
Words.EAGLES = "Eagles"
Words.MONEY = "Money"
Words.XP = "XP"
Words.BAG_FULL = "Bag full"
Words.ACCEPT = "Accept"
Words.DECLINE = "Decline"
Words.MARK_ON_MAP = "Mark on map"
Words.REWARDS = "Rewards"
Words.IN_YOUR_BAG = "In your bag"
Words.SELL_ITEM = "Sell item"
Words.KEEP = "Keep"
Words.YOU_GET = "You get"
-- Between facts on one line: "Epic · Pistol · Level 10".
Words.SEP = " · "

-- The invites (Shared/Screens/Popups' invite popups) as cards that wait: their label, icon and
-- what a yes says once the server takes it ({from} is who asked).
export type Ask = { label: string, icon: string, yes: string }
Words.ASKS = table.freeze({
	TradeRequest = table.freeze({ label = "Trade", icon = "trade", yes = "Trading with {from}" }),
	DuelChallenge = table.freeze({ label = "Duel", icon = "revolver", yes = "Duel set with {from}" }),
	PosseInvite = table.freeze({ label = "Posse", icon = "posse", yes = "You joined {from}'s posse" }),
	GangInvite = table.freeze({ label = "Gang", icon = "posse", yes = "You joined {from}'s gang" }),
}) :: { [string]: Ask }

-- 1250 -> "1,250"
function Words.money(n: number): string
	local whole = tostring(math.floor(math.abs(n) + 0.5))
	local grouped = string.reverse((string.gsub(string.reverse(whole), "(%d%d%d)", "%1,")))
	grouped = string.gsub(grouped, "^,", "")
	return if n < 0 then "-" .. grouped else grouped
end

local function plural(n: number, one: string, many: string): string
	return if n == 1 then one else many
end

local function reward(icon: string?, label: string, value: string, tone: Tone?): Reward
	return { icon = icon, label = label, value = value, tone = tone }
end

-- "{from}" filled in.
function Words.fill(template: string, from: string): string
	return (string.gsub(template, "{from}", function()
		return from
	end))
end

-- A pick-up the bag had no room for waits in overflow, as the bag says ("waiting for room"):
-- "Gold Ore waits for room", "3 Gold Ore wait for room".
function Words.waitingForRoom(n: number, name: string): string
	if n == 1 then
		return `{name} waits for room`
	end
	return `{Words.money(n)} {name} wait for room`
end

-- The sell window's yes: "Sell for $80".
function Words.sellFor(price: number): string
	return `Sell for ${Words.money(price)}`
end

-- An item's level: "Level 10", or "Lv 10" where room is short (a phone's window).
function Words.itemLevel(level: number, short: boolean): string
	return `{if short then "Lv" else "Level"} {level}`
end

-- An invite's line under the asker's name: "Wants to trade." -> "wants to trade".
function Words.askWhat(what: string): string
	local lower = string.gsub(what, "^%u", string.lower)
	return (string.gsub(lower, "%.$", ""))
end

export type LevelReward = { points: number, health: number, eagles: number }

function Words.levelUp(level: number, gave: LevelReward): Moment
	local rewards: { Reward } = {}
	if gave.health > 0 then
		table.insert(rewards, reward("heart", "Max health", `+{gave.health}`, "heart"))
	end
	if gave.points > 0 then
		table.insert(rewards, reward("skills", plural(gave.points, "Skill point", "Skill points"), `+{gave.points}`, "gold"))
	end
	if gave.eagles > 0 then
		table.insert(rewards, reward("eagle", Words.EAGLES, `+{Words.money(gave.eagles)}`, "steel"))
	end
	return { look = "banner", kicker = "Level up", title = `Level {level}`, rewards = rewards }
end

-- A trade's level: `free` is how many of its points wait to be spent (at its station). It says
-- the total, not a gain: one award can climb several levels and its listeners hear only the last.
function Words.skillUp(name: string, level: number, free: number): Moment
	local sub = if free > 0 then `{free} {string.lower(name)} {plural(free, "point", "points")} to spend` else nil
	return { look = "banner", kicker = "Skill up", title = `{name} {level}`, sub = sub }
end

export type Paid = { xp: number?, dollars: number?, eagles: number? }

-- What something paid as a moment's rewards: money, then XP, then Eagles.
function Words.rewardsFor(paid: Paid): { Reward }
	local rewards: { Reward } = {}
	if paid.dollars and paid.dollars > 0 then
		table.insert(rewards, reward("coin", Words.MONEY, `+${Words.money(paid.dollars)}`, "gold"))
	end
	if paid.xp and paid.xp > 0 then
		table.insert(rewards, reward(nil, Words.XP, `+{Words.money(paid.xp)}`))
	end
	if paid.eagles and paid.eagles > 0 then
		table.insert(rewards, reward("eagle", Words.EAGLES, `+{Words.money(paid.eagles)}`, "steel"))
	end
	return rewards
end

-- A quest handed in: `paid` is what it paid, `item` the item it gave (a Tables/Items key), shown
-- in its tile beside the rest; without one, the rest fill the banner's row.
function Words.questDone(title: string, paid: Paid, item: string?): Moment
	local rewards = Words.rewardsFor(paid)
	if item == nil then
		return { look = "banner", kicker = "Quest complete", title = title, rewards = rewards }
	end
	return { look = "reward", kicker = "Quest complete", title = title, label = Words.REWARDS, rewards = rewards, item = item }
end

function Words.discovered(place: string): Moment
	return { look = "banner", kicker = "Discovered", title = place, sub = "A new place on your map" }
end

-- Renown past the level cap; `what` names a reward it paid.
function Words.renown(renown: number, what: string?): Moment
	return { look = "banner", kicker = "Renown", title = `Renown {renown}`, sub = what }
end

-- The first of an item worth showing off, risen on the stage: its Tables/Items key and name.
function Words.newFind(key: string, name: string): Moment
	return { look = "find", kicker = "New find", title = name, item = key }
end

local function isText(v: any): boolean
	return type(v) == "string" and v ~= ""
end

-- Whether `m` is a Moment the popups can draw; if not, what is wrong with it.
function Words.check(m: any): (boolean, string?)
	if type(m) ~= "table" then
		return false, "not a table"
	end
	if not table.find(Words.LOOKS, m.look) then
		return false, `look '{tostring(m.look)}' is not one of {table.concat(Words.LOOKS, ", ")}`
	end
	if not isText(m.kicker) or not isText(m.title) then
		return false, "needs a kicker and a title"
	end
	for _, field in { "sub", "label", "item" } do
		if m[field] ~= nil and type(m[field]) ~= "string" then
			return false, `{field} must be a string`
		end
	end
	if (m.look == "reward" or m.look == "find") and not isText(m.item) then
		return false, `a {m.look} look needs an item key`
	end
	if m.rewards ~= nil then
		if type(m.rewards) ~= "table" then
			return false, "rewards must be a list"
		end
		for i, r in m.rewards do
			if type(r) ~= "table" or not isText(r.label) or not isText(r.value) then
				return false, `reward {i} needs a label and a value`
			end
			if r.icon ~= nil and type(r.icon) ~= "string" then
				return false, `reward {i}'s icon must be a string`
			end
			if r.tone ~= nil and r.tone ~= "plain" and r.tone ~= "gold" and r.tone ~= "steel" and r.tone ~= "heart" then
				return false, `reward {i}'s tone '{tostring(r.tone)}' is unknown`
			end
		end
	end
	return true, nil
end

-- Whether a world event (from a backend) can be drawn, and why not.
function Words.checkEvent(e: any): (boolean, string?)
	if type(e) ~= "table" then
		return false, "not a table"
	end
	if not isText(e.kicker) or not isText(e.title) or not isText(e.sub) then
		return false, "needs a kicker, a title and a sub"
	end
	for _, field in { "item", "icon", "mapped", "place" } do
		if e[field] ~= nil and type(e[field]) ~= "string" then
			return false, `{field} must be a string`
		end
	end
	return true, nil
end

return table.freeze(Words)
