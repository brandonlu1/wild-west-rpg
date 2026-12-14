--!strict
--[[
	Story: Act 1's twelve chapters, the Quests tab's Story view (design p3:
	each teaches one system, step 8 splits law or gang, both meet at the bank).
	A chapter gets `quest` (a Tables.Quests id) when it is built; until then it
	shows as not in the game yet.
]]

export type Chapter = { name: string, about: string, quest: string? }

local Story: { act: string, chapters: { Chapter } } = {
	act = "Act 1 · The Noon Train",
	chapters = {
		{ name = "The Noon Train", about = "The Sundown Gang robs your train on the salt flats. Fight your way off the wreck." },
		{ name = "Dustwater", about = "You wake in town. The marshal patches you up and points you to the bounty office." },
		{ name = "Deputized", about = "Bring in your first wanted man, and choose whether he comes back alive." },
		{ name = "Starsteel", about = "A shard from the wreck burns a mark into your palm. Pick your path." },
		{ name = "The Gazette", about = "A reporter wants your story, and shows you a famous photograph." },
		{ name = "Midnight", about = "At midnight, things climb out of the crater." },
		{ name = "Company Man", about = "The railroad's agents hire you to guard an ore cart." },
		{ name = "The Darlings", about = "Track the gang to their camp. Bring them in, or take their offer." },
		{ name = "The Dustwater Job", about = "Whichever side you chose, you end up inside the bank robbery." },
		{ name = "The Glass Mine", about = "The stolen ore leads into a mine cut into the crater." },
		{ name = "High Noon", about = "The gang's enforcer has sold his shadow. Face him at noon." },
		{ name = "The Magistrate", about = "A smiling stranger buys the gang's contract out from under the law." },
	},
}

return Story
