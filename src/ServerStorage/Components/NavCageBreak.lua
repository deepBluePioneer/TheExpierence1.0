--!strict
--[[
	NavCageBreak (server): the caged ball breaks out of its glass
	(NavCrawlerConfig Behavior = "CageBreak"). A sequence of two steps, the
	way a behavior tree would run them:

	  1. Crack   it runs CageCrack (NavCageCrack, unchanged) until a pane it
	             may attack is cracked enough: its cracks cover
	             CageBreakCoverage of the pane's face (each crack counted as a
	             disc as wide as its size) and it has at least
	             CageBreakMinCracks. It only moves on between barrages, once
	             every arm has let go.
	  2. Shatter on that pane:
	       Telegraph  every limb facing it rears back, longer than a barrage
	                  (CageBreakTelegraph)
	       Volley     CageBreakArms arms fire almost together
	                  (CageBreakGap apart, CageBreakSpeed) at the middle of
	                  the pane, landing within CageBreakSpread of it
	       Shatter    when the last lands the pane breaks: GeometryService
	                  FragmentAsync cuts it into shards (smaller ones around
	                  the cracks and where they hit), which fly outward
	                  (CageBreakBurst, strongest at the middle) and fall; the
	                  pane itself goes, so nothing targets it again, and the
	                  shards are cleared after CageBreakDebrisLife
	       Release    the arms let go (CageBreakReleaseGap apart)
	       Broken     the ball rests; this behavior has nothing left to do

	Attributes (ball): CageCrack's while cracking; then the same strike set
	(Strike Telegraph / Volley / "", StrikeLook, StrikeShot,
	StrikeShotStart, StrikeAim, StrikeAimShot, StrikeAimHit true,
	StrikeShotTime, StrikeForce = CageBreakForce), GrabRip<shot> = "" when an arm lets go, and when the
	glass breaks CageShatterAt (Vector3, the middle it hit) then CageShatter
	(a count, set last: clients play Cage.GlassShatter there). CageBroken
	(true once the glass is gone). CageAlert stays true from the first barrage
	until Destroy.
]]

local CollectionService = game:GetService("CollectionService")
local GeometryService = game:GetService("GeometryService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Promise = require(ReplicatedStorage.Packages.promise)
local Trove = require(ReplicatedStorage.Packages.Trove)
local Config = require(ReplicatedStorage.Source.Shared.NavCrawlerConfig)
local Tags = require(ReplicatedStorage.Source.Tags)
local BallState = require(ReplicatedStorage.Source.Shared.BallState)
local NavCageCrack = require(script.Parent.NavCageCrack)

local CLEAR_AFTER = 4 -- seconds a GrabRip<shot> attribute stays

export type Phase = "Crack" | "Telegraph" | "Windup" | "Gap" | "Breaking" | "Release" | "Broken"

type NavCageBreakData = {
	Ball: BasePart,
	Phase: Phase,
	Shots: number,
	Shatters: number,
	_trove: any,
	_random: Random,
	_crack: NavCageCrack.NavCageCrack?,
	_phaseEnd: number,
	_pane: BasePart?,
	_middle: Vector3?,
	_normal: Vector3?, -- the pane's inside face normal (toward the ball)
	_fired: number,
	_out: { number },
	_lastArrive: number,
	_toClear: { { Name: string, At: number } },
}

local NavCageBreak = {}
NavCageBreak.__index = NavCageBreak

export type NavCageBreak = typeof(setmetatable({} :: NavCageBreakData, NavCageBreak))

function NavCageBreak.new(ball: BasePart): NavCageBreak
	local trove = Trove.new()
	local self: NavCageBreakData = {
		Ball = ball,
		Phase = "Crack",
		Shots = 0,
		Shatters = 0,
		_trove = trove,
		_random = Random.new(),
		_crack = NavCageCrack.new(ball),
		_phaseEnd = 0,
		_pane = nil,
		_middle = nil,
		_normal = nil,
		_fired = 0,
		_out = {},
		_lastArrive = 0,
		_toClear = {},
	}
	ball:SetAttribute("CageBroken", false)
	return setmetatable(self, NavCageBreak)
end

-- How much of a pane's face its cracks cover (sum of crack discs / face area), and how many.
local function coverage(pane: BasePart): (number, number)
	local size = pane.Size
	local dims = { size.X, size.Y, size.Z }
	table.sort(dims)
	local face = dims[2] * dims[3]
	local count = tonumber(pane:GetAttribute("CrackCount")) or 0
	local covered = 0
	for i = 1, count do
		local r = tonumber(pane:GetAttribute("CrackSize" .. i)) or 0
		covered += math.pi * r * r
	end
	return covered / math.max(face, 1), count
end

-- A pane it may attack that is cracked enough, if there is one.
local function readyPane(center: Vector3): BasePart?
	local best, bestCover = nil, 0
	for _, pane in CollectionService:GetTagged(Tags.CageWall) do
		if not pane:IsA("BasePart") or (pane.Position - center).Magnitude > Config.CageCrackRange then
			continue
		end
		if Config.CageCrackFrontOnly and pane:GetAttribute("Front") ~= true then
			continue
		end
		local cover, count = coverage(pane)
		if cover >= Config.CageBreakCoverage and count >= Config.CageBreakMinCracks and cover > bestCover then
			best, bestCover = pane, cover
		end
	end
	return best
end

-- The middle of the pane's inside face, as seen from the ball.
function NavCageBreak._aimAt(self: NavCageBreak, pane: BasePart, center: Vector3): boolean
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = { pane }
	local hit = Workspace:Raycast(center, (pane.Position - center) * 1.5, params)
	if hit == nil then
		return false
	end
	self._pane = pane
	self._middle = hit.Position
	self._normal = hit.Normal
	return true
end

function NavCageBreak._announce(self: NavCageBreak, now: number)
	local ball = self.Ball
	self.Shots += 1
	BallState.Set(ball, "StrikeLook", self._middle)
	BallState.Set(ball, "StrikeShotStart", now + Config.CageBreakWindup)
	BallState.Set(ball, "StrikeShot", self.Shots)
	self.Phase = "Windup"
	self._phaseEnd = now + Config.CageBreakWindup
end

function NavCageBreak._fire(self: NavCageBreak, now: number, center: Vector3)
	local middle, normal = self._middle :: Vector3, self._normal :: Vector3
	local side = normal:Cross(if math.abs(normal.Y) < 0.9 then Vector3.yAxis else Vector3.xAxis).Unit
	local up = normal:Cross(side).Unit
	local angle = self._random:NextNumber(0, math.pi * 2)
	local radius = Config.CageBreakSpread * math.sqrt(self._random:NextNumber())
	local point = middle + (side * math.cos(angle) + up * math.sin(angle)) * radius
	local flight = (point - center).Magnitude / math.max(Config.CageBreakSpeed, 1)
	local ball = self.Ball
	BallState.Set(ball, "StrikeShotTime", flight)
	BallState.Set(ball, "StrikeAimHit", true)
	BallState.Set(ball, "StrikeAim", point)
	BallState.Set(ball, "StrikeForce", Config.CageBreakForce) -- the smash lands hardest of all
	BallState.Set(ball, "StrikeAimShot", self.Shots)
	self._fired += 1
	table.insert(self._out, self.Shots)
	self._lastArrive = math.max(self._lastArrive, now + flight)
end

-- Where the pane breaks: sites over all of it, plus more at each crack and around the middle.
local function shatterSites(pane: BasePart, middle: Vector3, random: Random): { Vector3 }
	local sites = GeometryService:GenerateFragmentSites(pane, { SiteSpacing = Config.CageBreakShardSize })
	local count = tonumber(pane:GetAttribute("CrackCount")) or 0
	for i = 1, count do
		local at = pane:GetAttribute("Crack" .. i)
		if typeof(at) == "Vector3" then
			table.insert(sites, pane.CFrame:PointToWorldSpace(at))
		end
	end
	local half = pane.Size / 2
	for _ = 1, Config.CageBreakMiddleShards do
		local offset = Vector3.new(random:NextNumber(-1, 1), random:NextNumber(-1, 1), random:NextNumber(-1, 1))
			* Config.CageBreakSpread
			* 1.5
		local here = pane.CFrame:PointToObjectSpace(middle + offset)
		here = Vector3.new(
			math.clamp(here.X, -half.X, half.X),
			math.clamp(here.Y, -half.Y, half.Y),
			math.clamp(here.Z, -half.Z, half.Z)
		)
		table.insert(sites, pane.CFrame:PointToWorldSpace(here))
	end
	return sites
end

-- Breaks the pane into shards that fly outward and fall, then clears them.
function NavCageBreak._shatter(self: NavCageBreak)
	local pane, middle, normal = self._pane, self._middle, self._normal
	if pane == nil or middle == nil or normal == nil or pane.Parent == nil then
		return
	end
	local ball = self.Ball
	self.Shatters += 1
	ball:SetAttribute("CageShatterAt", middle)
	ball:SetAttribute("CageShatter", self.Shatters) -- last: clients play the shatter here
	local random = self._random
	local parent = pane.Parent
	local trove = self._trove
	trove:AddPromise(Promise.new(function(resolve, reject)
		local ok, result = pcall(function()
			return GeometryService:FragmentAsync(pane, shatterSites(pane, middle, random), {
				CollisionFidelity = Enum.CollisionFidelity.Hull,
				SplitApart = true,
			})
		end)
		if ok then
			resolve(result)
		else
			reject(result)
		end
	end)
		:andThen(function(fragments: { { Instance: MeshPart, Index: number } })
			local folder = Instance.new("Folder")
			folder.Name = "CageShards"
			local out = -normal -- away from the ball
			for _, item in fragments do
				local shard = item.Instance
				shard.Anchored = false
				shard.CanCollide = true
				shard.CanQuery = false
				shard.CanTouch = false
				shard.Parent = folder
				local away = shard.Position - middle
				local falloff = math.clamp(1 - away.Magnitude / Config.CageBreakBurstRadius, 0.15, 1)
				local spread =
					Vector3.new(random:NextNumber(-1, 1), random:NextNumber(-0.3, 1), random:NextNumber(-1, 1))
				shard.AssemblyLinearVelocity = (out + spread * 0.5).Unit * Config.CageBreakBurst * falloff
				shard.AssemblyAngularVelocity = Vector3.new(
					random:NextNumber(-1, 1),
					random:NextNumber(-1, 1),
					random:NextNumber(-1, 1)
				) * 8
			end
			folder.Parent = parent
			pane:Destroy() -- the CageWall tag goes with it: nothing aims at it again, its cracks are undrawn
			ball:SetAttribute("CageBroken", true)
			trove:Add(folder)
			trove:AddPromise(Promise.delay(Config.CageBreakDebrisLife):andThen(function()
				folder:Destroy()
			end))
		end)
		:catch(function(err)
			-- FragmentAsync failed (e.g. no CSG): the pane just goes, so the cell still opens.
			warn("[NavCageBreak] couldn't shatter " .. pane:GetFullName() .. ": " .. tostring(err))
			pane:Destroy()
			ball:SetAttribute("CageBroken", true)
		end))
end

function NavCageBreak._letGo(self: NavCageBreak, now: number, shot: number)
	local name = "GrabRip" .. shot
	BallState.Set(self.Ball, name, "")
	table.insert(self._toClear, { Name = name, At = now + CLEAR_AFTER })
end

function NavCageBreak._clearOld(self: NavCageBreak, now: number)
	local clear = self._toClear
	while #clear > 0 and clear[1].At <= now do
		self.Ball:SetAttribute((table.remove(clear, 1) :: { Name: string, At: number }).Name, nil)
	end
end

-- Cracking: CageCrack runs until a pane is ready and every arm is back.
function NavCageBreak._stepCrack(self: NavCageBreak, now: number, feet: Vector3, center: Vector3)
	local crack = self._crack :: NavCageCrack.NavCageCrack
	crack:Step(feet, center)
	if crack.Phase ~= "Rest" then
		return
	end
	local pane = readyPane(center)
	if pane == nil or not self:_aimAt(pane, center) then
		return
	end
	self.Shots = crack.Shots -- carry on the shot numbers, so the client sees new arms
	crack:Destroy()
	self._crack = nil
	self.Ball:SetAttribute("CageAlert", true) -- still on alert (the crack step's Destroy cleared it)
	local ball = self.Ball
	BallState.Set(ball, "StrikeLook", self._middle)
	BallState.Set(ball, "StrikeShot", self.Shots)
	BallState.Set(ball, "Strike", "Telegraph")
	self.Phase = "Telegraph"
	self._phaseEnd = now + Config.CageBreakTelegraph
end

function NavCageBreak.Step(self: NavCageBreak, feet: Vector3, center: Vector3)
	local now = Workspace:GetServerTimeNow()
	self:_clearOld(now)
	if self.Phase == "Crack" then
		self:_stepCrack(now, feet, center)
		return
	end
	if now < self._phaseEnd then
		return
	end
	local ball = self.Ball
	local phase = self.Phase
	if phase == "Telegraph" then
		BallState.Set(ball, "Strike", "Volley")
		self:_announce(now)
	elseif phase == "Windup" then
		self:_fire(now, center)
		if self._fired >= Config.CageBreakArms then
			self.Phase = "Breaking"
			self._phaseEnd = self._lastArrive
		else
			self.Phase = "Gap"
			self._phaseEnd = now + Config.CageBreakGap
		end
	elseif phase == "Gap" then
		self:_announce(now)
	elseif phase == "Breaking" then
		self:_shatter()
		self.Phase = "Release"
		self._phaseEnd = now + Config.CageBreakReleaseGap
	elseif phase == "Release" then
		local shot = table.remove(self._out, 1)
		if shot then
			self:_letGo(now, shot)
			self._phaseEnd = now + Config.CageBreakReleaseGap
		else
			BallState.Set(ball, "Strike", "")
			self.Phase = "Broken"
			self._phaseEnd = math.huge
		end
	end
end

function NavCageBreak.IsEmerging(_self: NavCageBreak): boolean
	return false
end

function NavCageBreak.Destroy(self: NavCageBreak)
	local ball = self.Ball
	if self._crack then
		self._crack:Destroy()
		self._crack = nil
	end
	self._trove:Destroy()
	for _, shot in self._out do
		BallState.Set(ball, "GrabRip" .. shot, nil)
	end
	for _, entry in self._toClear do
		BallState.Set(ball, entry.Name, nil)
	end
	BallState.Set(ball, "Strike", "")
	ball:SetAttribute("CageShatter", nil)
	ball:SetAttribute("CageShatterAt", nil)
	ball:SetAttribute("CageBroken", nil)
	ball:SetAttribute("CageAlert", nil)
end

return NavCageBreak
