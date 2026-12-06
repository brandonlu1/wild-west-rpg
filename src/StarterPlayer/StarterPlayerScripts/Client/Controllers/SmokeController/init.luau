--[[
	SmokeController (client): the game's smoke and dust (Shared.Tables.Smoke).

	Its private part:
	  SmokeFx   the library every effect calls for a puff of smoke or dust
	            (burst, cloud, style); it needs no setup

	start() fetches the smoke flipbook ahead of time, so the first shot or
	landing of a session doesn't show a blank puff while it downloads.
]]

local ContentProvider = game:GetService("ContentProvider")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local VfxArt = require(ReplicatedStorage.Shared.Tables.VfxArt)

local SmokeController = {}

SmokeController.Needs = {}

function SmokeController.init(_registry) end

function SmokeController.start()
	-- PreloadAsync wants instances; content strings alone don't load.
	local holder = Instance.new("Decal")
	holder.Texture = VfxArt.SMOKE.wisp
	task.spawn(function()
		ContentProvider:PreloadAsync({ holder })
		holder:Destroy()
	end)
end

return SmokeController
