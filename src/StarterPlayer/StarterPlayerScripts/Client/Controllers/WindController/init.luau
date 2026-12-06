--[[
	WindController (client): the air that moves when bodies move, drawn under
	THE WIND RULES at the top of Shared.Tables.SwingWind (air goes the way the
	thing that pushed it went; nothing turns unless the move turns).

	Its private parts:
	  Pieces    the wind's mesh pieces (VfxArt.MODELS.swingWind): spawned,
	            moved and cut away; also used by the swings
	            (TestKitController.SwingWind)
	  RollWind  airflow ribbons round every character's roll, a wake on the
	            ground and a little dust where the shoulder lands

	Everything it draws is this client's own.
]]

local RollWind = require(script.RollWind)

local WindController = {}

WindController.Needs = {}

function WindController.init(_registry) end

function WindController.start()
	RollWind.start()
end

return WindController
