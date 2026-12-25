--!strict
--[[
	DevAccess: who may use the developer tools (the debug window, the tuning
	remotes). One copy of the test, so that every remote is guarded the same way.

	  DevAccess.Allowed(player) -> boolean
	      true in Studio, and in a live game only for DebugConfig.AllowedUserIds

	Services call it first in every developer remote, before they read a value.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local DebugConfig = require(ReplicatedStorage.Source.Shared.DebugConfig)

local DevAccess = {}

function DevAccess.Allowed(player: Player): boolean
	return RunService:IsStudio() or table.find(DebugConfig.AllowedUserIds, player.UserId) ~= nil
end

return DevAccess
