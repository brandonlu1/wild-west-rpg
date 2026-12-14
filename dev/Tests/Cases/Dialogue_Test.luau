-- Tests for ReplicatedStorage.Shared.Dialogue (the talk rules and Typing) on
-- small test talks, then the real Tables.Dialogues against the quests and
-- townsfolk it names.
return function(t)
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local Shared = ReplicatedStorage.Shared
	local Dialogue = require(Shared.Dialogue)
	local Typing = require(Shared.Dialogue.Typing)
	local Talks = require(Shared.Tables.Dialogues)
	local QuestTable = require(Shared.Tables.Quests)
	local Townsfolk = require(Shared.Tables.Townsfolk)
	local Screens = require(Shared.Screens)
	local expect = t.expect

	local QUESTS = {
		Gang = { name = "Gang", kind = "Story", about = "", giver = "sheriff", turnIn = "sheriff", turnInText = "Report", checklist = {}, rewards = {} },
		Later = { name = "Later", kind = "Story", about = "", giver = "sheriff", turnIn = "sheriff", turnInText = "Report", checklist = {}, rewards = {} },
		Elsewhere = { name = "Elsewhere", kind = "Side", about = "", giver = "trapper", checklist = {}, rewards = {} },
	}
	local LOOKS = { sheriff = {}, trapper = {} }

	local function line(say, go)
		return { kind = "line", say = say, go = go }
	end

	-- A sheriff with two quests in story order.
	local function sheriff()
		return {
			speaker = "Sheriff",
			role = "JAIL",
			opens = {
				{ quest = "Gang", offer = "hello", back = "back", taken = "again", ready = "report", done = "after" },
				{ quest = "Later", offer = "next", taken = "nextAgain", ready = "nextReport", done = "end" },
			},
			idle = "idle",
			nodes = {
				hello = { kind = "choice", say = "Well?", answers = { { text = "Yes", go = "offer" }, { text = "No", go = "idle" } } },
				offer = { kind = "offer", say = "Take it?", quest = "Gang", accept = "thanks", reject = "idle" },
				back = { kind = "offer", say = "Again?", quest = "Gang", accept = "thanks", reject = "idle" },
				thanks = line("Thanks."),
				again = line("Go on."),
				report = { kind = "turnIn", say = "Paid.", quest = "Gang", full = "full" },
				full = line("Too full."),
				after = line("Obliged."),
				next = { kind = "offer", say = "One more?", quest = "Later", accept = "thanks", reject = "idle" },
				nextAgain = line("Still out there."),
				nextReport = { kind = "turnIn", say = "Paid again.", quest = "Later", go = "end", full = "full" },
				["end"] = line("Quiet now."),
				idle = line("Morning."),
			},
		}
	end

	local function statuses(map)
		return function(quest)
			return map[quest] or "locked"
		end
	end
	local function never()
		return false
	end
	local function always()
		return true
	end

	local function has(problems, piece)
		for _, problem in problems do
			if string.find(problem, piece, 1, true) then
				return true
			end
		end
		return false
	end

	t.test("a talk opens where its first unsettled quest stands", function()
		local talk = sheriff()
		expect.equal(Dialogue.opening(talk, statuses({ Gang = "available" }), never), "hello")
		expect.equal(Dialogue.opening(talk, statuses({ Gang = "full" }), never), "hello")
		expect.equal(Dialogue.opening(talk, statuses({ Gang = "available" }), always), "back")
		expect.equal(Dialogue.opening(talk, statuses({ Gang = "taken" }), never), "again")
		expect.equal(Dialogue.opening(talk, statuses({ Gang = "ready" }), never), "report")
		expect.equal(Dialogue.opening(talk, statuses({ Gang = "done", Later = "available" }), never), "next")
		expect.equal(Dialogue.opening(talk, statuses({ Gang = "done", Later = "ready" }), never), "nextReport")
		-- the latest finished quest speaks once nothing is under way
		expect.equal(Dialogue.opening(talk, statuses({ Gang = "done" }), never), "after")
		expect.equal(Dialogue.opening(talk, statuses({ Gang = "done", Later = "done" }), never), "end")
		expect.equal(Dialogue.opening(talk, statuses({ Gang = "waiting" }), never), "idle")
	end)

	t.test("an offer without a back node asks the same way again", function()
		local talk = sheriff()
		expect.equal(Dialogue.opening(talk, statuses({ Gang = "done", Later = "available" }), always), "next")
	end)

	t.test("the marker shows an offer or, before it, a hand-in", function()
		local talk = sheriff()
		expect.equal(Dialogue.mark(talk, statuses({ Gang = "available" })), "offer")
		expect.equal(Dialogue.mark(talk, statuses({ Gang = "full" })), "offer")
		expect.equal(Dialogue.mark(talk, statuses({ Gang = "taken" })), nil)
		expect.equal(Dialogue.mark(talk, statuses({ Gang = "ready" })), "ready")
		expect.equal(Dialogue.mark(talk, statuses({ Gang = "done", Later = "available" })), "offer")
		expect.equal(Dialogue.mark(talk, statuses({ Gang = "available", Later = "ready" })), "ready")
		expect.equal(Dialogue.mark(talk, statuses({ Gang = "done", Later = "done" })), nil)
	end)

	t.test("offers, hand-ins and the cards a talk needs", function()
		local talk = sheriff()
		expect.truthy(Dialogue.offers(talk, "Gang"))
		expect.truthy(Dialogue.handsIn(talk, "Later"))
		expect.falsy(Dialogue.offers(talk, "Elsewhere"))
		expect.falsy(Dialogue.handsIn(talk, "Elsewhere"))
		expect.deepEqual(Dialogue.quests(talk), { "Gang", "Later" })
		expect.deepEqual(Dialogue.quests(Dialogue.get("newsboy") :: any), {})
	end)

	t.test("a sound test talk has no problems", function()
		expect.deepEqual(Dialogue.check({ sheriff = sheriff() }, QUESTS, LOOKS), {})
	end)

	t.test("the checks catch broken talks", function()
		local talk = sheriff()
		talk.nodes.hello.answers = { { text = "Only one", go = "offer" } }
		talk.nodes.again = line("Go on -- now.")
		talk.nodes.thanks = line("Thanks.", "nowhere")
		talk.nodes.report.full = nil
		talk.nodes.lost = line("Nobody comes here.")
		talk.nodes.loopA = line("Round", "loopB")
		talk.nodes.loopB = line("and round", "loopA")
		talk.nodes.after.go = "loopA"
		talk.nodes.next.quest = "Elsewhere"
		talk.nodes.idle = line(string.rep("a", Dialogue.MAX_SAY + 1))
		local problems = Dialogue.check({ sheriff = talk, stranger = sheriff() }, QUESTS, LOOKS)
		expect.truthy(has(problems, "sheriff.hello: 2 to 4 answers, not 1"))
		expect.truthy(has(problems, "sheriff.again.say: no dashes"))
		expect.truthy(has(problems, "sheriff.thanks.go: no node 'nowhere'"))
		expect.truthy(has(problems, "sheriff.report: a hand-in needs a node"))
		expect.truthy(has(problems, "sheriff.lost: nothing leads here"))
		expect.truthy(has(problems, "NEXT goes round in a circle"))
		expect.truthy(has(problems, "sheriff.next: Elsewhere's giver isn't sheriff"))
		expect.truthy(has(problems, "sheriff.idle.say: over"))
		expect.truthy(has(problems, "stranger: no townsperson"))
	end)

	t.test("an arc must have the node it promises", function()
		local talk = sheriff()
		talk.nodes.offer = line("Nothing to offer.", "thanks")
		talk.nodes.back = line("Still nothing.", "thanks")
		talk.nodes.report = line("No pay.")
		local problems = Dialogue.check({ sheriff = talk }, QUESTS, LOOKS)
		expect.truthy(has(problems, "offers Gang but no offer node shows it"))
		expect.truthy(has(problems, "takes Gang in but no turnIn node does"))
	end)

	t.test("the game's talks pass every check", function()
		expect.deepEqual(Dialogue.check(Talks, QuestTable.list, Townsfolk.looks), {})
	end)

	t.test("the sheriff offers the first story quest and opens with hello", function()
		local talk = Dialogue.get("sheriff")
		expect.truthy(talk ~= nil)
		expect.equal(talk.speaker, "Sheriff Hale")
		expect.equal(Dialogue.opening(talk, statuses({ SundownGang = "available" }), never), "hello")
		expect.equal(Dialogue.mark(talk, statuses({ SundownGang = "available" })), "offer")
		expect.equal(QuestTable.list.SundownGang.giver, "sheriff")
		expect.falsy(QuestTable.list.SundownGang.autoStart)
	end)

	t.test("typing keeps a beat and breathes after sentences and commas", function()
		local step, stop, comma = Typing.LETTER_SECONDS, Typing.PAUSES["."], Typing.PAUSES[","]
		local schedule = Typing.schedule("Hi. A, b")
		expect.equal(#schedule, 8)
		expect.near(schedule[1], 0, 1e-9)
		expect.near(schedule[3], 2 * step, 1e-9) -- the full stop itself
		expect.near(schedule[4], 3 * step + stop, 1e-9) -- the space after it waits
		expect.near(schedule[7], 6 * step + stop + comma, 1e-9)
		expect.near(Typing.length(schedule), 7 * step + stop + comma, 1e-9)
		-- no breath inside a number
		local number = Typing.schedule("1.5")
		expect.near(number[3], 2 * step, 1e-9)
	end)

	t.test("shown counts the letters due", function()
		local schedule = Typing.schedule("Hey")
		expect.equal(Typing.shown(schedule, -1), 0)
		expect.equal(Typing.shown(schedule, 0), 1)
		expect.equal(Typing.shown(schedule, Typing.LETTER_SECONDS * 1.5), 2)
		expect.equal(Typing.shown(schedule, 10), 3)
		expect.equal(Typing.shown(Typing.schedule(""), 1), 0)
		expect.equal(Typing.length(Typing.schedule("")), 0)
	end)

	t.test("the talk screen and its intents exist", function()
		local spec = Screens.get("Dialogue")
		expect.truthy(spec ~= nil and spec.closeIntent == "Dialogue.Leave")
		for _, intent in { "Dialogue.Accept", "Dialogue.Reject", "Dialogue.HandIn" } do
			local info = Screens.intent(intent)
			expect.truthy(info ~= nil and not info.clientOnly and info.args.quest == "string")
		end
		expect.truthy(Screens.get("TalkMarks") ~= nil)
	end)
end
