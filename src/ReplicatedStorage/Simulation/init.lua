--!strict
-- ReplicatedStorage/Simulation (ModuleScript)
-- The ONE entry point for all Server Authority gameplay. Started by its Client and Server child Scripts.
-- Mechanics do NOT go here: they go in the group modules listed in GROUPS.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local CONTEXT_NAME = "GameplayContext"

-- Every group module, in the order they run each step. To add a group, add one require line.
local GROUPS: { any } = {
	require(script.Doors), -- button-operated doors (state set by DoorService)
	require(script.Hiding), -- hide in cabinets / under tables (Hide prompt, Leave button); the tentacle ball can pull you out
	require(script.Carry), -- click to lift framed art off the wall and carry it in front of you; click again to drop (after Hiding: hiding drops it)
	require(script.Flame), -- hold the button to fire the flamethrower in your hand (after Carry, which leaves the button alone meanwhile)
	-- require(script.PlayerMovement), -- add groups here as features are built
}

local module = {}

----------------------------------------------------------------------
-- Input: one shared InputContext per player, holding every group's actions.
-- Runs on the server, OUTSIDE the simulation.
----------------------------------------------------------------------
local function ensureInputContext(player: Player)
	local context = player:FindFirstChild(CONTEXT_NAME)
	local isNew = context == nil
	if context == nil then
		context = Instance.new("InputContext")
		context.Name = CONTEXT_NAME
	end
	assert(context ~= nil, "GameplayContext missing")
	for _, group in GROUPS do
		for _, spec in group.Actions or {} do
			if context:FindFirstChild(spec.Name) == nil then
				local action = Instance.new("InputAction")
				action.Name = spec.Name
				action.Type = spec.Type
				for _, key in spec.Keys or {} do
					local binding = Instance.new("InputBinding")
					binding.KeyCode = key
					binding.Parent = action
				end
				-- Scriptable = true: a binding named "Scriptable" that client code drives with
				-- InputBinding:Fire(state), e.g. from a ProximityPrompt on a world object.
				if spec.Scriptable then
					local binding = Instance.new("InputBinding")
					binding.Name = "Scriptable"
					binding.Type = Enum.InputBindingType.Scriptable
					binding.Parent = action
				end
				action.Parent = context
			end
		end
	end
	if isNew then
		context.Parent = player
	end
end

local function checkActionNames()
	local seen = {}
	for _, group in GROUPS do
		for _, spec in group.Actions or {} do
			assert(not seen[spec.Name], "Two groups declare the action " .. spec.Name .. ": names must be unique")
			assert(spec.Name ~= "JumpAction", "JumpAction is a built-in action name: pick another")
			seen[spec.Name] = true
		end
	end
end

----------------------------------------------------------------------
-- Simulation: runs on client and server, and again on every resimulation.
----------------------------------------------------------------------
function module.Simulate(deltaTime: number)
	for _, player in Players:GetPlayers() do -- every player, not only LocalPlayer
		local character = player.Character
		if character == nil then continue end
		local root = character:FindFirstChild("HumanoidRootPart") :: BasePart?
		local humanoid = character:FindFirstChildOfClass("Humanoid")
		local context = player:FindFirstChild(CONTEXT_NAME)
		if root == nil or humanoid == nil or context == nil then continue end -- not ready yet: skip, never wait
		-- Rule 2: on the client, skip characters that are not predicted (usually other players).
		if RunService:GetPredictionStatus(root) == Enum.PredictionStatus.None then continue end
		for _, group in GROUPS do
			if group.SimulatePlayer then
				group.SimulatePlayer(player, humanoid, root, context, deltaTime)
			end
		end
	end
	for _, group in GROUPS do
		if group.Simulate then
			group.Simulate(deltaTime)
		end
	end
end

----------------------------------------------------------------------
-- Start: runs once on each side. NOT part of the simulation, so it has no restrictions.
----------------------------------------------------------------------
function module.Start()
	checkActionNames()
	for _, group in GROUPS do
		if group.Start then
			group.Start()
		end
	end
	if RunService:IsServer() then
		Players.PlayerAdded:Connect(ensureInputContext)
		for _, player in Players:GetPlayers() do -- players who joined before Start() ran
			ensureInputContext(player)
		end
	end
	-- Optional: pass Enum.StepFrequency.Hz60 as the second argument for fast mechanics. Default is 30 Hz.
	RunService:BindToSimulation(module.Simulate)
end

return module
