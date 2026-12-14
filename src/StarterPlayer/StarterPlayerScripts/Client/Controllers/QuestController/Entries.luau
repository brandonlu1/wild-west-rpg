--!strict
--[[
	Entries: what the Story and My Quests views list and describe, worked out
	from the server's data (Shared.Quests.Model.view) without building anything.

	  Entries.story(data) -> entries     Entries.jobs(data) -> entries
	An entry is a header or a row; a row carries the detail shown when picked.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Story = require(ReplicatedStorage.Shared.Tables.Story)

export type Detail = {
	quest: string?, -- the quest it is about; nil for a chapter without one
	kind: string,
	story: boolean,
	name: string,
	chapter: number?, -- this chapter of the act
	about: string,
	goals: { any },
	ready: string?,
	rewards: { any },
	where: string?,
	tracked: boolean,
	canAbandon: boolean,
}
export type Entry = {
	header: string?,
	key: string?,
	name: string?,
	line: string?,
	faded: boolean?, -- not reached yet
	detail: Detail?,
}

local STATE_WORDS = { done = "Done", now = "Under way", next = "Not in the game yet", ahead = "Locked" }
local LATER = "Finish the chapters before it."

local Entries = {}

local function questEntry(row: any, kind: string, story: boolean): Entry
	return {
		key = row.quest,
		name = row.name,
		line = row.line,
		detail = {
			quest = row.quest,
			kind = kind,
			story = story,
			name = row.name,
			about = row.about,
			goals = row.goals,
			ready = if row.ready then row.line else nil,
			rewards = row.rewards,
			where = row.where,
			tracked = row.tracked,
			canAbandon = row.canAbandon,
		},
	}
end

function Entries.story(data: any): { Entry }
	local out: { Entry } = {}
	if #data.story > 0 then
		table.insert(out, { header = "UNDER WAY" })
		for _, row in data.story do
			table.insert(out, questEntry(row, "STORY QUEST", true))
		end
	end
	table.insert(out, { header = string.upper(Story.act) })
	for i, chapter in Story.chapters do
		local state = data.chapters[i] or "ahead"
		table.insert(out, {
			key = `chapter:{i}`,
			name = `{i}. {chapter.name}`,
			line = STATE_WORDS[state],
			faded = state == "ahead",
			detail = {
				kind = `CHAPTER {i} OF {#Story.chapters}`,
				story = true,
				name = chapter.name,
				chapter = i,
				about = if state == "ahead" then LATER else chapter.about,
				goals = {},
				ready = if chapter.quest == nil and state == "next" then "This chapter isn't in the game yet." else nil,
				rewards = {},
				tracked = false,
				canAbandon = false,
			},
		})
	end
	return out
end

function Entries.jobs(data: any): { Entry }
	local out: { Entry } = {}
	if #data.jobs > 0 then
		table.insert(out, { header = "FROM THE JOB BOARD" })
	end
	for _, row in data.jobs do
		table.insert(out, questEntry(row, `BOARD JOB · {string.upper(row.repeats)}`, false))
	end
	return out
end

return Entries
