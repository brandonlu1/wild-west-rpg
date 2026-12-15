--!strict
-- Written by tools/items/item_art.py (luau) from art/items/uploaded.json: change that tool, not this file.
--[[
	ItemArt: each item's render (its real model, drawn by
	tools/items/render_items.py), by Tables/Items key. Popups show it big on
	a stage or in a tile; an item without one shows its line icon
	(Ui.ItemIcons).

	  ItemArt.of(key) -> string?   the image, or nil
]]

local ItemArt = {}

local IMAGES: { [string]: string } = {
	CampKit = "rbxassetid://127256070044472",
	CopperOre = "rbxassetid://70372204164122",
	CoyoteHide = "rbxassetid://93246020068107",
	DireWolfPelt = "rbxassetid://131917543355354",
	DrifterHat = "rbxassetid://107479860064426",
	GiantRattlerSkin = "rbxassetid://83793657830038",
	GoldOre = "rbxassetid://75198603285350",
	GoldPan = "rbxassetid://130582948864406",
	Haversack = "rbxassetid://121361941680416",
	Lantern = "rbxassetid://122684724285465",
	MessengerGun = "rbxassetid://99280604675548",
	Peacekeeper = "rbxassetid://88433716872880",
	Pick = "rbxassetid://78100399326319",
	PossiblesBag = "rbxassetid://80512083914769",
	Shovel = "rbxassetid://137462269174554",
	SilverOre = "rbxassetid://133101690355941",
	StarsteelShard = "rbxassetid://130565729924993",
	TarantulaSilk = "rbxassetid://101435430698167",
	TooledSatchel = "rbxassetid://105376269749797",
	TrailbossRepeater = "rbxassetid://87451792869440",
	WolfPelt = "rbxassetid://83740009667237",
}

function ItemArt.of(key: string): string?
	return IMAGES[key]
end

return table.freeze(ItemArt)
