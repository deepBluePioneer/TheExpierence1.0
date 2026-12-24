--!strict
--[[
	HoldGrip.Fit(tool, character): moves a Tool's Grip so that the item lies along
	the top of this character's fist (HoldConfig.FistTop) instead of through the
	middle of it. Hands differ in size, so it is done for each character.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local HoldConfig = require(ReplicatedStorage.Source.Shared.HoldConfig)

local HoldGrip = {}

function HoldGrip.Fit(tool: Tool, character: Instance)
	local hand = character:FindFirstChild("RightHand") -- R15 only: its thumb side is the -Z face
	if hand and hand:IsA("BasePart") then
		tool.Grip *= CFrame.new(0, -hand.Size.Z * HoldConfig.FistTop, 0)
	end
end

return HoldGrip
