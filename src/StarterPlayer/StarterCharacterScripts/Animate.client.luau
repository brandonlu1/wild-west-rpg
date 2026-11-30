--[[
	Empty on purpose. A script named Animate in StarterCharacterScripts
	replaces Roblox's default Animate script, which would otherwise play its
	own clips over ours. All character clips are chosen in
	ReplicatedStorage.Shared.Movement (Animate.luau), inside the simulation.

	Note: Roblox's emote menu calls a PlayEmote function on the default
	Animate script, so emotes do nothing until Movement handles them.
]]
