local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local StarterPlayer = game:GetService("StarterPlayer")
local StarterPlayerScripts = StarterPlayer.StarterPlayerScripts
local Knit = require(ReplicatedStorage.Packages.Knit)
local Places = require(ReplicatedStorage.Source.Shared.Places)

local ClientControllers = StarterPlayerScripts.Source.ClientControllers

-- Top-level controllers load in every place; a folder named after a place key
-- (Hub, Chapter1, ...) or listed in a place's Folders (Monster) loads only
-- there. In Studio, an unknown place
-- (a local file) loads every folder for testing.
local current = Places.Current()
local loadAll = current == nil and RunService:IsStudio()
if current == nil then
	warn("[KnitClientRuntime] Unrecognized Place ID " .. game.PlaceId .. if loadAll
		then " -- Studio: loading every place's controllers for testing"
		else " -- loading shared controllers only")
end

local function requireControllers(directory: Instance)
	for _, controller in ipairs(directory:GetChildren()) do
		if controller:IsA("ModuleScript") and controller.Name:match("Controller$") then
			local ok, err = pcall(require, controller)
			if ok then
				print("[KnitClientRuntime] Loaded controller: " .. controller.Name)
			else
				warn("[KnitClientRuntime] FAILED to load controller: " .. controller.Name .. " -- " .. tostring(err))
			end
		elseif controller:IsA("Folder") then
			if not Places.IsPlaceFolder(controller.Name) or Places.LoadsFolder(controller.Name) or loadAll then
				requireControllers(controller)
			end
		end
	end
end

requireControllers(ClientControllers)

Knit.Start():andThen(function()
	print("Knit Started on the Client (" .. tostring(current) .. ")")
end):catch(function(err)
	warn("Error starting Knit: ", err)
end)
