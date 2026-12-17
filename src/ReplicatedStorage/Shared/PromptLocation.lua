--!strict
--[[
	PromptLocation: where an interactive object's ProximityPrompt goes.

	Models staged in the Assets place carry an invisible, anchored, non-colliding
	Part named "PromptLocation" (ActionText / ObjectText attributes say what the
	prompt is). A model with one prompt has it as a direct child of the model.
	A model with several prompts (door buttons, gold bars) has one inside each
	interactive part. Objects without one (e.g. built by LevelBuilder) keep their
	prompt on the interactive part itself.

	Find(part)      the PromptLocation for `part`, or nil
	Parent(part)    where to parent the prompt: the PromptLocation, else `part`
	Position(part)  where the prompt is, for server range checks
	Prompt(part)    the ProximityPrompt already created for `part`, if any
]]

local NAME = "PromptLocation"
local MAX_MODEL_DEPTH = 3 -- how many enclosing Models to search for a shared PromptLocation

local PromptLocation = {}
PromptLocation.Name = NAME

local function own(instance: Instance): BasePart?
	local child = instance:FindFirstChild(NAME)
	return if child and child:IsA("BasePart") then child else nil
end

function PromptLocation.Find(part: Instance): BasePart?
	local found = own(part)
	if found then
		return found
	end
	-- A shared one sits directly in one of the enclosing Models (the staged
	-- wrapper may hold the original model one level down).
	local ancestor = part.Parent
	local depth = 0
	while ancestor and ancestor:IsA("Model") and depth < MAX_MODEL_DEPTH do
		found = own(ancestor)
		if found then
			return found
		end
		ancestor = ancestor.Parent
		depth += 1
	end
	return nil
end

function PromptLocation.Parent(part: Instance): Instance
	return PromptLocation.Find(part) or part
end

function PromptLocation.Position(part: BasePart): Vector3
	local location = PromptLocation.Find(part)
	return if location then location.Position else part.Position
end

function PromptLocation.Prompt(part: Instance): ProximityPrompt?
	local where = PromptLocation.Parent(part)
	return where:FindFirstChildOfClass("ProximityPrompt") or part:FindFirstChildOfClass("ProximityPrompt")
end

return PromptLocation
