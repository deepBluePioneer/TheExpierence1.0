--!strict
--[[
	ArrivalCover (ReplicatedFirst): a black screen from the very first frame
	until the local character has spawned, then a short fade in.

	Without it, a Chapter shows the default camera at the world origin (the
	museum floor) for a second or two while the server builds the level and
	holds back spawning, before the player appears in the elevator. The Hub
	gets the same clean fade in.

	This runs before Knit (controllers start too late to cover the first
	frames), so it's a plain LocalScript using only engine services: no
	packages, no task.wait (events and a tween).
]]

local Players = game:GetService("Players")
local ReplicatedFirst = game:GetService("ReplicatedFirst")
local TweenService = game:GetService("TweenService")

local HOLD = 0.35 -- seconds after the character appears, for the camera to settle
local FADE = 0.8

local player = Players.LocalPlayer

local gui = Instance.new("ScreenGui")
gui.Name = "ArrivalCover"
gui.IgnoreGuiInset = true
gui.ResetOnSpawn = false
gui.DisplayOrder = 1000
local cover = Instance.new("Frame")
cover.Size = UDim2.fromScale(1, 1)
cover.BackgroundColor3 = Color3.new(0, 0, 0)
cover.BorderSizePixel = 0
cover.Parent = gui
gui.Parent = player:WaitForChild("PlayerGui")
ReplicatedFirst:RemoveDefaultLoadingScreen()

local function reveal()
	local tween = TweenService:Create(cover, TweenInfo.new(FADE, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, 0, false, HOLD), {
		BackgroundTransparency = 1,
	})
	tween.Completed:Once(function()
		gui:Destroy()
	end)
	tween:Play()
end

local function onCharacter(character: Model)
	if character:FindFirstChild("HumanoidRootPart") then
		reveal()
		return
	end
	local connection: RBXScriptConnection
	connection = character.ChildAdded:Connect(function(child)
		if child.Name == "HumanoidRootPart" then
			connection:Disconnect()
			reveal()
		end
	end)
end

if player.Character then
	onCharacter(player.Character)
else
	player.CharacterAdded:Once(onCharacter)
end
