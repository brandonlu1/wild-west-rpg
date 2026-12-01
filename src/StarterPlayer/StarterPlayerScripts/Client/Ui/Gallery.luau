--!strict
--[[
	Gallery: every surface once, on one ScreenGui, to review the look in
	screenshots (phone, PC, console sizes). Not used by the game.

		require(Client.Ui).Gallery.build(playerGui)
]]

local Surfaces = require(script.Parent.Surfaces)
local Tokens = require(script.Parent.Tokens)

local Gallery = {}

function Gallery.build(parent: Instance): ScreenGui
	local gui = Instance.new("ScreenGui")
	gui.Name = "UiGallery"
	gui.ResetOnSpawn = false
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets

	-- A menu window with buttons in it.
	local panel = Surfaces.panel(gui, { title = "Satchel", size = Vector2.new(420, 300) })
	panel.root.Position = UDim2.new(0.5, -230, 0.5, -40)
	local note = Instance.new("TextLabel")
	note.BackgroundTransparency = 1
	note.Size = UDim2.new(1, 0, 0, 60)
	note.Position = UDim2.fromOffset(0, 24)
	note.TextWrapped = true
	note.FontFace = Tokens.font.body
	note.TextSize = Tokens.size.text.body
	note.TextColor3 = Tokens.colour.ink
	note.Text = "Body text sits on calm paper. Every colour, font and frame here comes from Tokens and Skin."
	note.ZIndex = 3
	note.Parent = panel.content
	local row = Instance.new("Frame")
	row.BackgroundTransparency = 1
	row.Position = UDim2.new(0, 0, 1, -54)
	row.Size = UDim2.new(1, 0, 0, 50)
	row.Parent = panel.content
	local list = Instance.new("UIListLayout")
	list.FillDirection = Enum.FillDirection.Horizontal
	list.HorizontalAlignment = Enum.HorizontalAlignment.Center
	list.Padding = UDim.new(0, 12)
	list.SortOrder = Enum.SortOrder.LayoutOrder
	list.Parent = row
	Surfaces.button(row, { text = "Equip", kind = "primary", size = Vector2.new(110, 44), layoutOrder = 1 })
	Surfaces.button(row, { text = "Sell", kind = "secondary", size = Vector2.new(110, 44), layoutOrder = 2 })
	Surfaces.button(row, { text = "Drop", kind = "danger", size = Vector2.new(110, 44), layoutOrder = 3 })

	-- The hotbar in its three looks: ready, lit, cooling.
	local bar = Instance.new("Frame")
	bar.BackgroundTransparency = 1
	bar.AnchorPoint = Vector2.new(0.5, 1)
	bar.Position = UDim2.new(0.5, 0, 1, -24)
	bar.Size = UDim2.fromOffset(300, 90)
	bar.Parent = gui
	local barList = list:Clone()
	barList.Padding = UDim.new(0, Tokens.size.gap + 4)
	barList.VerticalAlignment = Enum.VerticalAlignment.Bottom
	barList.Parent = bar
	local pistols = Surfaces.slot(bar, { name = "Pistols", icon = "pistols", key = "1", layoutOrder = 1 })
	pistols.setLit(true)
	local brand = Surfaces.slot(bar, { name = "Dust Devil", key = "Q", layoutOrder = 2 })
	brand.setRarity("Legendary")
	local dash = Surfaces.slot(bar, { name = "Dash", icon = "dash", key = "F", layoutOrder = 3 })
	dash.setCooldown(1.4, 3)
	local deadeye = Surfaces.slot(bar, { name = "Deadeye", key = "Q", layoutOrder = 4 })
	deadeye.setRarity("Epic")

	local health = Surfaces.bar(gui, { name = "Health", width = 260, height = 20, star = true, showNumbers = true })
	health.root.AnchorPoint = Vector2.new(0, 1)
	health.root.Position = UDim2.new(0, 40, 1, -34)
	health.set(72, 100)

	for i, spec in { { "Fire", "FIRE" }, { "Aim", "AIM" }, { "Dash", "DASH" } } do
		local t = Surfaces.touchButton(gui, { name = spec[1], text = spec[2] })
		t.button.AnchorPoint = Vector2.new(1, 1)
		t.button.Position = UDim2.new(1, -40 - (i - 1) * 78, 1, -150 + (i % 2) * 40)
		if i == 1 then
			t.setLit(true)
		end
	end

	local card = Surfaces.titleCard(gui, { text = "High Noon", sub = "Draw when the bell rings" })
	card.root.Position = UDim2.new(0.5, 250, 0.3, 0)
	card.root.Size = UDim2.fromOffset(380, 92)

	gui.Parent = parent
	return gui
end

return Gallery
