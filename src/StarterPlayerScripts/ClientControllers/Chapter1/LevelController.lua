--!strict
--[[
	LevelController (client, Chapter 1): the "Level" section of the debug
	window. Shows how this server built the level (LevelService.Report):
	whether it's ready, how long it took, and which templates came from their
	latest package or from the saved copy.

	Nothing to tune live: the build happens once when the server starts. To
	build from the saved copies instead, set LevelConfig.UseLatestPackages.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Knit = require(ReplicatedStorage.Packages.Knit)
local Trove = require(ReplicatedStorage.Packages.Trove)
local Iris = require(ReplicatedStorage.Packages.iris)

local Config = require(ReplicatedStorage.Source.Shared.LevelConfig)

type Report = { Ready: boolean, Seconds: number, Latest: number, Fallback: { string }, Error: string? }

local LevelController = Knit.CreateController({ Name = "LevelController" })

function LevelController:KnitInit()
	self._trove = Trove.new()
	self._report = { Ready = false, Seconds = 0, Latest = 0, Fallback = {} } :: Report
end

function LevelController:_drawPanel()
	local report = self._report
	Iris.Text({ if report.Error then "Build failed: " .. report.Error elseif report.Ready then "Built" else "Building..." })
	Iris.Text({ string.format("%.2f s to load and build", report.Seconds) })
	Iris.Text({ string.format("%d templates from their latest package, %d from the saved copy", report.Latest, #report.Fallback) })
	if #report.Fallback > 0 then
		Iris.Text({ "Saved copies: " .. table.concat(report.Fallback, ", ") })
	end
	Iris.Text({ "Latest packages: " .. (if Config.UseLatestPackages then "on" else "off (LevelConfig)") })
end

function LevelController:KnitStart()
	local LevelService = Knit.GetService("LevelService")
	self._trove:Add(LevelService.Report:Observe(function(report: Report)
		self._report = report
	end))
	self._trove:Add(Knit.GetController("DebugPanelController"):Register("Level", function()
		self:_drawPanel()
	end))
end

return LevelController
