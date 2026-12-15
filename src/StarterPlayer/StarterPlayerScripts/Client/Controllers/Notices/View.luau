--!strict
--[[
	View: what each popup view gets every frame it draws. A private part of
	Notices.

	  now       os.clock() seconds, the queue's clock
	  queue     Shared/Notices/Queue, settled for `now`
	  level     how much HUD the player keeps ("full", "quiet", "off")
	  hudShown  false while the menu shell is up: the pieces drawn on the HUD
	            (XP, purse, the tucked invites' badge and bag) step aside with it
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Queue = require(ReplicatedStorage.Shared.Notices.Queue)

export type Now = { now: number, queue: Queue.Queue, level: Queue.HudLevel, hudShown: boolean }
export type View = { draw: (state: Now) -> () }

return {}
