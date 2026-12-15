--!strict
--[[
	Progression.Boosts: the XP boost rules (numbers in Tables.Boosts), as
	plain functions the XpBoosts service and the tests share.

	  Boosts.multiplier({ tonic, pass, round })  -> 1 plus every active bonus
	  Boosts.addTonic(secondsLeft)               -> the new seconds left, or nil, "full"
	  Boosts.repair(raw)                         -> { tonicSeconds }, fixes
	  Boosts.rows(state)                         -> the HUD's Boosts rows: name, minutesLeft,
	                                                kind (tonic, pass, round) and the bonus short ("2x")
	  Boosts.ROUND_TEXT                          what a round gives, for its toasts
]]

local BoostsTable = require(script.Parent.Parent.Tables.Boosts)
local EagleGoods = require(script.Parent.Parent.Economy.EagleGoods)
local Whole = require(script.Parent.Parent.Util.Whole)

export type Saved = { tonicSeconds: number }
export type Active = { tonic: boolean, pass: boolean, round: boolean }
-- Seconds left on each timed boost (0 when off) and whether the pass is owned.
export type State = { tonicSeconds: number, roundSeconds: number, pass: boolean }
export type Kind = "tonic" | "pass" | "round"
export type Row = { name: string, minutesLeft: number | string, kind: Kind, bonus: string }

local Boosts = {}

local function shopName(key: string): string
	local item = EagleGoods.find(key)
	assert(item ~= nil, `Boosts: no '{key}' in Tables.EagleShop`)
	return item.name
end

-- A whole bonus reads as a multiplier ("2x"), a part one as a percent ("+25%").
local function bonusShort(bonus: number): string
	if bonus == math.floor(bonus) then
		return `{1 + bonus}x`
	end
	return `+{math.round(bonus * 100)}%`
end

local function bonusText(bonus: number): string
	return `{bonusShort(bonus)} XP`
end

local TONIC_NAME = `{shopName("XpTonic")} ({bonusText(BoostsTable.TONIC.bonus)})`
local PASS_NAME = `{bonusText(BoostsTable.PASS.bonus)} pass`
local ROUND_NAME = `{shopName("RoundOnTheHouse")} ({bonusText(BoostsTable.ROUND.bonus)})`

Boosts.ROUND_TEXT = `{bonusText(BoostsTable.ROUND.bonus)} for {BoostsTable.ROUND.seconds // 60} minutes`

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

function Boosts.rows(state: State): { Row }
	local rows: { Row } = {}
	if state.tonicSeconds > 0 then
		local bonus = bonusShort(BoostsTable.TONIC.bonus)
		table.insert(rows, { name = TONIC_NAME, minutesLeft = minutes(state.tonicSeconds), kind = "tonic", bonus = bonus })
	end
	if state.pass then
		table.insert(rows, { name = PASS_NAME, minutesLeft = "always", kind = "pass", bonus = bonusShort(BoostsTable.PASS.bonus) })
	end
	if state.roundSeconds > 0 then
		local bonus = bonusShort(BoostsTable.ROUND.bonus)
		table.insert(rows, { name = ROUND_NAME, minutesLeft = minutes(state.roundSeconds), kind = "round", bonus = bonus })
	end
	return rows
end

return Boosts
