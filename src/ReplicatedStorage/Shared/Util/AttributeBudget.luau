--!strict
--[[
	AttributeBudget: under server authority Roblox syncs an attribute only if
	it is among the first 64 on its instance (create.roblox.com/docs/projects/
	server-authority, "Limits"). Past that a device stops seeing some of a
	character's attributes, and a predicting device that misses its own stun
	rubber-bands. This is the one place that counts them; the server's
	AttributeWatch warns through it, once near the limit and once past it.

	  counter(instance)                a count of the attributes on it now
	  changed(counter, instance, name) after `name` changed: "near" or "over" the first time each is reached
	  watch(instance)                  counts as attributes come and go and warns; disconnect it when done
]]

local AttributeBudget = {}

AttributeBudget.LIMIT = 64 -- attributes Roblox syncs per instance under server authority
AttributeBudget.WARN_AT = 56 -- leaves room for a stun's, a slow's and a buffered press's passing attributes

assert(AttributeBudget.WARN_AT < AttributeBudget.LIMIT, "AttributeBudget: WARN_AT must be under LIMIT")

export type Crossing = "near" | "over"

export type Counter = {
	present: { [string]: true },
	count: number,
	reported: Crossing?,
}

function AttributeBudget.counter(instance: Instance): Counter
	local present: { [string]: true } = {}
	local count = 0
	for name in instance:GetAttributes() do
		present[name] = true
		count += 1
	end
	return { present = present, count = count, reported = nil }
end

local function crossed(counter: Counter): Crossing?
	if counter.count > AttributeBudget.LIMIT and counter.reported ~= "over" then
		counter.reported = "over"
		return "over"
	end
	if counter.count >= AttributeBudget.WARN_AT and counter.reported == nil then
		counter.reported = "near"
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

-- Event-driven rather than polled: a stun's attributes come and go within a
-- second or two, and that peak is what this exists to catch.
function AttributeBudget.watch(instance: Instance): RBXScriptConnection
	local counter = AttributeBudget.counter(instance)
	local crossing = crossed(counter)
	if crossing then
		report(instance, counter, crossing)
	end
	return instance.AttributeChanged:Connect(function(name: string)
		local reached = AttributeBudget.changed(counter, instance, name)
		if reached then
			report(instance, counter, reached)
		end
	end)
end

return AttributeBudget
