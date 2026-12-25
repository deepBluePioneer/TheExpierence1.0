--!strict
--[[
	CullController (client): the debug window's side of camera culling.

	The culling itself is Components/ViewCull, which every feature that steps
	looks each frame asks ("can the camera see this?"). This only shows it:

	Debug window (F4) section "Culling": switch it off to compare, how many of
	each kind were stepped last frame, every slider of CullConfig, live, Print
	changes, Reset, and gizmos of what was asked about: stepped green, skipped
	red. Workspace attribute CullDebug = true switches the gizmos on without the
	window, and writes the counts to Workspace attribute CullCounts once a
	second (on this client only), for tests that read data. Workspace attribute
	CullEnabled (true or false) switches the culling itself, over the checkbox.

	Patterns: Knit controller; data-driven config (ViewCull.Tuning, a copy of
	CullConfig read every frame).
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Knit = require(ReplicatedStorage.Packages.Knit)
local Trove = require(ReplicatedStorage.Packages.Trove)
local Iris = require(ReplicatedStorage.Packages.iris)
local Ceive = require(ReplicatedStorage.Packages.imgizmo)
local IrisBind = require(ReplicatedStorage.Source.Shared.IrisBind)
local Timer = require(ReplicatedStorage.Packages.timer)

local CullConfig = require(ReplicatedStorage.Source.Shared.CullConfig)
local EggFeel = require(ReplicatedStorage.Source.Shared.EggFeel)
local ViewCull = require(script.Parent.Parent.Components.ViewCull)

local REPORT_STEP = 1 -- seconds between writes of CullCounts

local DebugDraw = { Enabled = false, Stepped = true, Skipped = true }
local GIZMO_GROUPS = {
	{ "Stepped", "What was stepped (green)" },
	{ "Skipped", "What was skipped (red)" },
}

local CullController = Knit.CreateController({ Name = "CullController" })

function CullController:KnitInit()
	self._trove = Trove.new()
end

function CullController:_drawGizmos()
	local on = DebugDraw.Enabled and Ceive.Enabled ~= false
	ViewCull.Trace = on
	if on then
		for _, asked in ViewCull.Traced do
			if (asked.Seen and DebugDraw.Stepped) or (not asked.Seen and DebugDraw.Skipped) then
				Ceive.PushProperty("Color3", if asked.Seen then Color3.fromRGB(90, 230, 110) else Color3.fromRGB(255, 80, 70))
				Ceive.Sphere:Draw(CFrame.new(asked.At), math.max(asked.Radius, 0.5), 8, 360)
			end
		end
	end
	table.clear(ViewCull.Traced)
end

function CullController:_drawPanel()
	local tuning = ViewCull.Tuning
	IrisBind.Checkbox(tuning, "Enabled", "Skip what the camera can't see")
	local names = {}
	for name in ViewCull.Counts do
		table.insert(names, name)
	end
	table.sort(names)
	for _, name in names do
		local count = ViewCull.Counts[name]
		Iris.Text({ string.format("%s: %d of %d stepped", name, count.Stepped, count.All) })
	end
	Iris.SeparatorText({ "Gizmos" })
	IrisBind.Checkbox(DebugDraw, "Enabled", "Draw gizmos")
	for _, g in GIZMO_GROUPS do
		IrisBind.Checkbox(DebugDraw, g[1], g[2])
	end
	Iris.SeparatorText({ "Tuning" })
	for _, e in CullConfig.Sliders do
		IrisBind.Slider(tuning, e[1], e[1], e[2], e[3], e[4])
	end
	if Iris.Button({ "Print changes" }).clicked() then
		print("[CullConfig]\n" .. EggFeel.Changes(CullConfig, tuning))
	end
	if Iris.Button({ "Reset to defaults" }).clicked() then
		for key, value in CullConfig :: any do
			tuning[key] = value
		end
	end
end

function CullController:KnitStart()
	local trove = self._trove
	trove:Connect(RunService.RenderStepped, function()
		self:_drawGizmos()
	end)
	trove:Add(Knit.GetController("DebugPanelController"):Register("Culling", function()
		self:_drawPanel()
	end))
	-- Gizmos can be forced on without the panel: Workspace attribute CullDebug.
	local function fromAttribute()
		if Workspace:GetAttribute("CullDebug") == true then
			DebugDraw.Enabled = true
		end
	end
	trove:Connect(Workspace:GetAttributeChangedSignal("CullDebug"), fromAttribute)
	fromAttribute()
	local function enabledFromAttribute()
		local value = Workspace:GetAttribute("CullEnabled")
		if typeof(value) == "boolean" then
			ViewCull.Tuning.Enabled = value
		end
	end
	trove:Connect(Workspace:GetAttributeChangedSignal("CullEnabled"), enabledFromAttribute)
	enabledFromAttribute()
	-- The counts as data, while CullDebug is set.
	local report = trove:Add(Timer.new(REPORT_STEP))
	trove:Connect(report.Tick, function()
		if Workspace:GetAttribute("CullDebug") ~= true then
			return
		end
		local names, lines = {}, {}
		for name in ViewCull.Counts do
			table.insert(names, name)
		end
		table.sort(names)
		for _, name in names do
			local count = ViewCull.Counts[name]
			table.insert(lines, string.format("%s %d/%d", name, count.Stepped, count.All))
		end
		Workspace:SetAttribute("CullCounts", table.concat(lines, ", "))
	end)
	report:Start()
end

return CullController
