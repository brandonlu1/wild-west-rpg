-- Tests for when a device shows a townsperson's 3D pieces (Shared.Avatar
-- NpcLod) and what counts as one (NpcBody.isPiece): shown up close, hidden
-- past FAR, back only within FAR - BAND so the edge doesn't flicker.
return function(t)
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local NpcBody = require(ReplicatedStorage.Shared.Avatar.NpcBody)
	local NpcLod = require(ReplicatedStorage.Shared.Avatar.NpcLod)
	local expect = t.expect

	local FAR, BAND = NpcLod.FAR, NpcLod.BAND

	t.test("shown up close, hidden past FAR", function()
		expect.truthy(NpcLod.showPieces(true, 0))
		expect.truthy(NpcLod.showPieces(true, FAR))
		expect.falsy(NpcLod.showPieces(true, FAR + 0.1))
	end)

	t.test("hidden pieces come back only within FAR - BAND", function()
		expect.falsy(NpcLod.showPieces(false, FAR))
		expect.falsy(NpcLod.showPieces(false, FAR - BAND + 0.1))
		expect.truthy(NpcLod.showPieces(false, FAR - BAND))
		expect.truthy(BAND > 0 and BAND < FAR)
	end)

	t.test("only a worn piece counts as one", function()
		local piece = Instance.new("MeshPart")
		piece:SetAttribute("NpcPiece", true)
		expect.truthy(NpcBody.isPiece(piece))
		expect.falsy(NpcBody.isPiece(Instance.new("Part"))) -- a body part
		expect.falsy(NpcBody.isPiece(Instance.new("Decal"))) -- the face
	end)
end
