--!strict
--[[
	AttributeBudget: under server authority Roblox syncs an attribute only if
	it is among the first 64 on its instance (create.roblox.com/docs/projects/
	server-authority, "Limits"). Past that a device stops seeing some of a
	character's attributes, and a predicting device that misses its own stun
	rubber-bands. This is the one place that counts them: the server watches
	every player character (Movement) and warns once per character when it
	reaches WARN_AT, so a new system can't creep back over the limit unnoticed.

	The movement simulation keeps the count down: the press edges share one
	number (Movement/Presses) and on/off flags are nil when off, not false.

	  AttributeBudget.LIMIT, WARN_AT
	  AttributeBudget.counter(instance)           a count of the attributes on it now
	  AttributeBudget.changed(counter, instance, name)
	                                              updates the count after `name`
	                                              changed; true the one time it
	                                              first reaches WARN_AT
	  AttributeBudget.watch(instance)             server: counts as attributes come
	                                              and go and warns at WARN_AT;
	                                              disconnect it when done
]]

local AttributeBudget = {}

AttributeBudget.LIMIT = 64 -- attributes Roblox syncs per instance under server authority
AttributeBudget.WARN_AT = 56 -- leaves room for a stun's, a slow's and a buffered press's passing attributes

assert(AttributeBudget.WARN_AT < AttributeBudget.LIMIT, "AttributeBudget: WARN_AT must be under LIMIT")

export type Counter = {
	present: { [string]: true },
	count: number,
	warned: boolean,
}

function AttributeBudget.counter(instance: Instance): Counter
	local present: { [string]: true } = {}
	local count = 0
	for name in instance:GetAttributes() do
		present[name] = true
		count += 1
	end
	return { present = present, count = count, warned = false }
end

local function reached(counter: Counter): boolean
	if counter.warned or counter.count < AttributeBudget.WARN_AT then
		return false
	end
	counter.warned = true
	return true
end

-- Counts by presence, not value: read the attribute now, so deferred signals
-- that arrive after a later change still leave the count right.
function AttributeBudget.changed(counter: Counter, instance: Instance, name: string): boolean
	local has = instance:GetAttribute(name) ~= nil
	if has == (counter.present[name] ~= nil) then
		return false
	end
	if has then
		counter.present[name] = true
		counter.count += 1
	else
		counter.present[name] = nil
		counter.count -= 1
	end
	return reached(counter)
end

local function report(instance: Instance, counter: Counter)
	local names = {}
	for name in counter.present do
		table.insert(names, name)
	end
	table.sort(names)
	warn(
		`[AttributeBudget] {instance:GetFullName()} holds {counter.count} attributes; Roblox syncs only the first {AttributeBudget.LIMIT} under server authority: {table.concat(names, ", ")}`
	)
end

function AttributeBudget.watch(instance: Instance): RBXScriptConnection
	local counter = AttributeBudget.counter(instance)
	if reached(counter) then
		report(instance, counter)
	end
	return instance.AttributeChanged:Connect(function(name: string)
		if AttributeBudget.changed(counter, instance, name) then
			report(instance, counter)
		end
	end)
end

return AttributeBudget
