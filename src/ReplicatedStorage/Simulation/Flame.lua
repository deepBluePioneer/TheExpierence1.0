--!strict
--[[
	Flame (Server Authority simulation group)

	Whether each player is firing the flamethrower: FlameAction held down (left
	mouse, R2, or the touch button's Scriptable binding) with the tool (tag
	Flamethrower) in the hand. Predicted, so your own fire starts at once, and
	everyone else sees it a moment later. It touches nothing yet: the fire is
	drawn by FlamethrowerController from this one attribute.

	The same button lifts paintings (Simulation/Carry), which leaves it alone
	while the flamethrower is out (Held).

	State (attribute): HumanoidRootPart Firing bool
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Tags = require(ReplicatedStorage.Source.Tags)

local group = {}
group.Actions = {
	{
		Name = "FlameAction",
		Type = Enum.InputActionType.Bool,
		Keys = { Enum.KeyCode.MouseLeftButton, Enum.KeyCode.ButtonR2 },
		Scriptable = true, -- FlamethrowerController's touch button
	},
}

function group.Held(character: Instance?): boolean
	local tool = character and character:FindFirstChildOfClass("Tool")
	return tool ~= nil and tool:HasTag(Tags.Flamethrower)
end

local function busy(root: BasePart, name: string): boolean
	local value = root:GetAttribute(name)
	return typeof(value) == "string" and value ~= ""
end

function group.SimulatePlayer(_player: Player, humanoid: Humanoid, root: BasePart, context: Instance, _dt: number)
	local action = context:FindFirstChild("FlameAction")
	local pressed = action ~= nil and action:IsA("InputAction") and action:GetState() == true
	local firing = pressed
		and humanoid.Health > 0
		and group.Held(root.Parent)
		and (tonumber(root:GetAttribute("StunUntil")) or 0) <= time() -- stuck in web, or just pulled out of a hiding spot
		and not (busy(root, "HideSpotId") or busy(root, "CarryId") or busy(root, "Restoring"))
	if (root:GetAttribute("Firing") == true) ~= firing then
		root:SetAttribute("Firing", firing)
	end
end

return group
