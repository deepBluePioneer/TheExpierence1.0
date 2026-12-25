--!strict
--[[
	NavCageCrack (server): the caged ball's focused attack on the glass
	(NavCrawlerConfig Behavior = "CageCrack"). A variant of Caged (NavCage,
	kept as it is): instead of grappling all round, it picks one pane at a
	time and hammers one spot on it, and the glass cracks where the arms hit.

	  Pick       a pane tagged CageWall in reach, never the last one, and a
	             spot on its inside face (CageCrackFrontOnly: only panes with
	             the Front attribute, the cell's front window)
	  Telegraph  the limbs facing it rear back (CageCrackTelegraph)
	  Windup     each arm coils briefly (CageCrackWindup)...
	  Fire       ...and flies hard (CageCrackSpeed) at the spot, landing within
	             CageCrackSpread of it; its tip sticks where it hits, and when
	             it lands the glass cracks there
	  Gap        CageCrackGapMin..Max, then the next arm, CageCrackArmsMin..Max
	             arms in all
	  Hold       they all hold on together (CageCrackHold after the last lands)
	  Release    one after another (CageCrackReleaseGap apart) they let go
	  Rest       CageCrackRest, then the next pane
	Each barrage hits harder than the last: its force is
	1 + CageCrackEscalate per barrage before it (at most CageCrackForceMax),
	and new cracks, how much a hit grows one and how big one may get all
	scale with it.
	The glass only cracks; it doesn't shatter (yet).

	Cracks live on the pane (server attributes, so every client draws the
	same ones, late joiners included): CrackCount, and for each crack i
	Crack<i> (point, the pane's object space), CrackFace<i> (the face's
	normal, object space: the side it was hit from) and CrackSize<i>
	(studs; set last, so a change means "this crack is new or grew"). A hit
	within CageCrackMerge of a crack grows it (CageCrackGrow, up to
	CageCrackMaxSize) instead of starting another; at most CageCrackMax per
	pane.

	The ball's arms use the strike protocol (as NavCage): Strike
	("Telegraph" | "Volley" | ""), StrikeLook, StrikeShot, StrikeShotStart,
	StrikeAim / StrikeAimShot / StrikeAimHit (true) / StrikeShotTime,
	ArmTargetId 0, GrabRip<shot> = "" when an arm lets go (cleared later),
	StrikeForce (the barrage's force, set just before StrikeAimShot),
	CageAlert (true from its first barrage on: the lab goes to alert; cleared in Destroy).
]]

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.Source.Shared.NavCrawlerConfig)
local Tags = require(ReplicatedStorage.Source.Tags)
local BallState = require(ReplicatedStorage.Source.Shared.BallState)

local CLEAR_AFTER = 4 -- seconds a GrabRip<shot> attribute stays (clients have read it)

export type Phase = "None" | "Telegraph" | "Windup" | "Gap" | "Hold" | "Release" | "Rest"

type Landing = { Pane: BasePart, Point: Vector3, Normal: Vector3, At: number }

type NavCageCrackData = {
	Ball: BasePart,
	Phase: Phase,
	Shots: number, -- arms fired over this ball's life
	Cracks: number, -- hits that cracked (new or grew)
	Barrages: number, -- barrages begun (each one's force grows from this)
	_random: Random,
	_phaseEnd: number,
	_pane: BasePart?, -- the pane under attack
	_lastPane: BasePart?,
	_focus: Vector3?, -- the spot it hammers
	_normal: Vector3?, -- that face's normal (toward the ball)
	_wanted: number, -- arms this barrage
	_fired: number,
	_out: { number }, -- shots stuck on the glass, in the order they landed
	_landings: { Landing }, -- arms in flight
	_lastArrive: number,
	_toClear: { { Name: string, At: number } },
}

local NavCageCrack = {}
NavCageCrack.__index = NavCageCrack

export type NavCageCrack = typeof(setmetatable({} :: NavCageCrackData, NavCageCrack))

function NavCageCrack.new(ball: BasePart): NavCageCrack
	local self: NavCageCrackData = {
		Ball = ball,
		Phase = "None",
		Shots = 0,
		Cracks = 0,
		Barrages = 0,
		_random = Random.new(),
		_phaseEnd = Workspace:GetServerTimeNow() + 1,
		_pane = nil,
		_lastPane = nil,
		_focus = nil,
		_normal = nil,
		_wanted = 0,
		_fired = 0,
		_out = {},
		_landings = {},
		_lastArrive = 0,
		_toClear = {},
	}
	BallState.Set(ball, "ArmTargetId", 0)
	BallState.Set(ball, "Strike", "")
	return setmetatable(self, NavCageCrack)
end

-- Rays that only these panes stop.
local function paneParams(panes: { Instance }): RaycastParams
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = panes
	return params
end

-- A pane in reach (not the last one if there's a choice) and a spot on its inside face.
function NavCageCrack._pickPane(self: NavCageCrack, center: Vector3): boolean
	local panes = CollectionService:GetTagged(Tags.CageWall)
	local choices = {}
	for _, pane in panes do
		local allowed = not Config.CageCrackFrontOnly or pane:GetAttribute("Front") == true
		if allowed and pane:IsA("BasePart") and (pane.Position - center).Magnitude <= Config.CageCrackRange then
			table.insert(choices, pane)
		end
	end
	if #choices > 1 and self._lastPane then
		local index = table.find(choices, self._lastPane)
		if index then
			table.remove(choices, index)
		end
	end
	for _ = 1, 8 do
		if #choices == 0 then
			return false
		end
		local pane = choices[self._random:NextInteger(1, #choices)]
		-- A random point on the pane, kept off its edges (the frame is there).
		local size = pane.Size
		local margin = Config.CageCrackEdge
		local local_ = Vector3.new(
			self._random:NextNumber(-1, 1) * math.max(size.X / 2 - margin, 0),
			self._random:NextNumber(-1, 1) * math.max(size.Y / 2 - margin, 0),
			self._random:NextNumber(-1, 1) * math.max(size.Z / 2 - margin, 0)
		)
		local target = pane.CFrame:PointToWorldSpace(local_)
		local hit = Workspace:Raycast(center, (target - center) * 1.5, paneParams({ pane }))
		if hit then
			self._pane = pane
			self._focus = hit.Position
			self._normal = hit.Normal
			return true
		end
	end
	return false
end

-- Where one arm of the barrage lands: near the focus, on the pane's face.
function NavCageCrack._landingSpot(self: NavCageCrack, center: Vector3): (Vector3?, Vector3?)
	local pane, focus, normal = self._pane, self._focus, self._normal
	if pane == nil or focus == nil or normal == nil or pane.Parent == nil then
		return nil, nil
	end
	local side = normal:Cross(if math.abs(normal.Y) < 0.9 then Vector3.yAxis else Vector3.xAxis).Unit
	local up = normal:Cross(side).Unit
	local angle = self._random:NextNumber(0, math.pi * 2)
	local radius = Config.CageCrackSpread * math.sqrt(self._random:NextNumber())
	local target = focus + (side * math.cos(angle) + up * math.sin(angle)) * radius
	local hit = Workspace:Raycast(center, (target - center) * 1.5, paneParams({ pane }))
	if hit then
		return hit.Position, hit.Normal
	end
	return focus, normal
end

function NavCageCrack._announce(self: NavCageCrack, now: number)
	local ball = self.Ball
	self.Shots += 1
	BallState.Set(ball, "StrikeLook", self._focus)
	BallState.Set(ball, "StrikeShotStart", now + Config.CageCrackWindup)
	BallState.Set(ball, "StrikeShot", self.Shots)
	self.Phase = "Windup"
	self._phaseEnd = now + Config.CageCrackWindup
end

function NavCageCrack._fire(self: NavCageCrack, now: number, center: Vector3)
	local point, normal = self:_landingSpot(center)
	local pane = self._pane
	if point == nil or normal == nil or pane == nil then
		return
	end
	local flight = (point - center).Magnitude / math.max(Config.CageCrackSpeed, 1)
	local ball = self.Ball
	BallState.Set(ball, "StrikeShotTime", flight)
	BallState.Set(ball, "StrikeAimHit", true)
	BallState.Set(ball, "StrikeAim", point)
	BallState.Set(ball, "StrikeForce", self:_force()) -- how hard it lands (clients shake cameras by it)
	BallState.Set(ball, "StrikeAimShot", self.Shots)
	self._fired += 1
	table.insert(self._out, self.Shots)
	table.insert(self._landings, { Pane = pane, Point = point, Normal = normal, At = now + flight })
	self._lastArrive = math.max(self._lastArrive, now + flight)
end

-- How hard this barrage hits: 1 for the first, more for each after it.
function NavCageCrack._force(self: NavCageCrack): number
	return math.min(1 + Config.CageCrackEscalate * math.max(self.Barrages - 1, 0), Config.CageCrackForceMax)
end

-- A hit on the glass: grows the crack it lands near, or starts a new one.
function NavCageCrack._crack(self: NavCageCrack, pane: BasePart, point: Vector3, normal: Vector3)
	local force = self:_force()
	local maxSize = Config.CageCrackMaxSize * force
	if pane.Parent == nil then
		return
	end
	local here = pane.CFrame:PointToObjectSpace(point)
	local face = pane.CFrame:VectorToObjectSpace(normal)
	local count = tonumber(pane:GetAttribute("CrackCount")) or 0
	for i = 1, count do
		local at = pane:GetAttribute("Crack" .. i)
		local size = tonumber(pane:GetAttribute("CrackSize" .. i)) or 0
		if typeof(at) == "Vector3" and (at - here).Magnitude <= Config.CageCrackMerge then
			pane:SetAttribute("CrackSize" .. i, math.max(size, math.min(size + Config.CageCrackGrow * force, maxSize)))
			self.Cracks += 1
			return
		end
	end
	if count >= Config.CageCrackMax then
		return
	end
	count += 1
	pane:SetAttribute("Crack" .. count, here)
	pane:SetAttribute("CrackFace" .. count, face)
	pane:SetAttribute("CrackSize" .. count, math.min(Config.CageCrackStart * force, maxSize)) -- last: clients take it as "draw it now"
	pane:SetAttribute("CrackCount", count)
	self.Cracks += 1
end

-- Arms that have landed crack the glass; old GrabRip attributes go.
function NavCageCrack._land(self: NavCageCrack, now: number)
	local landings = self._landings
	while #landings > 0 and landings[1].At <= now do
		local landing = table.remove(landings, 1) :: Landing
		self:_crack(landing.Pane, landing.Point, landing.Normal)
	end
	local clear = self._toClear
	local ball = self.Ball
	while #clear > 0 and clear[1].At <= now do
		ball:SetAttribute((table.remove(clear, 1) :: { Name: string, At: number }).Name, nil)
	end
end

function NavCageCrack._letGo(self: NavCageCrack, now: number, shot: number)
	local name = "GrabRip" .. shot
	BallState.Set(self.Ball, name, "")
	table.insert(self._toClear, { Name = name, At = now + CLEAR_AFTER })
end

function NavCageCrack.Step(self: NavCageCrack, _feet: Vector3, center: Vector3)
	local now = Workspace:GetServerTimeNow()
	self:_land(now)
	if now < self._phaseEnd then
		return
	end
	local ball = self.Ball
	local phase = self.Phase
	if phase == "None" or phase == "Rest" then
		if not self:_pickPane(center) then
			BallState.Set(ball, "Strike", "")
			self.Phase = "None"
			self._phaseEnd = now + 1 -- no glass in reach: try again in a moment
			return
		end
		self.Barrages += 1
		self._wanted = self._random:NextInteger(
			Config.CageCrackArmsMin,
			math.max(Config.CageCrackArmsMin, Config.CageCrackArmsMax)
		)
		self._fired = 0
		self._lastArrive = now
		BallState.Set(ball, "StrikeLook", self._focus)
		BallState.Set(ball, "StrikeShot", self.Shots) -- no new arm yet
		BallState.Set(ball, "Strike", "Telegraph")
		ball:SetAttribute("CageAlert", true) -- the lab goes to alert (LabAlertController) from the first barrage
		self.Phase = "Telegraph"
		self._phaseEnd = now + Config.CageCrackTelegraph
	elseif phase == "Telegraph" then
		BallState.Set(ball, "Strike", "Volley")
		self:_announce(now)
	elseif phase == "Windup" then
		self:_fire(now, center)
		if self._fired >= self._wanted then
			self.Phase = "Hold"
			self._phaseEnd = self._lastArrive + Config.CageCrackHold
		else
			self.Phase = "Gap"
			self._phaseEnd = now
				+ self._random:NextNumber(
					Config.CageCrackGapMin,
					math.max(Config.CageCrackGapMin, Config.CageCrackGapMax)
				)
		end
	elseif phase == "Gap" then
		self:_announce(now)
	elseif phase == "Hold" or phase == "Release" then
		local shot = table.remove(self._out, 1)
		if shot then
			self:_letGo(now, shot)
			self.Phase = "Release"
			self._phaseEnd = now + Config.CageCrackReleaseGap
		else
			self._lastPane = self._pane
			self._pane = nil
			self.Phase = "Rest"
			self._phaseEnd = now + Config.CageCrackRest
		end
	end
end

function NavCageCrack.IsEmerging(_self: NavCageCrack): boolean
	return false
end

function NavCageCrack.Destroy(self: NavCageCrack)
	local ball = self.Ball
	for _, shot in self._out do
		BallState.Set(ball, "GrabRip" .. shot, nil)
	end
	for _, entry in self._toClear do
		BallState.Set(ball, entry.Name, nil)
	end
	ball:SetAttribute("CageAlert", nil)
	BallState.Set(ball, "Strike", "")
end

return NavCageCrack
