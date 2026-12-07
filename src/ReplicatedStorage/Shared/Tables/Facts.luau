--!strict
--[[
	Facts: every story fact the game can set about a player ("you broke the
	Sundown Gang", "you sided with the law"). Quests and dialogue check them
	with Conditions.fact; finishing a quest, a conversation or a mission sets
	them. A fact is declared here once, so a misspelled name fails
	Quests_Test instead of locking a quest forever. Never rename one: saves
	carry the name.

	  text    what it means, in a few words (the quest screens can show it)
	  setBy   who sets it besides quest rewards: "dialogue" or "missions" (those
	          systems come later); nil means a quest's `rewards.facts` must set it
]]

export type Fact = { text: string, setBy: string? }

local Facts: { [string]: Fact } = {
	SundownGangBroken = { text = "Broke the Sundown Gang's camp" },
}

return Facts
