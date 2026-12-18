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

	Call inside Iris.PushId(key) … Iris.PopId(), like any per-item state.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Iris = require(ReplicatedStorage.Packages.iris)

local IrisBind = {}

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
	Iris.PushId(key)
	local state = IrisBind.State(target, key)
	local box = Iris.Checkbox({ label }, { isChecked = state })
	Iris.PopId()
	return box.checked() or box.unchecked()
end

-- A slider for a number in a table. True on the frame it changed.
function IrisBind.Slider(target: { [any]: any }, key: string, label: string, min: number, max: number, step: number): boolean
	Iris.PushId(key)
	local state = IrisBind.State(target, key)
	local changed = Iris.SliderNum({ label, step, min, max }, { number = state }).numberChanged()
	Iris.PopId()
	return changed
end

return IrisBind
