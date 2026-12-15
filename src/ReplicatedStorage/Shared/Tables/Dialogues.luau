--!strict
--[[
	Dialogues: what the townsfolk say when you talk to them (E on a
	townsperson with a talk), keyed by their Tables.Townsfolk looks key, as
	quest givers are. The rules and the checks are Shared/Dialogue; the
	server's Npc/Dialogue opens a talk and does its quest actions, the
	client's DialogueController walks the lines and draws them.

	A talk:
	  speaker, role  the name plate ("Sheriff Hale", "DUSTWATER JAIL")
	  opens          where the talk starts, from where each quest stands for
	                 this player; the first that fits wins:
	                   { quest, offer?, back?, taken?, ready?, done? }
	                   offer  it can be taken     back   offered again after a no
	                   taken  under way           ready  its checklist holds
	                   done   finished (the last finished one counts)
	  idle           where it starts when none of `opens` fits
	  nodes          node id -> one of:
	    line(say, go?)                   NEXT goes on to `go`; no go: GOODBYE
	    choice(say, { answer(text, go) })  2 to 4 answers
	    offer(quest, say, accept, reject)  the quest card: ACCEPT takes it
	    turnIn(quest, say, go?, full)      hands it in as it shows; `full`
	                                       instead when the reward won't fit
	Text has no dashes (the house rule for UI text).
]]

export type Answer = { text: string, go: string }
export type Node = {
	kind: "line" | "choice" | "offer" | "turnIn",
	say: string,
	go: string?, -- line, turnIn: the next node; nil ends the talk
	answers: { Answer }?, -- choice
	quest: string?, -- offer, turnIn
	accept: string?, -- offer
	reject: string?, -- offer
	full: string?, -- turnIn: the reward won't fit
}
export type Arc = {
	quest: string,
	offer: string?,
	back: string?,
	taken: string?,
	ready: string?,
	done: string?,
}
export type Talk = {
	speaker: string,
	role: string,
	opens: { Arc },
	idle: string,
	nodes: { [string]: Node },
}

local function line(say: string, go: string?): Node
	return { kind = "line", say = say, go = go }
end

local function answer(text: string, go: string): Answer
	return { text = text, go = go }
end

local function choice(say: string, answers: { Answer }): Node
	return { kind = "choice", say = say, answers = answers }
end

local function offer(quest: string, say: string, accept: string, reject: string): Node
	return { kind = "offer", say = say, quest = quest, accept = accept, reject = reject }
end

local function turnIn(quest: string, say: string, go: string?, full: string): Node
	return { kind = "turnIn", say = say, quest = quest, go = go, full = full }
end

local Dialogues: { [string]: Talk } = {
	-- The approved talk screen's script (user, 2026-12-14), and the first
	-- story quest's giver.
	sheriff = {
		speaker = "Sheriff Hale",
		role = "DUSTWATER JAIL",
		opens = {
			{ quest = "SundownGang", offer = "hello", back = "back", taken = "again", ready = "report", done = "after" },
		},
		idle = "after",
		nodes = {
			hello = line("Hold it, stranger. Don't believe I've seen your face in Dustwater.", "name"),
			name = line("Name's Hale. I keep the peace round here, or what's left of it.", "ask"),
			ask = choice("Tell me straight. What do you make of our town?", {
				answer("Quiet place. I like it.", "quiet"),
				answer("Seen better days, I'd say.", "better"),
				answer("I'm only passing through.", "passing"),
			}),
			quiet = line("Quiet's what folks see from the street. Stick around till sundown.", "gang"),
			better = line("That it has. And I know just who to thank for it.", "gang"),
			passing = line("That's what they all say. Few make it far past sundown.", "gang"),
			gang = line(
				"The Sundown Gang. Their gunslingers made camp past the dry wash, and every night they ride in bolder.",
				"offer"
			),
			offer = offer(
				"SundownGang",
				"I can't spare a deputy. But you look like you can handle a pistol.",
				"thanks",
				"later"
			),
			thanks = line("Good. Five of 'em ought to send the message. Come find me when it's done."),
			later = line("Can't say I blame you. The offer stands, if you find your nerve."),
			back = offer("SundownGang", "Back again. Changed your mind about the Sundown Gang?", "thanks", "later"),
			again = line("Five of their gunslingers, past the dry wash. I'll be right here."),
			report = line("Heard the shooting all the way from here. Five of them, was it?", "paid"),
			paid = turnIn(
				"SundownGang",
				"That'll learn 'em. Here's your pay, as promised. Dustwater owes you one.",
				nil,
				"full"
			),
			full = line("You're carrying too much to take your pay. Lighten your load and come see me."),
			after = line("Town's been quieter since you paid that camp a visit. Obliged, stranger."),
		},
	},

	-- Station Square, the first face a new player sees: points them to the sheriff.
	newsboy = {
		speaker = "Pip",
		role = "DUSTWATER GAZETTE",
		opens = {
			{ quest = "SundownGang", done = "hero" },
		},
		idle = "extra",
		nodes = {
			extra = line("Extra, extra! Sundown Gang rides again! Read all about it, mister!", "ask"),
			ask = choice("Want the news from the sheriff's office?", {
				answer("Go on, then.", "news"),
				answer("Not today, kid.", "bye"),
			}),
			news = line("Sheriff Hale needs a steady hand with a pistol. The jail's right there on Main Street."),
			bye = line("Suit yourself! The Gazette's here every morning."),
			hero = line("Extra, extra! Stranger runs off the Sundown Gang! Say, mister, that was you, wasn't it?"),
		},
	},
}

return table.freeze(Dialogues)
