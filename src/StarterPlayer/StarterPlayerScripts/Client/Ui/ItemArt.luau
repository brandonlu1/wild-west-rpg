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
	CopperOre = "rbxassetid://70372204164122",
	DrifterHat = "rbxassetid://107479860064426",
	GoldOre = "rbxassetid://75198603285350",
	MessengerGun = "rbxassetid://99280604675548",
	Peacekeeper = "rbxassetid://88433716872880",
	SilverOre = "rbxassetid://133101690355941",
	StarsteelShard = "rbxassetid://130565729924993",
	TrailbossRepeater = "rbxassetid://87451792869440",
}

function ItemArt.of(key: string): string?
	return IMAGES[key]
end

return table.freeze(ItemArt)
