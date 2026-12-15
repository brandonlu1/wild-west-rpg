--!strict
--[[
	Make: short builders for the surface lists (Hud, Satchel, Town, Popups,
	Moments, World). Plain data in, plain data out; see Screens/init for the
	shapes.

	  Make.hud{...} Make.tab{...} Make.screen{...} Make.popup{...}
	  Make.moment{...} Make.world{...}       a Spec with its group filled in
	  Make.stat(key, label?) Make.text(key, label?) Make.note(text)
	  Make.bar(key, max, label?) Make.input(key, label)
	  Make.toggle(key, label, intent) Make.list(key, label, show, actions?)
	  Make.act(intent, label, args?, confirm?)   a button sent to the server
	  Make.here(intent, label)                    a button handled on this device
	  Make.S / Make.N / Make.B                    "string" / "number" / "boolean"
]]

local Make = {}

Make.S = "string"
Make.N = "number"
Make.B = "boolean"

function Make.stat(key: string, label: string?): any
	return { kind = "stat", key = key, label = label }
end

function Make.text(key: string, label: string?): any
	return { kind = "text", key = key, label = label }
end

function Make.note(text: string): any
	return { kind = "note", text = text }
end

function Make.bar(key: string, max: string, label: string?): any
	return { kind = "bar", key = key, max = max, label = label }
end

function Make.input(key: string, label: string): any
	return { kind = "input", key = key, label = label }
end

function Make.toggle(key: string, label: string, intent: string): any
	return { kind = "toggle", key = key, label = label, intent = intent }
end

function Make.list(key: string, label: string, show: { string }, actions: { any }?): any
	return { kind = "list", key = key, label = label, show = show, actions = actions }
end

function Make.act(intent: string, label: string, args: { [string]: string }?, confirm: string?): any
	return { intent = intent, label = label, args = args, confirm = confirm }
end

function Make.here(intent: string, label: string): any
	return { intent = intent, label = label, clientOnly = true }
end

local function spec(group: string, t: any, opens: string?): any
	t.group = group
	t.title = t.title or t.id
	t.opens = t.opens or opens
	t.blocks = t.blocks or {}
	t.sample = t.sample or {}
	return t
end

function Make.hud(t: any): any
	return spec("hud", t, `Shows once a backend sends it: UiBridge.set(player, "{t.id}", data); UiBridge.close hides it`)
end

function Make.tab(t: any): any
	t.openIntent = t.openIntent or `{t.id}.Open`
	return spec("satchel", t, `A Satchel tab (Tab, then the {t.title or t.id} tab); opening it sends {t.id}.Open and the backend answers with UiBridge.set`)
end

function Make.screen(t: any): any
	return spec("screen", t, `The server opens it: UiBridge.open(player, "{t.id}", data)`)
end

function Make.popup(t: any): any
	-- a popup's X says no to the same offer its buttons answer
	if t.closeIntent and t.closeArgs == nil and t.sample and t.sample.token ~= nil then
		t.closeArgs = { token = Make.S }
	end
	return spec("popup", t, `The server opens it over the screen: UiBridge.open(player, "{t.id}", data); it closes itself when a button succeeds`)
end

function Make.moment(t: any): any
	t.blocks = { Make.text("title") } -- the rest is a Shared/Notices/Words Moment (Words.check)
	return spec("moment", t, `UiBridge.moment(player, moment), moment a Shared/Notices/Words Moment (Words.levelUp...)`)
end

function Make.world(t: any): any
	return spec(
		"world",
		t,
		`Tag the part or model "WorldLabel", set its attribute Label = "{t.id}" and one attribute per field below`
	)
end

return Make
