--!strict
--[[
	Progression.Boosts: the XP boost rules (numbers in Tables.Boosts), as
	plain functions the XpBoosts service and the tests share.

	  Boosts.multiplier({ tonic, pass, round })  -> 1 plus every active bonus
	  Boosts.addTonic(secondsLeft)               -> the new seconds left, or nil, "full"
	  Boosts.repair(raw)                         -> { tonicSeconds }, fixes
	  Boosts.rows(state)                         -> the HUD's Boosts rows
]]

local BoostsTable = require(script.Parent.Parent.Tables.Boosts)
local Whole = require(script.Parent.Parent.Util.Whole)

export type Saved = { tonicSeconds: number }
export type Active = { tonic: boolean, pass: boolean, round: boolean }
-- Seconds left on each timed boost (0 when off) and whether the pass is owned.
export type State = { tonicSeconds: number, roundSeconds: number, pass: boolean }

local Boosts = {}

function Boosts.multiplier(active: Active): number
	local multiplier = 1
	if active.tonic then
		multiplier += BoostsTable.TONIC.bonus
	end
	if active.pass then
		multiplier += BoostsTable.PASS.bonus
	end
	if active.round then
		multiplier += BoostsTable.ROUND.bonus
	end
	return multiplier
end

function Boosts.addTonic(secondsLeft: number): (number?, string?)
	local after = math.max(0, secondsLeft) + BoostsTable.TONIC.seconds
	if after > BoostsTable.TONIC.mostSeconds then
		return nil, "full"
	end
	return after, nil
end

function Boosts.new(): Saved
	return { tonicSeconds = 0 }
end

function Boosts.repair(raw: any): (Saved, { string })
	if type(raw) ~= "table" then
		return Boosts.new(), if raw == nil then {} else { "no boosts: none" }
	end
	local seconds = Whole.of(raw.tonicSeconds, 0, BoostsTable.TONIC.mostSeconds)
	local fixes = if seconds ~= raw.tonicSeconds then { `tonicSeconds {tostring(raw.tonicSeconds)}: {seconds}` } else {}
	return { tonicSeconds = seconds }, fixes
end

-- Whole minutes left, never 0 while any time is.
local function minutes(seconds: number): number
	return math.ceil(seconds / 60)
end

function Boosts.rows(state: State): { { name: string, minutesLeft: number | string } }
	local rows = {}
	if state.tonicSeconds > 0 then
		table.insert(rows, { name = "XP Tonic (2x XP)", minutesLeft = minutes(state.tonicSeconds) })
	end
	if state.pass then
		table.insert(rows, { name = "2x XP pass", minutesLeft = "always" })
	end
	if state.roundSeconds > 0 then
		table.insert(rows, { name = "Round on the House (+25% XP)", minutesLeft = minutes(state.roundSeconds) })
	end
	return rows
end

return Boosts
