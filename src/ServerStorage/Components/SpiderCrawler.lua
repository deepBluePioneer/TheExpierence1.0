--!strict
--[[
	SpiderCrawler (server)

	Moves one spider over any surface: floors, walls, ceilings and props. The
	spider is an invisible anchored root part (tag Spider); its CFrame is the
	body: UpVector = the surface normal it stands on, LookVector = its heading.
	The client draws the rigged model on it and steps the legs (SpiderBody).

	One behaviour: Wander. It turns a little now and then, pauses now and then,
	and walks. Each step it feels around with rays:
	  - a wall (or anything steep) ahead  -> it climbs onto it
	  - the surface under it              -> it hugs it (slopes, props)
	  - nothing under it (an edge)        -> it wraps over onto the face below
	  - none of these                     -> it turns round
	It stays inside the level's room and corridor boxes (AmbienceZone), so it
	never walks out of a window or off the building.

	Patterns: component (one per spider, owned by SpiderService), seeded
	Random for its wandering.
]]

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Tags = require(ReplicatedStorage.Source.Tags)

local STEEP = 0.55 -- a hit whose normal is this far from "up" (dot below) is a wall to climb
local STUCK_TURNS = 3 -- failed steps in a row before it picks a random new heading

export type Settings = { [string]: any }

local SpiderCrawler = {}
SpiderCrawler.__index = SpiderCrawler

export type SpiderCrawler = typeof(setmetatable(
	{} :: {
		Root: BasePart,
		_settings: Settings,
		_random: Random,
		_params: RaycastParams,
		_position: Vector3,
		_up: Vector3,
		_forward: Vector3,
		_turn: number,
		_nextDecision: number,
		_pausedUntil: number,
		_room: string?,
		_climbing: boolean,
		_failed: number,
		_clock: number,
	},
	SpiderCrawler
))

-- Anything inside one of the level's room/corridor boxes (with a margin)?
-- With a room name, only that room's boxes count.
local function insideLevel(position: Vector3, margin: number, room: string?): boolean
	for _, zone in CollectionService:GetTagged(Tags.AmbienceZone) do
		if zone:IsA("BasePart") and (room == nil or zone:GetAttribute("Room") == room) then
			local p = zone.CFrame:PointToObjectSpace(position)
			local half = zone.Size / 2
			if math.abs(p.X) <= half.X + margin and math.abs(p.Y) <= half.Y + margin and math.abs(p.Z) <= half.Z + margin then
				return true
			end
		end
	end
	return false
end

local function flatten(v: Vector3, normal: Vector3): Vector3
	return v - normal * v:Dot(normal)
end

function SpiderCrawler.new(root: BasePart, settings: Settings, seed: number, at: CFrame): SpiderCrawler
	local self = setmetatable({
		Root = root,
		_settings = settings,
		_random = Random.new(seed),
		_params = RaycastParams.new(),
		_position = at.Position,
		_up = at.UpVector,
		_forward = at.LookVector,
		_turn = 0,
		_nextDecision = 0,
		_pausedUntil = 0,
		_room = nil,
		_climbing = false,
		_failed = 0,
		_clock = 0,
	}, SpiderCrawler)
	self._params.FilterType = Enum.RaycastFilterType.Exclude
	self._params.RespectCanCollide = true -- zones, markers and other ghosts don't count as ground
	self:SetIgnore({})
	self:_apply()
	return self
end

-- Characters and other things it walks through rather than on.
function SpiderCrawler.SetIgnore(self: SpiderCrawler, list: { Instance })
	local all = table.clone(list)
	table.insert(all, self.Root)
	self._params.FilterDescendantsInstances = all
end

-- The room it may roam (RoamRoomOnly), in place of SpawnRoom; nil = SpawnRoom.
function SpiderCrawler.SetRoom(self: SpiderCrawler, room: string?)
	self._room = room
end

function SpiderCrawler.Teleport(self: SpiderCrawler, at: CFrame)
	self._position, self._up, self._forward = at.Position, at.UpVector, at.LookVector
	self:_apply()
end

function SpiderCrawler._cast(self: SpiderCrawler, from: Vector3, direction: Vector3): RaycastResult?
	return Workspace:Raycast(from, direction, self._params)
end

-- Takes a new pose if it's inside the level; false otherwise.
function SpiderCrawler._take(self: SpiderCrawler, position: Vector3, up: Vector3, forward: Vector3): boolean
	local s = self._settings
	if not insideLevel(position, s.ZoneMargin, if s.RoamRoomOnly then (self._room or s.SpawnRoom) else nil) then
		return false
	end
	local f = flatten(forward, up)
	if f.Magnitude < 1e-3 then
		f = flatten(self._forward, up)
	end
	if f.Magnitude < 1e-3 then
		f = flatten(Vector3.xAxis, up)
	end
	self._position, self._up, self._forward = position, up.Unit, f.Unit
	return true
end

function SpiderCrawler._wander(self: SpiderCrawler, dt: number)
	local s = self._settings
	local onWall = math.abs(self._up.Y) < 0.7
	if not onWall then
		self._climbing = false
	end
	if self._clock >= self._nextDecision then
		-- On a wall it sometimes commits to climbing until it reaches the next
		-- surface (usually the ceiling), instead of wandering back down.
		if onWall and not self._climbing and self._random:NextNumber() < s.ClimbChance then
			self._climbing = true
		end
		self._nextDecision = self._clock + s.WanderChange * self._random:NextNumber(0.5, 1.5)
		-- Mostly gentle turns, sometimes a sharp one.
		local sharp = self._random:NextNumber() < 0.2
		self._turn = self._random:NextNumber(-1, 1) * s.TurnRate * (if sharp then 1 else 0.45)
		if self._random:NextNumber() < s.PauseChance * s.WanderChange then
			self._pausedUntil = self._clock + s.PauseTime * self._random:NextNumber(0.6, 1.4)
		end
	end
	if self._climbing then
		-- Steer toward "up the wall" at the turn rate.
		local upWall = flatten(Vector3.yAxis, self._up)
		if upWall.Magnitude > 1e-3 then
			upWall = upWall.Unit
			local side = self._forward:Cross(upWall):Dot(self._up)
			local angle = math.acos(math.clamp(self._forward:Dot(upWall), -1, 1))
			local turn = math.min(angle, s.TurnRate * 1.5 * dt) * (if side >= 0 then 1 else -1)
			self._forward = CFrame.fromAxisAngle(self._up, turn):VectorToWorldSpace(self._forward)
			return
		end
	end
	self._forward = CFrame.fromAxisAngle(self._up, self._turn * dt):VectorToWorldSpace(self._forward)
end

-- One movement step: climb, hug, wrap or turn round.
function SpiderCrawler._move(self: SpiderCrawler, distance: number): boolean
	local s = self._settings
	local p, up, f = self._position, self._up, self._forward
	local height = s.BodyHeight

	-- A wall (or a steep prop) ahead: climb onto it, heading the way "up" was.
	local ahead = self:_cast(p, f * (distance + s.ProbeAhead))
	if ahead and ahead.Normal:Dot(up) < STEEP then
		local n = ahead.Normal
		return self:_take(ahead.Position + n * height, n, up)
	end

	-- The surface under where it's going: hug it.
	local candidate = p + f * distance
	local below = self:_cast(candidate + up * height * 0.5, -up * (height * 1.5 + s.SnapDistance))
	if below then
		local n = below.Normal
		return self:_take(below.Position + n * height, n, f)
	end

	-- Nothing under it: an edge. Feel back under the lip for the face below and
	-- wrap onto it, heading down it (the old "down").
	local under = candidate - up * (height + s.SnapDistance)
	local lip = self:_cast(under, -f * (distance + height * 2 + s.ProbeAhead))
	if lip and lip.Normal:Dot(up) < STEEP then
		local n = lip.Normal
		return self:_take(lip.Position + n * height, n, -up)
	end
	return false
end

function SpiderCrawler.Step(self: SpiderCrawler, dt: number)
	self._clock += dt
	local s = self._settings
	local paused = self._clock < self._pausedUntil
	local moved = 0
	if not paused then
		self:_wander(dt)
		if self:_move(s.Speed * dt) then
			self._failed = 0
			moved = s.Speed
		else
			-- Blocked: turn round (and after a few tries, anywhere).
			self._failed += 1
			local angle = if self._failed >= STUCK_TURNS then self._random:NextNumber(-math.pi, math.pi) else math.pi * self._random:NextNumber(0.6, 1)
			self._forward = CFrame.fromAxisAngle(self._up, angle):VectorToWorldSpace(self._forward)
			self._turn = -self._turn
		end
	end
	self.Root:SetAttribute("Speed", moved)
	self.Root:SetAttribute("Paused", paused)
	self:_apply()
end

function SpiderCrawler._apply(self: SpiderCrawler)
	local right = self._forward:Cross(self._up)
	if right.Magnitude < 1e-3 then
		return
	end
	self.Root.CFrame = CFrame.fromMatrix(self._position, right.Unit, self._up)
end

function SpiderCrawler.Destroy(self: SpiderCrawler)
	self.Root:Destroy()
end

return SpiderCrawler
