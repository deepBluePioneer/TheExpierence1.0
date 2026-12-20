--!strict
--[[
	IrisBind: ties an Iris widget's state to a value in a table (Tuning, Mix,
	DebugDraw…) without fighting the user.

	Why: Iris changes a widget's state the moment you drag or click it, but only
	reports numberChanged()/checked() on the NEXT frame. The old pattern

		local state = Iris.State(Tuning[key])
		if state:get() ~= Tuning[key] then state:set(Tuning[key]) end -- runs first…

	put the old value back at the top of that next frame, so every slider and
	checkbox snapped back. IrisBind.State remembers the value it last synced:
	if the widget moved, the user did it (write it to the table); if the table
	moved, code did it (a Reset; push it to the widget).

	Call State inside IrisBind.Push(key) … IrisBind.Pop(), like any per-item state.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Iris = require(ReplicatedStorage.Packages.iris)

local IrisBind = {}

-- Nested ids. Iris keeps only one pushed id, so an inner PushId/PopId drops the
-- outer one. Push joins an id to the ones around it and Pop brings those back.
-- Don't mix with Iris.PushId inside a Push: use Push there too.
local ids: { string } = {}

function IrisBind.Push(id: string)
	local outer = ids[#ids]
	local joined = if outer then outer .. "/" .. id else id
	table.insert(ids, joined)
	Iris.PushId(joined)
end

function IrisBind.Pop()
	table.remove(ids)
	local outer = ids[#ids]
	if outer then
		Iris.PushId(outer)
	else
		Iris.PopId()
	end
end

-- Forgets every pushed id (call before drawing, in case a draw errored halfway).
function IrisBind.Clear()
	table.clear(ids)
end

-- A state for target[key] that follows Resets and keeps the user's edits.
function IrisBind.State(target: { [any]: any }, key: any): any
	local state = Iris.State(target[key])
	local synced = Iris.State(target[key]) -- what state and target last agreed on
	if state:get() ~= synced:get() then
		target[key] = state:get() -- the user moved the widget
		synced:set(state:get())
	elseif target[key] ~= synced:get() then
		state:set(target[key]) -- code changed the value (Reset, another panel)
		synced:set(target[key])
	end
	return state
end

-- A checkbox for a boolean in a table. True on the frame it changed.
function IrisBind.Checkbox(target: { [any]: any }, key: string, label: string): boolean
	IrisBind.Push(key)
	local state = IrisBind.State(target, key)
	local box = Iris.Checkbox({ label }, { isChecked = state })
	IrisBind.Pop()
	return box.checked() or box.unchecked()
end

-- A slider for a number in a table. True on the frame it changed.
function IrisBind.Slider(target: { [any]: any }, key: string, label: string, min: number, max: number, step: number): boolean
	IrisBind.Push(key)
	local state = IrisBind.State(target, key)
	local changed = Iris.SliderNum({ label, step, min, max }, { number = state }).numberChanged()
	IrisBind.Pop()
	return changed
end

return IrisBind
