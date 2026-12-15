--!strict
--[[
	Notices.Times: every popup's timing in seconds, as on the "Notifications
	& popups" canvas (notices_data.py TIMES), kept by its restyle. One table,
	so the queue and the drawing can't disagree.
]]

return table.freeze({
	-- Moments: big cards, or one glass line in a fight or with the HUD quiet
	momentGap = 0.4,
	momentIn = 0.32,
	momentHold = 2.4,
	momentOut = 0.45,
	compactIn = 0.22,
	compactHold = 1.8,
	compactOut = 0.3,

	-- Toasts
	toastIn = 0.26,
	toastLife = 3.3,
	toastFade = 0.34,
	shake = 0.38,

	-- World events and invites (cards)
	eventIn = 0.38,
	eventHold = 4.2,
	eventOut = 0.42,
	askIn = 0.3,
	askWait = 12,
	askOut = 0.26,
	tuck = 0.52,
	cardGap = 0.3,

	-- Pick-ups
	feedIn = 0.22,
	feedLife = 3.2,
	feedQuietLife = 2,
	feedOut = 0.36,

	-- XP by the XP line, money under the purse
	xpIn = 0.16,
	xpLife = 1.6,
	xpOut = 0.32,
	chipIn = 0.2,
	chipLife = 1.8,
	chipOut = 0.36,
	chipStep = 0.11,
	pop = 0.52,
	badgeRing = 0.9,

	-- The window (a sell confirm)
	windowIn = 0.22,
	windowOut = 0.16,

	-- The tracked quest
	tick = 0.6,
	readySwap = 0.9,
	sweep = 0.7,
	newTag = 5,
	questOut = 0.42,
	questIn = 0.38,
	questSwap = 2.2,

	-- Tips
	tipDelay = 0.35,
	tipHold = 0.45,
	tipIn = 0.16,
})
