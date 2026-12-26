--!strict
--[[
	HatchlingController (client, visual only)

	Draws the swarm of Hatchlings on this screen. The server runs it
	(HatchlingService) and sends where each one is ten times a second;
	Shared/SwarmWire makes a smooth way of that. Each frame the ones the camera
	sees get a body from a pool (Components/Hatchling): the nearest whole, the
	next simple, the rest plainest (HatchlingConfig Near, NearRange, Middle). One
	that is on a face crawls about on that head, wherever this screen has it; on
	your own, right before your eyes. FaceWebController draws the web they spin
	there and takes the shaking (Face: where those on your own are).

	Sounds, each from the spiders themselves (SoundConfig; silent until picked):
	Hatchling.Skitter from the few nearest places the swarm is at, Hatchling.Leap,
	Hatchling.Hold and Hatchling.Burn from the one that does it.

	Debug window (F4) section "Hatchlings": every slider of HatchlingConfig, live
	(all go to the server too, but for how they are drawn), how many there are by
	what they do and how they are drawn, what they cost, gizmos, Burst the
	nearest egg, Burst all, Kill the nearest, Clear, and Print changes for the
	numbers to copy into HatchlingConfig. Workspace attribute HatchlingDebug =
	true switches the gizmos on without the window. Attributes for tests, once a
	second, on this player: SwarmSeen, SwarmDrawn, SwarmDraw (ms a frame).

	Patterns: Knit controller; object pool (bodies); data-driven config (Tuning,
	a copy of HatchlingConfig read every frame).
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Knit = require(ReplicatedStorage.Packages.Knit)
local Trove = require(ReplicatedStorage.Packages.Trove)
local TableUtil = require(ReplicatedStorage.Packages.TableUtil)
local Timer = require(ReplicatedStorage.Packages.timer)
local Iris = require(ReplicatedStorage.Packages.iris)
local Ceive = require(ReplicatedStorage.Packages.imgizmo)
local IrisBind = require(ReplicatedStorage.Source.Shared.IrisBind)

local EggFeel = require(ReplicatedStorage.Source.Shared.EggFeel)
local HatchlingConfig = require(ReplicatedStorage.Source.Shared.HatchlingConfig)
local Body = require(ReplicatedStorage.Source.Shared.Machines.Body)
local SkinMesh = require(ReplicatedStorage.Source.Shared.Machines.SkinMesh)
local HatchlingPose = require(ReplicatedStorage.Source.Shared.HatchlingPose)
local SwarmWire = require(ReplicatedStorage.Source.Shared.SwarmWire)
local Hatchling = require(script.Parent.Parent.Parent.Components.Hatchling)
local ViewCull = require(script.Parent.Parent.Parent.Components.ViewCull)

local FEET = Vector3.new(0, 3, 0) -- from the middle of a character down to the floor
local RADIUS = 1.6 -- studs round one that hold all of it (for ViewCull)
local SLOW = 28 -- studs off beyond which one is moved every other frame
local NEW = 12 -- bodies made in a frame, at most: the others come in the next ones
local OWN_EYES = 2.5 -- studs from the middle of your own head within which the camera is your eyes
local HEAD_NEAR = 9 -- studs from where the server has one that holds on to the head it is on
local SKITTERS, APART, HEARD = 3, 12, 45 -- places the swarm is heard from, studs between them, and to the furthest
local CROWD = 15 -- spiders about such a place for it to be as loud as it gets
local SOUNDS = { Leap = "Hatchling.Leap", Hold = "Hatchling.Hold", Dead = "Hatchling.Burn" } -- by the phase it turns to
local LOCAL = { Damage = true, Near = true, NearRange = true, Middle = true, Cover = true, CoverGrow = true, CoverLean = true, CoverWrithe = true, FaceGrow = true, FaceSide = true, FaceUp = true } -- the sliders that are for this screen only
local DETAILS = { "whole", "simple", "plainest" }

local Tuning = TableUtil.Copy(HatchlingConfig, true) :: any
local DebugDraw = { Enabled = false, Ranges = true, Ways = true }
local GIZMO_GROUPS = {
	{ "Ranges", "Round each player: they circle within (green), leap from within (red)" },
	{ "Ways", "Each one: out of its surface (blue), ahead (orange)" },
}

type Near = { Seen: SwarmWire.Seen, Far: number }

local HatchlingController = Knit.CreateController({ Name = "HatchlingController" })

function HatchlingController:KnitInit()
	self._trove = Trove.new()
	self._mirror = SwarmWire.New()
	self.Tuning = Tuning
	self.Face = {} :: { Vector3 }
	self._bodies = {} :: { [number]: Hatchling.Hatchling } -- lent, by whom to
	self._free = { {}, {}, {} } :: { { Hatchling.Hatchling } } -- by detail
	self._leaving = {} :: { Hatchling.Hatchling } -- given back this frame
	self._phases = {} :: { [number]: string } -- what each did when last heard
	self._near = {} :: { Near }
	self._entries = {} :: { Near } -- used again each frame
	self._drawn = { 0, 0, 0 }
	self._turn = 0
	self._batch = Body.Batch() -- all that moves in a frame moves at once
	self._skitters = {} :: { { At: Attachment, Handle: any } }
	self._spent, self._frames, self._cost = 0, 0, 0
	self._dead = {} :: { Near } -- those that burn, nearest first
end

-- The head nearest to where the server has one that holds on.
local function headBy(x: number, y: number, z: number): BasePart?
	local best: BasePart?, least = nil, HEAD_NEAR
	for _, player in Players:GetPlayers() do
		local head = player.Character and player.Character:FindFirstChild("Head")
		if head and head:IsA("BasePart") then
			local far = (head.Position - Vector3.new(x, y, z)).Magnitude
			if far < least then
				best, least = head, far
			end
		end
	end
	return best
end

function HatchlingController:_giveBack(id: number)
	local body = self._bodies[id]
	if body then
		self._bodies[id] = nil
		body.Id = nil
		table.insert(self._free[body.Detail], body)
		table.insert(self._leaving, body)
	end
end

-- How far off the nearest one is that does one of these ({ [phase]: true }), in studs; nil: none.
function HatchlingController:Nearest(from: Vector3, phases: { [string]: boolean }): number?
	local least = math.huge
	for _, seen in self._mirror.Seen do
		if phases[seen.Phase] then
			least = math.min(least, (Vector3.new(seen.X, seen.Y, seen.Z) - from).Magnitude)
		end
	end
	return if least < math.huge then least else nil
end

-- What is heard of it as it turns to something else.
function HatchlingController:_hear(seen: SwarmWire.Seen)
	local was = self._phases[seen.Id]
	if was == seen.Phase then
		return
	end
	self._phases[seen.Id] = seen.Phase
	local key = SOUNDS[seen.Phase]
	if was and key and self._audio:Has(key) then
		self._audio:Play(key, Vector3.new(seen.X, seen.Y, seen.Z))
	end
end

local function nearer(a: Near, b: Near): boolean
	return if a.Far ~= b.Far then a.Far < b.Far else a.Seen.Id < b.Seen.Id
end

function HatchlingController:_step()
	local mirror = self._mirror
	table.clear(self.Face)
	SwarmWire.Step(mirror, os.clock())
	if mirror.Count == 0 and next(self._bodies) == nil then
		self._drawn[1], self._drawn[2], self._drawn[3] = 0, 0, 0
		self:_skitter()
		return
	end
	ViewCull.Refresh()
	local camera = Workspace.CurrentCamera
	local eye = if camera then camera.CFrame.Position else Vector3.zero
	local most = ViewCull.Tuning.HatchlingFar

	-- Those that are seen, the nearest first.
	local list, entries = self._near, self._entries
	table.clear(list)
	for _, seen in mirror.Seen do
		seen.Grown = nil
		if seen.Phase == "Hold" then
			local head = headBy(seen.X, seen.Y, seen.Z)
			local mine = Players.LocalPlayer.Character
			if head and camera and mine and head:IsDescendantOf(mine) and (head.Position - eye).Magnitude < OWN_EYES then
				local look, up = camera.CFrame.LookVector, camera.CFrame.UpVector
				seen.X, seen.Y, seen.Z, seen.NX, seen.NY, seen.NZ, seen.FX, seen.FY, seen.FZ, seen.Grown =
					HatchlingPose.Cover(eye.X, eye.Y, eye.Z, look.X, look.Y, look.Z, up.X, up.Y, up.Z, seen.Since, Tuning, mirror.Clock, seen.Id)
				table.insert(self.Face, Vector3.new(seen.X, seen.Y, seen.Z))
			elseif head then
				local at = head.Position
				seen.X, seen.Y, seen.Z, seen.NX, seen.NY, seen.NZ, seen.FX, seen.FY, seen.FZ =
					HatchlingPose.Round(at.X, at.Y, at.Z, seen.NX, seen.NY, seen.NZ, seen.Since, Tuning, mirror.Clock, seen.Id)
			end
		end
		self:_hear(seen)
		local at = Vector3.new(seen.X, seen.Y, seen.Z)
		if ViewCull.Sees(at, RADIUS, most) then
			local n = #list + 1
			local entry = entries[n]
			if not entry then
				entry = { Seen = seen, Far = 0 }
				entries[n] = entry
			end
			entry.Seen, entry.Far = seen, (at - eye).Magnitude
			list[n] = entry
		else
			self:_giveBack(seen.Id)
		end
	end
	for id in self._bodies do
		if not mirror.Seen[id] then
			self:_giveBack(id)
		end
	end
	for id in self._phases do
		if not mirror.Seen[id] then
			self._phases[id] = nil
		end
	end
	table.sort(list, nearer)

	self._turn = 1 - self._turn
	local drawn, made = self._drawn, 0
	drawn[1], drawn[2], drawn[3] = 0, 0, 0
	for rank, entry in list do
		local seen = entry.Seen
		local detail = HatchlingPose.Detail(rank, entry.Far, Tuning)
		local body = self._bodies[seen.Id]
		local lent = body ~= nil and body.Detail == detail
		if body and body.Detail ~= detail then
			self:_giveBack(seen.Id)
			body = nil
		end
		if not body then
			local free = self._free[detail]
			body = table.remove(free)
			if not body then
				if made >= NEW then
					continue
				end
				made += 1
				body = Hatchling.new(detail, self._folder)
			end
			body.Id = seen.Id
			self._bodies[seen.Id] = body
		end
		drawn[detail] += 1
		-- Those far off are moved every other frame, half of them in each.
		if not lent or entry.Far < SLOW or (seen.Id + self._turn) % 2 == 0 then
			body:Draw(seen, mirror.Clock, Tuning, self._batch)
		end
	end
	-- Those given back that nobody else took this frame.
	for _, body in self._leaving do
		if not body.Id then
			body:Away(self._batch)
		end
	end
	table.clear(self._leaving)
	self:_burning(eye)
	Body.Move(self._batch)
	ViewCull.Count("Hatchlings", #list, mirror.Count)
	self:_skitter()
end

-- Those the fire has got lie there and burn: the nearest of them (BurnController draws it).
function HatchlingController:_burning(eye: Vector3)
	local burn, dead = self._burn, self._dead
	table.clear(dead)
	for _, entry in self._near do
		if entry.Seen.Phase == "Dead" and entry.Seen.Since < burn.Tuning.SpiderFor then
			table.insert(dead, entry) -- nearest first, as the list is
			if #dead >= burn.Tuning.Spiders then
				break
			end
		end
	end
	for _, entry in dead do
		local seen = entry.Seen
		burn:Spider(seen.Id, Vector3.new(seen.X, seen.Y, seen.Z))
	end
end

-- The sound of the swarm, from the few nearest places it is at.
function HatchlingController:_skitter()
	if not self._audio:Has("Hatchling.Skitter") then
		return
	end
	local places: { { At: Vector3, Many: number } } = {}
	local camera = Workspace.CurrentCamera
	local eye = if camera then camera.CFrame.Position else Vector3.zero
	for _, seen in self._mirror.Seen do
		if not seen.Moving then
			continue
		end
		local at = Vector3.new(seen.X, seen.Y, seen.Z)
		if (at - eye).Magnitude > HEARD then
			continue
		end
		local by = nil
		for _, one in places do
			if (one.At - at).Magnitude < APART then
				by = one
				break
			end
		end
		if by then
			by.Many += 1
		else
			table.insert(places, { At = at, Many = 1 })
		end
	end
	table.sort(places, function(a, b)
		return (a.At - eye).Magnitude < (b.At - eye).Magnitude
	end)
	for n = 1, SKITTERS do
		local one, from = places[n], self._skitters[n]
		if one and not from then
			local at = self._trove:Add(Instance.new("Attachment"))
			at.Name = "HatchlingSkitter"
			at.WorldPosition = one.At
			at.Parent = Workspace.Terrain
			from = { At = at, Handle = self._audio:Loop("Hatchling.Skitter", at, 0) }
			self._skitters[n] = from
		end
		if from and one then
			from.At.WorldPosition = one.At
		end
		if from and from.Handle then
			from.Handle:SetVolume(if one then math.min(1, 0.25 + one.Many / CROWD) else 0, 0.2)
		end
	end
end

function HatchlingController:_drawGizmos()
	if not (DebugDraw.Enabled and Ceive.Enabled ~= false) then
		return
	end
	if DebugDraw.Ranges and self._mirror.Count > 0 then
		for _, player in Players:GetPlayers() do
			local root = player.Character and player.Character.PrimaryPart
			if root then
				local feet = CFrame.new(root.Position - FEET)
				Ceive.PushProperty("Color3", Color3.fromRGB(120, 255, 110))
				Ceive.Sphere:Draw(feet, Tuning.Ring, 16, 360)
				Ceive.PushProperty("Color3", Color3.fromRGB(255, 80, 70))
				Ceive.Sphere:Draw(feet, Tuning.LeapMost, 16, 360)
			end
		end
	end
	if DebugDraw.Ways then
		for _, seen in self._mirror.Seen do
			local at = Vector3.new(seen.X, seen.Y, seen.Z)
			Ceive.PushProperty("Color3", Color3.fromRGB(70, 150, 255))
			Ceive.Ray:Draw(at, at + Vector3.new(seen.NX, seen.NY, seen.NZ) * 1.5)
			Ceive.PushProperty("Color3", Color3.fromRGB(255, 150, 60))
			Ceive.Ray:Draw(at, at + Vector3.new(seen.FX, seen.FY, seen.FZ) * 1.5)
		end
	end
end

function HatchlingController:_drawPanel()
	local counts, names = {} :: { [string]: number }, {} :: { string }
	for _, seen in self._mirror.Seen do
		if not counts[seen.Phase] then
			table.insert(names, seen.Phase)
		end
		counts[seen.Phase] = (counts[seen.Phase] or 0) + 1
	end
	table.sort(names)
	for k, name in names do
		names[k] = string.format("%d %s", counts[name], name)
	end
	local how = {}
	for k, name in DETAILS do
		how[k] = string.format("%d %s", self._drawn[k], name)
	end
	local function told(name: string): number
		local value = Workspace:GetAttribute(name)
		return if typeof(value) == "number" then value else 0
	end
	Iris.Text({ string.format("%d alive, %d near enough to be sent: %s", told("SwarmAlive"), self._mirror.Count, table.concat(names, ", ")) })
	Iris.Text({ "Drawn: " .. table.concat(how, ", ") })
	Iris.Text({
		string.format(
			"Drawing %.1f ms a frame; the server %.1f ms, %.1f at worst; %.1f KB a second",
			self._cost,
			told("SwarmStep"),
			told("SwarmWorst"),
			told("SwarmSent")
		),
	})
	if Iris.Button({ "Burst the nearest egg" }).clicked() then
		self._service.Burst:Fire(false)
	end
	if Iris.Button({ "Burst all" }).clicked() then
		self._service.Burst:Fire(true)
	end
	if Iris.Button({ "Kill the nearest one" }).clicked() then
		self._service.Kill:Fire()
	end
	if Iris.Button({ "Clear" }).clicked() then
		self._service.Clear:Fire()
	end
	Iris.SeparatorText({ "Gizmos" })
	IrisBind.Checkbox(DebugDraw, "Enabled", "Draw gizmos")
	for _, g in GIZMO_GROUPS do
		IrisBind.Checkbox(DebugDraw, g[1], g[2])
	end
	Iris.SeparatorText({ "Tuning (Near, NearRange, Middle and Damage: your screen; the rest: the server)" })
	IrisBind.Checkbox(Tuning.Skin, "Smooth", "Smooth shells (off: plain parts)")
	for _, e in HatchlingConfig.Sliders do
		if IrisBind.Slider(Tuning, e[1], e[1], e[2], e[3], e[4]) and not LOCAL[e[1]] then
			self._service.SetTuning:Fire(e[1], Tuning[e[1]])
		end
	end
	if Iris.Button({ "Print changes" }).clicked() then
		print("[HatchlingConfig]\n" .. EggFeel.Changes(HatchlingConfig, Tuning))
	end
	if Iris.Button({ "Reset to defaults" }).clicked() then
		for key, value in TableUtil.Copy(HatchlingConfig, true) :: any do
			Tuning[key] = value
		end
		for _, e in HatchlingConfig.Sliders do
			if not LOCAL[e[1]] then
				self._service.SetTuning:Fire(e[1], Tuning[e[1]])
			end
		end
	end
end

function HatchlingController:KnitStart()
	local trove = self._trove
	self._audio = Knit.GetController("AudioController")
	self._service = Knit.GetService("HatchlingService")
	self._burn = Knit.GetController("BurnController")
	local folder = trove:Add(Instance.new("Folder"))
	folder.Name = "Hatchlings"
	folder.Parent = Workspace
	self._folder = folder
	for detail, def in HatchlingPose.Defs do -- before the first of them comes
		local fine = HatchlingPose.Skin(detail, Tuning)
		if fine and Tuning.Skin.Smooth then
			SkinMesh.Warm(def, fine)
		end
	end

	trove:Connect(self._service.Swarm, function(packet: buffer)
		SwarmWire.Take(self._mirror, packet, os.clock())
	end)
	trove:Connect(RunService.RenderStepped, function()
		local from = os.clock()
		self:_step()
		self._spent += os.clock() - from
		self._frames += 1
		self:_drawGizmos()
	end)
	local second = trove:Add(Timer.new(1))
	trove:Connect(second.Tick, function()
		self._cost = self._spent / math.max(1, self._frames) * 1000
		self._spent, self._frames = 0, 0
		local me, drawn = Players.LocalPlayer, self._drawn
		me:SetAttribute("SwarmSeen", self._mirror.Count)
		me:SetAttribute("SwarmDrawn", drawn[1] + drawn[2] + drawn[3])
		me:SetAttribute("SwarmDraw", math.round(self._cost * 100) / 100)
	end)
	second:Start()
	trove:Add(function()
		table.clear(self._bodies)
		self._free = { {}, {}, {} }
	end)
	trove:Add(Knit.GetController("DebugPanelController"):Register("Hatchlings", function()
		self:_drawPanel()
	end))
	-- Gizmos can be forced on without the panel: Workspace attribute HatchlingDebug.
	local function fromAttribute()
		if Workspace:GetAttribute("HatchlingDebug") == true then
			DebugDraw.Enabled = true
		end
	end
	trove:Connect(Workspace:GetAttributeChangedSignal("HatchlingDebug"), fromAttribute)
	fromAttribute()
end

return HatchlingController
