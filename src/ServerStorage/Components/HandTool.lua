--!strict
--[[
	HandTool (server): a Tool every character is given when it spawns.

	  Give(trove, player, make, equip, setUp?)
	      make() builds one for each character of this player, fits it to the hand
	      and puts it in the backpack, or in the hand (equip). setUp(tool, trove):
	      whatever else it needs; its trove ends with the character.
	  Carrying or wiping: while the character's HumanoidRootPart has a CarryId
	      (carrying art, Simulation/Carry) or a Restoring easel (RestorationService)
	      the tool is put away and can't be taken out; afterwards it goes back to
	      the hand if it was out before. Its Busy attribute says so.
]]

local HoldGrip = require(script.Parent.HoldGrip)

local HandTool = {}

local function keepAway(trove: any, tool: Tool, character: Model, humanoid: Humanoid, root: BasePart, backpack: Instance)
	local wasOut = false
	local function busy(): boolean
		local carrying = root:GetAttribute("CarryId")
		local restoring = root:GetAttribute("Restoring")
		return (typeof(carrying) == "string" and carrying ~= "") or (typeof(restoring) == "string" and restoring ~= "")
	end
	local function update()
		local now = busy()
		local was = tool:GetAttribute("Busy") == true
		if now and not was then
			wasOut = tool.Parent == character
			tool:SetAttribute("Busy", true)
			if wasOut then
				humanoid:UnequipTools()
			end
		elseif not now and was then
			tool:SetAttribute("Busy", false)
			if wasOut and tool.Parent == backpack and humanoid.Health > 0 then
				humanoid:EquipTool(tool)
			end
			wasOut = false
		end
	end
	trove:Connect(root:GetAttributeChangedSignal("CarryId"), update)
	trove:Connect(root:GetAttributeChangedSignal("Restoring"), update)
	-- Taken out while busy: straight back into the backpack (deferred: the
	-- equip is still being handled when Parent changes).
	trove:Connect(tool.AncestryChanged, function()
		if tool:GetAttribute("Busy") and tool.Parent == character then
			task.defer(function()
				if tool:GetAttribute("Busy") and tool.Parent == character then
					humanoid:UnequipTools()
				end
			end)
		end
	end)
	update()
end

function HandTool.Give(
	owner: any,
	player: Player,
	make: () -> Tool?,
	equip: boolean,
	setUp: ((tool: Tool, trove: any) -> ())?
)
	local fitted: Model? = nil -- the character that has one already
	local function onCharacter(character: Model)
		if fitted == character then
			return
		end
		fitted = character
		local trove = owner:Extend()
		trove:Connect(character.AncestryChanged, function()
			if not character:IsDescendantOf(game) then
				owner:Remove(trove)
			end
		end)
		local humanoid = character:WaitForChild("Humanoid", 10)
		local root = character:WaitForChild("HumanoidRootPart", 10)
		local backpack = player:FindFirstChildOfClass("Backpack")
		if not (humanoid and humanoid:IsA("Humanoid") and root and root:IsA("BasePart") and backpack) then
			return
		end
		local tool = make()
		if tool == nil then
			return
		end
		HoldGrip.Fit(tool, character)
		trove:Add(tool)
		tool:SetAttribute("Busy", false)
		if setUp then
			setUp(tool, trove)
		end
		tool.Parent = backpack
		if equip then
			humanoid:EquipTool(tool)
		end
		keepAway(trove, tool, character, humanoid, root, backpack)
	end
	owner:Connect(player.CharacterAdded, onCharacter)
	if player.Character then
		task.spawn(onCharacter, player.Character)
	end
end

return HandTool
