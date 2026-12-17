--!strict
--[[
	Hiding (Server Authority simulation group)

	A HideAction press next to a free hiding spot gets you in, another gets
	you out. The action has no keys: HidingController fires its Scriptable
	binding from each spot's "Hide" ProximityPrompt and the on-screen "Leave"
	button. While hidden the character's HumanoidRootPart is anchored and
	pinned to the spot's pose (standing in a cabinet, lying under a table).

	The tentacle ball can pull a hider out: the server sets the spot's FlushAt
	(outside the simulation). Any hider who went in before that is thrown out
	of the exit and stunned for StunTime (WalkSpeed 0).

	All per-player state is in attributes on the HumanoidRootPart (see
	HidingSpots). Spots are found by tag in Start(), never in the step.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local HidingSpots = require(ReplicatedStorage.Source.Shared.HidingSpots)

local group = {}
group.Actions = {
	-- No keys: each hiding spot's ProximityPrompt (F / ButtonX / tap) fires this
	-- action's Scriptable binding (HidingController), held while the prompt is held.
	{ Name = "HideAction", Type = Enum.InputActionType.Bool, Keys = {}, Scriptable = true },
}

local function number(instance: Instance, name: string, default: number): number
	local value = instance:GetAttribute(name)
	return if typeof(value) == "number" then value else default
end

local function setIfChanged(instance: Instance, name: string, value: any)
	if instance:GetAttribute(name) ~= value then
		instance:SetAttribute(name, value)
	end
end

local function leave(root: BasePart, spot: BasePart?)
	root.Anchored = false
	if spot then
		root.CFrame = HidingSpots.Exit(spot)
	end
	root.AssemblyLinearVelocity = Vector3.zero
	setIfChanged(root, "HideSpotId", "")
	setIfChanged(root, "HideType", "")
end

local function enter(root: BasePart, spot: BasePart, now: number)
	root.AssemblyLinearVelocity = Vector3.zero
	root.Anchored = true
	root.CFrame = spot.CFrame
	root:SetAttribute("HideSpotId", HidingSpots.Id(spot))
	root:SetAttribute("HideType", HidingSpots.Type(spot))
	root:SetAttribute("HideSince", now)
end

-- Pulled out by the ball: thrown out of the exit, then stunned.
local function eject(root: BasePart, humanoid: Humanoid, spot: BasePart, now: number)
	local t = HidingSpots.Tuning
	leave(root, spot)
	local out = HidingSpots.Exit(spot).LookVector
	root.AssemblyLinearVelocity = Vector3.new(out.X, 0, out.Z) * t.FlushPush + Vector3.new(0, t.FlushLift, 0)
	root:SetAttribute("StunUntil", now + t.StunTime)
	if humanoid.WalkSpeed > 0 then
		root:SetAttribute("HideWalkSpeed", humanoid.WalkSpeed)
	end
	humanoid.WalkSpeed = 0
end

function group.Start()
	HidingSpots.Watch()
end

function group.SimulatePlayer(_player: Player, humanoid: Humanoid, root: BasePart, context: Instance, _dt: number)
	local now = time()
	local action = context:FindFirstChild("HideAction")
	local pressed = action ~= nil and action:IsA("InputAction") and action:GetState() == true
	local pressedNow = pressed and root:GetAttribute("HidePressed") ~= true
	setIfChanged(root, "HidePressed", pressed)

	-- Stun wears off.
	local stunUntil = number(root, "StunUntil", 0)
	if stunUntil ~= 0 and now >= stunUntil then
		root:SetAttribute("StunUntil", 0)
		humanoid.WalkSpeed = number(root, "HideWalkSpeed", 16)
	end

	local id = root:GetAttribute("HideSpotId")
	if typeof(id) == "string" and id ~= "" then
		local spot = HidingSpots.ById(id)
		if spot and HidingSpots.Number(spot, "FlushAt") > number(root, "HideSince", 0) then
			eject(root, humanoid, spot, now)
		elseif spot == nil or pressedNow or humanoid.Health <= 0 or not HidingSpots.Tuning.Enabled then
			leave(root, spot)
		else
			if not root.Anchored then
				root.Anchored = true
			end
			if root.CFrame ~= spot.CFrame then
				root.CFrame = spot.CFrame
			end
		end
		return
	end

	if pressedNow and HidingSpots.Tuning.Enabled and humanoid.Health > 0 and now >= stunUntil then
		local spot = HidingSpots.Nearest(root.Position, HidingSpots.Tuning.Reach, HidingSpots.Occupants())
		if spot then
			enter(root, spot, now)
		end
	end
end

return group
