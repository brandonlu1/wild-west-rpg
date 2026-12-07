--!strict
--[[
	AttributeBudget: under server authority Roblox syncs an attribute only if
	it is among the first 64 on its instance (create.roblox.com/docs/projects/
	server-authority, "Limits"). Past that a device stops seeing some of a
	character's attributes, and a predicting device that misses its own stun
	rubber-bands. This is the one place that counts them: the server watches
	every player character (Movement) and warns once per character when it
	reaches WARN_AT, so a new system can't creep back over the limit unnoticed,
	and once more if it goes past LIMIT.

	The movement simulation keeps the count down: the press edges share one
	number (Movement/Presses) and on/off flags are nil when off, not false.

	  AttributeBudget.LIMIT, WARN_AT
	  AttributeBudget.counter(instance)           a count of the attributes on it now
	  AttributeBudget.changed(counter, instance, name)
	                                              updates the count after `name`
	                                              changed; "near" the first time
	                                              it reaches WARN_AT, "over" the
	                                              first time it passes LIMIT, else nil
	  AttributeBudget.watch(instance)             server: counts as attributes come
	                                              and go and warns at each;
	                                              disconnect it when done
]]

local AttributeBudget = {}

AttributeBudget.LIMIT = 64 -- attributes Roblox syncs per instance under server authority
AttributeBudget.WARN_AT = 56 -- leaves room for a stun's, a slow's and a buffered press's passing attributes

assert(AttributeBudget.WARN_AT < AttributeBudget.LIMIT, "AttributeBudget: WARN_AT must be under LIMIT")

export type Counter = {
	present: { [string]: true },
	count: number,
	warnedNear: boolean,
	warnedOver: boolean,
}

export type Crossing = "near" | "over"

function AttributeBudget.counter(instance: Instance): Counter
	local present: { [string]: true } = {}
	local count = 0
	for name in instance:GetAttributes() do
		present[name] = true
		count += 1
	end
	return { present = present, count = count, warnedNear = false, warnedOver = false }
end

local function crossed(counter: Counter): Crossing?
	if counter.count > AttributeBudget.LIMIT and not counter.warnedOver then
		counter.warnedOver = true
		counter.warnedNear = true -- past the limit says more than near it
		return "over"
	end
	if counter.count >= AttributeBudget.WARN_AT and not counter.warnedNear then
		counter.warnedNear = true
		return "near"
	end
	return nil
end

-- Counts by presence, not value: read the attribute now, so deferred signals
-- that arrive after a later change still leave the count right.
function AttributeBudget.changed(counter: Counter, instance: Instance, name: string): Crossing?
	local has = instance:GetAttribute(name) ~= nil
	if has == (counter.present[name] ~= nil) then
		return nil
	end
	if has then
		counter.present[name] = true
		counter.count += 1
	else
		counter.present[name] = nil
		counter.count -= 1
	end
	return crossed(counter)
end

local function report(instance: Instance, counter: Counter, crossing: Crossing)
	local names = {}
	for name in counter.present do
		table.insert(names, name)
	end
	table.sort(names)
	local state = if crossing == "over" then "some no longer reach devices" else "nearing the limit"
	warn(
		`[AttributeBudget] {instance:GetFullName()} holds {counter.count} attributes ({state}); Roblox syncs only the first {AttributeBudget.LIMIT} under server authority: {table.concat(names, ", ")}`
	)
end

function AttributeBudget.watch(instance: Instance): RBXScriptConnection
	local counter = AttributeBudget.counter(instance)
	local crossing = crossed(counter)
	if crossing then
		report(instance, counter, crossing)
	end
	return instance.AttributeChanged:Connect(function(name: string)
		local crossingNow = AttributeBudget.changed(counter, instance, name)
		if crossingNow then
			report(instance, counter, crossingNow)
		end
	end)
end

return AttributeBudget
