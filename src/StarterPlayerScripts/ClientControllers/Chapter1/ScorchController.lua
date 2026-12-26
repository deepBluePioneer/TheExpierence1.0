--!strict
--[[
	ScorchController (client, visual only): draws the burn marks that
	ScorchService keeps: soot on whatever the flamethrower has played over. A
	mark glows as it is made, then cools to black, and stays.

	Each is a see-through sheet a hair off the surface with two pictures: a soft
	blot and the burnt veins in it. Both are pictures every Roblox client has
	(FlameConfig's own particles), tinted black: nothing is uploaded. Only the
	nearest Shown marks within Far of the camera have a sheet.

	Debug window (F4), in the section "Fire": the look is your screen's, the rest
	is everyone's.

	Patterns: Knit controller; object pool (the sheets); data-driven config
	(BurnController's Tuning.Scorch).
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Knit = require(ReplicatedStorage.Packages.Knit)
local Iris = require(ReplicatedStorage.Packages.iris)
local TableUtil = require(ReplicatedStorage.Packages.TableUtil)
local Timer = require(ReplicatedStorage.Packages.timer)
local Trove = require(ReplicatedStorage.Packages.Trove)

local BurnConfig = require(ReplicatedStorage.Source.Shared.BurnConfig)
local IrisBind = require(ReplicatedStorage.Source.Shared.IrisBind)
local Scorch = require(ReplicatedStorage.Source.Shared.Scorch)

local LOOK = 0.4 -- seconds between looks at which marks are near
local THICK = 0.05
local LAYERS = 9 -- sheets that lie over each other are this many different heights...
local APART = 0.004 -- ...studs apart, so they don't flicker

type Sheet = { Part: Part, Blot: Decal, Veins: Decal }
type Shown = { Mark: Scorch.Mark, Sheet: Sheet?, Hot: number, Was: number }

local ScorchController = Knit.CreateController({ Name = "ScorchController" })

function ScorchController:KnitInit()
	self.Tuning = { Scorch = TableUtil.Copy(BurnConfig.Scorch, true) :: any }
	self._trove = Trove.new()
	self._marks = {} :: { [number]: Shown }
	self._cooling = {} :: { [number]: Shown }
	self._free = {} :: { Sheet }
	self._folder = self._trove:Add(Instance.new("Folder"))
	self._folder.Name = "Scorches"
	self._folder.Parent = Workspace
end

function ScorchController:_sheet(): Sheet
	local sheet = table.remove(self._free) :: Sheet?
	if sheet then
		return sheet
	end
	local part = Instance.new("Part")
	part.Name = "Scorch"
	part.Anchored, part.CanCollide, part.CanTouch, part.CanQuery = true, false, false, false
	part.CastShadow, part.Transparency = false, 1
	local function decal(texture: string): Decal
		local made = Instance.new("Decal")
		made.Face = Enum.NormalId.Top
		made.Texture = texture
		made.Parent = part
		return made
	end
	return { Part = part, Blot = decal(BurnConfig.Scorch.Blot), Veins = decal(BurnConfig.Scorch.Veins) }
end

function ScorchController:_drop(one: Shown)
	local sheet = one.Sheet
	if sheet then
		sheet.Part.Parent = nil
		table.insert(self._free, sheet)
		one.Sheet = nil
	end
end

-- Its sheet as the mark is now. hot: 1 as it is made, 0 once it is cold.
function ScorchController:_draw(one: Shown)
	local sheet, mark = one.Sheet, one.Mark
	if not sheet then
		return
	end
	local s = self.Tuning.Scorch
	local normal = Vector3.new(mark.NX, mark.NY, mark.NZ).Unit
	local across = normal:Cross(if math.abs(normal.Y) > 0.9 then Vector3.xAxis else Vector3.yAxis).Unit
	local at = Vector3.new(mark.X, mark.Y, mark.Z) + normal * (0.012 - THICK / 2 + mark.Id % LAYERS * APART)
	local part = sheet.Part
	part.Size = Vector3.new(mark.Size * 2, THICK, mark.Size * 2)
	part.CFrame = CFrame.fromMatrix(at, across, normal) * CFrame.Angles(0, mark.Turn * 2 * math.pi, 0)
	local char, ember = s.Char, s.Ember
	local hot = one.Hot * one.Hot
	sheet.Blot.Color3 = Color3.new(char[1], char[2], char[3])
	sheet.Veins.Color3 = Color3.new(char[1] + (ember[1] - char[1]) * hot, char[2] + (ember[2] - char[2]) * hot, char[3] + (ember[3] - char[3]) * hot)
	sheet.Blot.Transparency = 1 - math.min(1, mark.Burn * 1.3) * s.Dark
	sheet.Veins.Transparency = 1 - math.clamp(mark.Burn * 1.6 - 0.25, 0, 1) * s.Dark
end

function ScorchController:_take(data: buffer, old: boolean)
	if buffer.len(data) == 0 and not old then
		for _, one in self._marks do
			self:_drop(one)
		end
		table.clear(self._marks)
		table.clear(self._cooling)
		return
	end
	for _, mark in Scorch.Unpack(data) do
		local one = self._marks[mark.Id]
		if one and old then
			continue -- what has come since is newer
		end
		if one then
			one.Mark = mark
		else
			one = { Mark = mark, Hot = 0, Was = 0 }
			self._marks[mark.Id] = one
		end
		if not old then
			one.Hot = 1
			self._cooling[mark.Id] = one
		end
		self:_draw(one)
	end
	self:_look()
end

-- The nearest have a sheet.
function ScorchController:_look()
	local camera = Workspace.CurrentCamera
	local eye = if camera then camera.CFrame.Position else Vector3.zero
	local s = self.Tuning.Scorch
	local near = {}
	for _, one in self._marks do
		local far = (Vector3.new(one.Mark.X, one.Mark.Y, one.Mark.Z) - eye).Magnitude
		if far <= s.Far then
			table.insert(near, { one, far })
		else
			self:_drop(one)
		end
	end
	if #near > s.Shown then
		table.sort(near, function(a: any, b: any)
			return a[2] < b[2]
		end)
	end
	for n, e in near do
		local one = e[1] :: Shown
		if n > s.Shown then
			self:_drop(one)
		elseif not one.Sheet then
			local sheet = self:_sheet()
			one.Sheet = sheet
			self:_draw(one)
			sheet.Part.Parent = self._folder
		end
	end
end

-- Called by BurnController, in its section of the debug window.
function ScorchController:DrawPanel()
	local s = self.Tuning.Scorch
	Iris.SeparatorText({ string.format("Marks it leaves: %d in the museum", Workspace:GetAttribute("ScorchMarks") or 0) })
	if Iris.Button({ "Clean them all" }).clicked() then
		self._service.Command:Fire("Clean")
	end
	local changed = false
	for _, e in BurnConfig.ScorchSliders do
		if IrisBind.Slider(s, e[1], e[1], e[2], e[3], e[4]) then
			self._service.SetTuning:Fire(e[1], s[e[1]])
			changed = true
		end
	end
	if Iris.Button({ "Reset the marks' settings" }).clicked() then
		for _, e in BurnConfig.ScorchSliders do
			s[e[1]] = (BurnConfig.Scorch :: any)[e[1]]
			self._service.SetTuning:Fire(e[1], s[e[1]])
		end
		changed = true
	end
	if changed then
		for _, one in self._marks do
			self:_draw(one)
		end
	end
end

function ScorchController:KnitStart()
	local trove = self._trove
	self._service = Knit.GetService("ScorchService")
	trove:Connect(self._service.Marks, function(data: buffer)
		self:_take(data, false)
	end)
	trove:AddPromise(self._service:All():andThen(function(data: buffer)
		self:_take(data, true)
	end):catch(warn))
	local look = trove:Add(Timer.new(LOOK))
	trove:Connect(look.Tick, function()
		self:_look()
	end)
	look:Start()
	trove:Connect(RunService.Heartbeat, function(dt: number)
		for id, one in self._cooling do
			one.Hot = math.max(0, one.Hot - dt / math.max(self.Tuning.Scorch.Cools, 0.05))
			if one.Hot <= 0 then
				self._cooling[id] = nil
			end
			self:_draw(one)
		end
	end)
end

return ScorchController
