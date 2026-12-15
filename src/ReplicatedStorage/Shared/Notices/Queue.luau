--!strict
--[[
	Notices.Queue: when each popup over the HUD shows, as worked out on the
	"Notifications & popups" canvas (user, 2026-12-14: "sure build these").
	Pure rules on a clock the caller passes in (seconds), so the client draws
	from it every frame and tests run it outside Studio.

	  moments  one at a time, Times.momentGap apart; compact (one glass line)
	           when it starts in a fight or with the HUD quiet or off
	  toasts   `toastsShown` at most, newest on top; the same words again while
	           one still shows count up on it (x2) and keep it longer; a keyed
	           toast (one quest step's count) changes its words in place
	  pick-ups the same key again while its row shows adds to that row
	  gains    XP, dollars and Eagles gained close together add up on one chip;
	           where the HUD has no money chips (moneyInFeed: phones, and PC
	           since the minimap took its top right) money joins the pick-ups
	  asks     invites, one at a time; one left alone for Times.askWait tucks
	           into the Inventory button until reopen() gives them back in order
	  events   world events wait out a fight and every moment ahead of them; a
	           fight closes one that shows
	  window   a window (the sell confirm) holds every toast, moment and card
	           that would start while it is open, until Times.momentGap after
	           it closes

	Each item gets its start the first time its turn comes and keeps it;
	nothing starts in the future, so a window or a fight that turns up later
	still holds what hasn't begun. On a phone asks and events share one card
	lane, which also waits out fights (its card would sit over the target's
	bar); the card shows where the pick-ups go, so they hide under it. A
	phone's big moment (not compact) covers its toast lane: a toast waits for
	it to end, and one showing when it starts waits under it, its life made
	longer by the moment's length, so it shows the rest after.
	Call settle(now, hudLevel) before reading, every frame while busy().
]]

local T = require(script.Parent.Times)

local Queue = {}
Queue.__index = Queue

local TRIM_AFTER = 2 -- seconds a finished entry is kept before it goes

export type Device = "pc" | "phone"
export type HudLevel = "full" | "quiet" | "off"
export type Tone = "plain" | "good" | "gift" | "bad"
export type GainKind = "xp" | "dollars" | "eagles"
export type CardKind = "ask" | "event"

export type Toast = {
	id: number,
	key: string?,
	at: number,
	start: number?,
	text: string,
	tone: Tone,
	icon: string,
	count: number,
	lifeEnd: number?, -- set when the same words come again while it shows
	bumpAt: number?,
	slot: number?,
}

export type Moment = { id: number, at: number, start: number?, compact: boolean, data: any }

export type Card = {
	id: number,
	kind: CardKind,
	data: any,
	at: number,
	start: number?,
	closedAt: number?,
	answer: string?, -- "yes", "no", "mapped" or "gone" (taken back by the server)
	tuckAt: number?,
	reopened: boolean,
}

-- One pick-up row: an item, money (phones), or an item the bag had no room for ("full").
export type PickupKind = "item" | "full" | "dollars" | "eagles"
-- `key` merges rows; `item` is the Tables/Items row shown (none for money).
export type Pickup = { key: string, kind: PickupKind, name: string, item: string?, n: number }
export type Row = Pickup & { id: number, at: number, born: number, bumpAt: number?, slot: number }

export type Gain = { amount: number, at: number, born: number }

export type Window = { at: number, closedAt: number?, answer: string?, data: any }

export type Shown<X> = { item: X, rank: number }

type QueueData = {
	device: Device,
	moneyInFeed: boolean,
	feedRows: number,
	toastsShown: number,
	seq: number,
	fight: boolean,
	fightEnd: number?,
	toasts: { Toast },
	moments: { Moment },
	cards: { Card },
	feed: { Row },
	gains: { [GainKind]: Gain },
	window: Window?,
}
export type Queue = typeof(setmetatable({} :: QueueData, Queue))

export type Options = { device: Device, moneyInFeed: boolean, feedRows: number, toastsShown: number }

function Queue.new(options: Options): Queue
	assert(options.device == "pc" or options.device == "phone", `Notices.Queue: no device '{options.device}'`)
	assert(type(options.moneyInFeed) == "boolean", "Notices.Queue: say whether money joins the pick-ups (moneyInFeed)")
	assert(options.feedRows >= 1 and options.toastsShown >= 1, "Notices.Queue: needs a row and a toast at least")
	local self: QueueData = {
		device = options.device,
		moneyInFeed = options.moneyInFeed,
		feedRows = options.feedRows,
		toastsShown = options.toastsShown,
		seq = 0,
		fight = false,
		fightEnd = nil,
		toasts = {},
		moments = {},
		cards = {},
		feed = {},
		gains = {},
		window = nil,
	}
	return setmetatable(self, Queue)
end

-- Lengths ---------------------------------------------------------------------------

function Queue.momentLength(m: Moment): number
	if m.compact then
		return T.compactIn + T.compactHold + T.compactOut
	end
	return T.momentIn + T.momentHold + T.momentOut
end

function Queue.feedLife(level: HudLevel): number
	return if level == "full" then T.feedLife else T.feedQuietLife
end

-- When a started toast's life ends: made longer by repeats and by waiting under a moment.
local function lifeEnd(t: Toast): number
	return t.lifeEnd or (t.start :: number) + T.toastIn + T.toastLife
end

-- When a started toast is gone: its life, then its fade.
function Queue.toastEnd(t: Toast): number
	return lifeEnd(t) + T.toastFade
end

local function cardLength(c: Card): number
	if c.kind == "event" then
		return T.eventIn + T.eventHold + T.eventOut
	end
	return T.askWait + T.tuck
end

function Queue.cardEnd(c: Card): number
	if c.closedAt ~= nil then
		return c.closedAt + (if c.kind == "event" then T.eventOut else T.askOut)
	end
	if c.tuckAt ~= nil then
		return c.tuckAt + T.tuck
	end
	return (c.start :: number) + cardLength(c)
end

-- The lowest slot no live item holds (`live` maps each held slot to the oldest id in it); with
-- every slot held, the oldest item's, which is long out of sight.
local function freeSlot(live: { [number]: number }, size: number): number
	for slot = 1, size do
		if live[slot] == nil then
			return slot
		end
	end
	local oldestSlot, oldestId = 1, math.huge
	for slot, id in live do
		if id < oldestId then
			oldestSlot, oldestId = slot, id
		end
	end
	return oldestSlot
end

local function hold(live: { [number]: number }, slot: number?, id: number)
	if slot ~= nil then
		live[slot] = math.min(live[slot] or math.huge, id)
	end
end

-- The first start at or after `at` where `length` fits between the busy spans (sorted by start).
local function fit(busy: { { number } }, at: number, length: number): number
	local t = at
	for _, span in busy do
		if t < span[2] and span[1] < t + length then
			t = span[2]
		end
	end
	return t
end

-- What happens ------------------------------------------------------------------------

function Queue.nextId(self: Queue): number
	self.seq += 1
	return self.seq
end

-- Whether `tone` names a toast's tone: the check for one that came from another script.
function Queue.isTone(tone: any): boolean
	return tone == "plain" or tone == "good" or tone == "gift" or tone == "bad"
end

-- Returns the toast the words landed on (a repeat lands on the one showing).
function Queue.toast(self: Queue, now: number, text: string, tone: Tone, icon: string, key: string?): Toast
	for _, t in self.toasts do
		local alive = t.start == nil or now < Queue.toastEnd(t) - T.toastFade
		local same = if key then t.key == key else (t.key == nil and t.text == text)
		if alive and same then
			if key then
				t.text, t.tone, t.icon = text, tone, icon
			else
				t.count += 1
			end
			if t.start ~= nil then
				t.lifeEnd = math.max(lifeEnd(t), now + T.toastLife)
				t.bumpAt = now
			end
			return t
		end
	end
	local t: Toast = {
		id = self:nextId(),
		key = key,
		at = now,
		start = nil,
		text = text,
		tone = tone,
		icon = icon,
		count = 1,
		lifeEnd = nil,
		bumpAt = nil,
		slot = nil,
	}
	table.insert(self.toasts, t)
	return t
end

function Queue.moment(self: Queue, now: number, data: any): Moment
	local m: Moment = { id = self:nextId(), at = now, start = nil, compact = false, data = data }
	table.insert(self.moments, m)
	return m
end

local function addCard(self: Queue, now: number, kind: CardKind, data: any): Card
	local c: Card = {
		id = self:nextId(),
		kind = kind,
		data = data,
		at = now,
		start = nil,
		closedAt = nil,
		answer = nil,
		tuckAt = nil,
		reopened = false,
	}
	table.insert(self.cards, c)
	return c
end

function Queue.ask(self: Queue, now: number, data: any): Card
	return addCard(self, now, "ask", data)
end

function Queue.event(self: Queue, now: number, data: any): Card
	return addCard(self, now, "event", data)
end

-- A pick-up: the same key while its row still shows adds to that row.
function Queue.pickup(self: Queue, now: number, pickup: Pickup, level: HudLevel): Row
	local money = pickup.kind == "dollars" or pickup.kind == "eagles"
	assert(money == (pickup.item == nil), `Notices.Queue: a '{pickup.kind}' pick-up names an item unless it's money`)
	local life = Queue.feedLife(level)
	for _, r in self.feed do
		if r.key == pickup.key and now - r.at < life then
			r.n += pickup.n
			r.at = now
			r.bumpAt = now
			return r
		end
	end
	local live: { [number]: number } = {}
	for _, r in self.feed do
		if now - r.at < life + T.feedOut then
			hold(live, r.slot, r.id)
		end
	end
	local row: Row = {
		key = pickup.key,
		kind = pickup.kind,
		name = pickup.name,
		item = pickup.item,
		n = pickup.n,
		id = self:nextId(),
		at = now,
		born = now,
		bumpAt = nil,
		slot = freeSlot(live, self.feedRows),
	}
	table.insert(self.feed, row)
	return row
end

-- Whether `kind` names a gain: the check for one that came over the network.
function Queue.isGainKind(kind: any): boolean
	return kind == "xp" or kind == "dollars" or kind == "eagles"
end

-- XP or money gained: close together they add up on one chip. `words` names money's pick-up row.
function Queue.gain(self: Queue, now: number, kind: GainKind, amount: number, level: HudLevel, words: string?)
	assert(amount > 0, "Notices.Queue: a gain is more than nothing")
	local last = self.gains[kind]
	local merging = last ~= nil and now - last.at < (if kind == "xp" then T.xpLife else T.chipLife)
	self.gains[kind] = {
		amount = (if merging and last then last.amount else 0) + amount,
		at = now,
		born = if merging and last then last.born else now,
	}
	if kind ~= "xp" and self.moneyInFeed then
		self:pickup(now, {
			key = kind,
			kind = if kind == "dollars" then "dollars" else "eagles",
			name = words or "",
			n = amount,
		}, level)
	end
end

-- A window opens; another while one is open takes its place.
function Queue.openWindow(self: Queue, now: number, data: any): Window
	local open = self.window
	if open and open.closedAt == nil then
		open.data = data
		return open
	end
	local w: Window = { at = now, closedAt = nil, answer = nil, data = data }
	self.window = w
	return w
end

function Queue.closeWindow(self: Queue, now: number, answer: string): Window?
	local w = self.window
	if w == nil or w.closedAt ~= nil then
		return nil
	end
	w.closedAt = now
	w.answer = answer
	return w
end

function Queue.windowOpen(self: Queue): boolean
	return self.window ~= nil and (self.window :: Window).closedAt == nil
end

-- A card showing now (of `kind`, or either).
function Queue.visibleCard(self: Queue, now: number, kind: CardKind?): Card?
	for _, c in self.cards do
		if (kind == nil or c.kind == kind) and c.start ~= nil and c.start <= now and now < Queue.cardEnd(c) then
			return c
		end
	end
	return nil
end

-- A fight starts or ends. Starting, it closes a world event that shows (the boss bar takes its
-- place) and on a phone tucks away an invite that shows.
function Queue.setFight(self: Queue, now: number, on: boolean)
	if on == self.fight then
		return
	end
	self.fight = on
	if not on then
		self.fightEnd = now
		return
	end
	local event = self:visibleCard(now, "event")
	if event and event.closedAt == nil then
		event.closedAt = now
	end
	if self.device == "phone" then
		local ask = self:visibleCard(now, "ask")
		if ask and ask.closedAt == nil and ask.tuckAt == nil then
			ask.tuckAt = now
		end
	end
end

-- The invite showing, answered (Y or N). Returns it, or nil when none is up to answer.
function Queue.answer(self: Queue, now: number, yes: boolean): Card?
	local c = self:visibleCard(now, "ask")
	if c == nil or c.closedAt ~= nil or c.tuckAt ~= nil then
		return nil
	end
	c.closedAt = now
	c.answer = if yes then "yes" else "no"
	return c
end

-- The world event showing, marked on the map (M). Returns it, or nil.
function Queue.markEvent(self: Queue, now: number): Card?
	local c = self:visibleCard(now, "event")
	if c == nil or c.closedAt ~= nil then
		return nil
	end
	c.closedAt = now
	c.answer = "mapped"
	return c
end

-- The asks tucked into the Inventory button, oldest first.
function Queue.tucked(self: Queue, now: number): { Card }
	local out = {}
	for _, c in self.cards do
		if c.kind == "ask" and c.tuckAt ~= nil and c.tuckAt + T.tuck <= now and not c.reopened then
			table.insert(out, c)
		end
	end
	return out
end

-- The Inventory button gives the tucked asks back, in the order they came. Returns how many.
function Queue.reopen(self: Queue, now: number): number
	local given = 0
	for _, c in table.clone(self.cards) do
		if c.kind == "ask" and c.tuckAt ~= nil and c.tuckAt <= now and not c.reopened then
			c.reopened = true
			addCard(self, now, "ask", c.data)
			given += 1
		end
	end
	return given
end

-- The server took cards back (an invite withdrawn): waiting or tucked ones go, a showing one closes.
function Queue.withdraw(self: Queue, now: number, matches: (Card) -> boolean): number
	local taken = 0
	for i = #self.cards, 1, -1 do
		local c = self.cards[i]
		if not matches(c) or c.closedAt ~= nil or c.reopened then
			continue
		end
		taken += 1
		local showing = c.start ~= nil and c.start <= now and c.tuckAt == nil
		if showing then
			c.closedAt = now
			c.answer = "gone"
		else
			table.remove(self.cards, i)
		end
	end
	return taken
end

-- Turns ------------------------------------------------------------------------------

-- A window holds everything behind it: what would start while it's open starts after it.
function Queue.pastWindow(self: Queue, at: number): number?
	local w = self.window
	if w == nil or w.at > at then
		return at
	end
	if w.closedAt == nil then
		return nil
	end
	return math.max(at, w.closedAt + T.momentGap)
end

-- Whether `m` is a phone's big moment, over the toast lane while it plays.
local function coversLane(self: Queue, m: Moment): boolean
	return self.device == "phone" and m.start ~= nil and not m.compact
end

-- The first time at or after `at` that no big moment covers a phone's toast lane (moments
-- are in start order, a gap apart).
local function pastLaneCover(self: Queue, at: number): number
	local t = at
	for _, m in self.moments do
		if coversLane(self, m) then
			local start = m.start :: number
			local ends = start + Queue.momentLength(m)
			if start <= t and t < ends then
				t = ends
			end
		end
	end
	return t
end

-- A toast showing (not yet fading) when a big moment starts waits under it for its length.
local function waitUnder(t: Toast, m: Moment)
	local start = m.start :: number
	if (t.start :: number) < start and start < lifeEnd(t) then
		t.lifeEnd = lifeEnd(t) + Queue.momentLength(m)
	end
end

local function settleMoments(self: Queue, now: number, level: HudLevel)
	local free = -math.huge
	for _, m in self.moments do
		if m.start == nil then
			local at = self:pastWindow(math.max(m.at, free))
			if at == nil or at > now then
				break
			end
			m.start = at
			m.compact = self.fight or level ~= "full"
			if coversLane(self, m) then
				for _, t in self.toasts do
					if t.start ~= nil then
						waitUnder(t, m)
					end
				end
			end
		end
		free = (m.start :: number) + Queue.momentLength(m) + T.momentGap
	end
end

local function byStart(a: { number }, b: { number }): boolean
	return a[1] < b[1]
end

local function settleCards(self: Queue, now: number)
	local momentSpans = {}
	for _, m in self.moments do
		if m.start ~= nil then
			table.insert(momentSpans, { m.start, m.start + Queue.momentLength(m) + T.momentGap })
		end
	end
	local lanes: { { Card } }
	if self.device == "phone" then
		lanes = { self.cards }
	else
		local asks, events = {}, {}
		for _, c in self.cards do
			table.insert(if c.kind == "ask" then asks else events, c)
		end
		lanes = { asks, events }
	end
	for _, lane in lanes do
		local taken = {}
		for _, c in lane do
			if c.start ~= nil then
				table.insert(taken, { c.start, Queue.cardEnd(c) + T.cardGap })
			end
		end
		for _, c in lane do
			if c.start ~= nil then
				continue
			end
			local at = self:pastWindow(c.at)
			if at == nil then
				continue
			end
			if c.kind == "event" or self.device == "phone" then
				if self.fight then
					continue
				end
				at = math.max(at, self.fightEnd or -math.huge)
			end
			local busy = table.clone(taken)
			if c.kind == "event" then
				local momentAhead = false
				for _, m in self.moments do
					if m.start == nil and m.at <= at then
						momentAhead = true
						break
					end
				end
				if momentAhead then
					continue
				end
				table.move(momentSpans, 1, #momentSpans, #busy + 1, busy)
			end
			table.sort(busy, byStart)
			at = fit(busy, at, cardLength(c) + T.cardGap)
			if at > now then
				continue
			end
			c.start = at
			table.insert(taken, { at, Queue.cardEnd(c) + T.cardGap })
		end
	end
	-- An invite nobody answers tucks itself away; no timer is ever shown.
	for _, c in self.cards do
		if c.kind == "ask" and c.start ~= nil and c.closedAt == nil and c.tuckAt == nil and c.start + T.askWait <= now then
			c.tuckAt = c.start + T.askWait
		end
	end
end

local function settleToasts(self: Queue, now: number)
	for _, t in self.toasts do
		if t.start ~= nil then
			continue
		end
		local from = self:pastWindow(t.at)
		if from == nil then
			break -- the window holds the toasts too, and they keep their order
		end
		local ends = {}
		for _, o in self.toasts do
			if o.start ~= nil and Queue.toastEnd(o) > from then
				table.insert(ends, Queue.toastEnd(o))
			end
		end
		table.sort(ends)
		local placed = if #ends >= self.toastsShown then math.max(from, ends[#ends - self.toastsShown + 1]) else from
		-- Later only frees more places, so the lane's cover can push it on.
		local at = pastLaneCover(self, placed)
		if at > now then
			break
		end
		t.start = at
		-- A moment settled in the same step may have started after it.
		for _, m in self.moments do
			if coversLane(self, m) then
				waitUnder(t, m)
			end
		end
		local live: { [number]: number } = {}
		for _, o in self.toasts do
			if o ~= t and o.start ~= nil and Queue.toastEnd(o) > at then
				hold(live, o.slot, o.id)
			end
		end
		t.slot = freeSlot(live, self.toastsShown + 1)
	end
end

-- Long-finished entries go, so the state stays small. Tucked asks stay until reopened.
local function trim(self: Queue, now: number)
	local function old(finished: number): boolean
		return finished < now - TRIM_AFTER
	end
	for i = #self.feed, 1, -1 do
		if old(self.feed[i].at + T.feedLife + T.feedOut) then
			table.remove(self.feed, i)
		end
	end
	for i = #self.toasts, 1, -1 do
		local t = self.toasts[i]
		if t.start ~= nil and old(Queue.toastEnd(t)) then
			table.remove(self.toasts, i)
		end
	end
	for i = #self.moments, 1, -1 do
		local m = self.moments[i]
		if m.start ~= nil and old(m.start + Queue.momentLength(m)) then
			table.remove(self.moments, i)
		end
	end
	for i = #self.cards, 1, -1 do
		local c = self.cards[i]
		local waitsInInventory = c.tuckAt ~= nil and not c.reopened
		if c.start ~= nil and not waitsInInventory and old(Queue.cardEnd(c)) then
			table.remove(self.cards, i)
		end
	end
	for kind, g in self.gains do
		if old(g.at + math.max(T.xpLife, T.chipLife + T.chipOut)) then
			self.gains[kind] = nil
		end
	end
	local w = self.window
	if w and w.closedAt ~= nil and old(w.closedAt + T.windowOut) then
		self.window = nil
	end
end

function Queue.settle(self: Queue, now: number, level: HudLevel)
	settleMoments(self, now, level)
	settleCards(self, now)
	settleToasts(self, now)
	trim(self, now)
end

-- Reading -----------------------------------------------------------------------------

-- The moment playing now.
function Queue.currentMoment(self: Queue, now: number): Moment?
	for _, m in self.moments do
		if m.start ~= nil and m.start <= now and now < m.start + Queue.momentLength(m) then
			return m
		end
	end
	return nil
end

-- The big moment over a phone's toast lane now: its toasts wait under it.
function Queue.laneCover(self: Queue, now: number): Moment?
	local m = self:currentMoment(now)
	return if m and coversLane(self, m) then m else nil
end

-- Moments waiting their turn.
function Queue.momentsWaiting(self: Queue): number
	local n = 0
	for _, m in self.moments do
		if m.start == nil then
			n += 1
		end
	end
	return n
end

-- Invites waiting for the lane (not yet shown), for the card's "+N".
function Queue.asksWaiting(self: Queue): number
	local n = 0
	for _, c in self.cards do
		if c.kind == "ask" and c.start == nil then
			n += 1
		end
	end
	return n
end

-- The toasts showing, newest first (rank 0 at the top). With the HUD off only "bad" ones show.
function Queue.shownToasts(self: Queue, now: number, level: HudLevel): { Shown<Toast> }
	local showing: { Toast } = {}
	for _, t in self.toasts do
		if t.start ~= nil and t.start <= now and now < Queue.toastEnd(t) and (level ~= "off" or t.tone == "bad") then
			table.insert(showing, t)
		end
	end
	table.sort(showing, function(a: Toast, b: Toast): boolean
		local sa, sb = a.start :: number, b.start :: number
		if sa ~= sb then
			return sa > sb
		end
		return a.id > b.id
	end)
	local out = {}
	for rank = 0, math.min(self.toastsShown, #showing) - 1 do
		table.insert(out, { item = showing[rank + 1], rank = rank })
	end
	return out
end

-- Whether a phone's card sits over the pick-up rows now.
function Queue.cardOverFeed(self: Queue, now: number): boolean
	return self.device == "phone" and self:visibleCard(now, nil) ~= nil
end

-- The pick-up rows showing, newest first (rank 0 at the bottom of the list); none while a
-- phone's card covers them.
function Queue.shownRows(self: Queue, now: number, level: HudLevel): { Shown<Row> }
	if self:cardOverFeed(now) then
		return {}
	end
	local life = Queue.feedLife(level)
	local showing: { Row } = {}
	for _, r in self.feed do
		if now >= r.born and now - r.at < life + T.feedOut then
			table.insert(showing, r)
		end
	end
	table.sort(showing, function(a: Row, b: Row): boolean
		return a.id > b.id
	end)
	local out = {}
	for rank = 0, math.min(self.feedRows, #showing) - 1 do
		table.insert(out, { item = showing[rank + 1], rank = rank })
	end
	return out
end

-- Whether anything is still moving (or waiting its turn), so the caller keeps drawing.
function Queue.busy(self: Queue, now: number): boolean
	local function within(at: number?, length: number): boolean
		return at ~= nil and now - at < length
	end
	for _, r in self.feed do
		if within(r.at, T.feedLife + T.feedOut) then
			return true
		end
	end
	for _, g in self.gains do
		if within(g.at, math.max(T.xpLife, T.chipLife + T.chipOut)) then
			return true
		end
	end
	for _, t in self.toasts do
		if t.start == nil or now < Queue.toastEnd(t) then
			return true
		end
	end
	for _, m in self.moments do
		if m.start == nil or now < m.start + Queue.momentLength(m) + T.badgeRing then
			return true
		end
	end
	for _, c in self.cards do
		if c.start == nil or now < Queue.cardEnd(c) + T.pop then
			return true
		end
	end
	local w = self.window
	if w then
		if w.closedAt == nil then
			return within(w.at, T.windowIn)
		end
		return within(w.closedAt, T.windowOut)
	end
	return false
end

return Queue
