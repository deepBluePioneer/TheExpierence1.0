local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerStorage = game:GetService("ServerStorage")
local Knit = require(ReplicatedStorage.Packages.Knit)
local Places = require(ReplicatedStorage.Source.Shared.Places)

local ServerServices = ServerStorage.Source.ServerServices

-- Top-level services load in every place; a folder named after a place key
-- (Hub, Chapter1, ...) or listed in a place's Folders (Monster) loads only
-- there. In Studio, an unknown place
-- (a local file) loads every folder for testing.
local current = Places.Current()
local loadAll = current == nil and RunService:IsStudio()
if current == nil then
	warn("[KnitServerRuntime] Unrecognized Place ID " .. game.PlaceId .. if loadAll
		then " -- Studio: loading every place's services for testing"
		else " -- loading shared services only")
end

local function requireServices(directory: Instance)
	for _, service in ipairs(directory:GetChildren()) do
		if service:IsA("ModuleScript") and service.Name:match("Service$") then
			local ok, err = pcall(require, service)
			if ok then
				print("[KnitServerRuntime] Loaded service: " .. service.Name)
			else
				warn("[KnitServerRuntime] FAILED to load service: " .. service.Name .. " -- " .. tostring(err))
			end
		elseif service:IsA("Folder") then
			if not Places.IsPlaceFolder(service.Name) or Places.LoadsFolder(service.Name) or loadAll then
				requireServices(service)
			end
		end
	end
end

requireServices(ServerServices)

Knit.Start():andThen(function()
	print("Knit Started on the Server (" .. tostring(current) .. ")")
end):catch(function(err)
	warn("Error starting Knit:", err)
end)
