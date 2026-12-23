--!strict
--[[
	HuntSearch (server): places for the hunting ball to go. All of them are
	floor points with room for its body.

	  Stand(point)      the nearest one to `point` (nil: none close by)
	  Around(center, inner, outer, count)   random ones in a ring
	  Look(center, look)   remembers what lies that way as looked at (every thought)
	  Fresh(point)      has it not looked there for a while (LookAgain)?
	  Unseen(center)    something in sight of there that is Fresh (nil: nothing left to look at)
	  Forget(point, radius)   there is a reason to look there again
	  Spots(...)        the spots of one search pass, only Fresh ones, hidden corners first, in an
	                    order that isn't quite the shortest: { Position, Kind }
	                      "Walk" go there   "Look" look at it from afar
	                      "Feel" send the feeler arm
	  IsPlace(floor)    part of the level, not open ground beyond it
	  Open(from, to)    can its body go straight from one floor point to another?
	  Way(from, to)          Promise of { Points = the points it walks by (nil: no way), Length = how far that is }
	  WalkLength(from, to)   Promise of only how far (math.huge: no way)

	Parts tagged HuntIgnore are left out of all of them.
]]

local CollectionService = game:GetService("CollectionService")
local PathfindingService = game:GetService("PathfindingService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Promise = require(ReplicatedStorage.Packages.promise)
local MoveConfig = require(ReplicatedStorage.Source.Shared.NavCrawlerConfig)
local Tags = require(ReplicatedStorage.Source.Tags)

local UP = Vector3.yAxis
local GOLDEN = math.pi * (3 - math.sqrt(5))

export type Spot = { Position: Vector3, Kind: string }

type SearchData = {
	_config: { [string]: any },
	_radius: number,
	_lift: number, -- its middle over the floor
	_random: Random,
	_params: () -> RaycastParams,
	_avoid: { { Position: Vector3, Until: number } },
	_looked: { [number]: number }, -- by square: when it last looked there
}

local HuntSearch = {}
HuntSearch.__index = HuntSearch
export type HuntSearch = typeof(setmetatable({} :: SearchData, HuntSearch))

function HuntSearch.new(
	ball: BasePart,
	config: { [string]: any },
	params: () -> RaycastParams,
	random: Random
): HuntSearch
	local radius = ball.Size.X / 2
	local self: SearchData = {
		_config = config,
		_radius = radius,
		_lift = radius + (if MoveConfig.Gait == "Spider" then MoveConfig.SpiderLift else MoveConfig.SurfaceGap),
		_random = random,
		_params = params,
		_avoid = {},
		_looked = {},
	}
	return setmetatable(self, HuntSearch)
end

function HuntSearch.Floor(self: HuntSearch, point: Vector3): Vector3?
	local hit = Workspace:Raycast(point + UP * 3, Vector3.new(0, -30, 0), self._params())
	return if hit and hit.Normal.Y > 0.7 then hit.Position else nil
end

local function ignored(point: Vector3): boolean
	for _, box in CollectionService:GetTagged(Tags.HuntIgnore) do
		if box:IsA("BasePart") then
			local at = box.CFrame:PointToObjectSpace(point)
			if
				math.abs(at.X) <= box.Size.X / 2
				and math.abs(at.Y) <= box.Size.Y / 2 + 3
				and math.abs(at.Z) <= box.Size.Z / 2
			then
				return true
			end
		end
	end
	return false
end

-- It found no way there: leave it be for a while.
function HuntSearch.Avoid(self: HuntSearch, point: Vector3)
	table.insert(self._avoid, { Position = point, Until = Workspace:GetServerTimeNow() + self._config.AvoidTime })
end

function HuntSearch._avoided(self: HuntSearch, point: Vector3): boolean
	local now = Workspace:GetServerTimeNow()
	for i = #self._avoid, 1, -1 do
		local entry = self._avoid[i]
		if now > entry.Until then
			table.remove(self._avoid, i)
		elseif (entry.Position - point).Magnitude < 5 then
			return true
		end
	end
	return false
end

-- ---------------------------------------------------------------- what it has looked at

local SQUARE, STOREY = 10, 14 -- studs

local function squareOf(point: Vector3): number
	return (math.floor(point.X / SQUARE) * 10000 + math.floor(point.Z / SQUARE)) * 100 + math.floor(point.Y / STOREY + 0.5)
end

-- Its eyes pass over what is ahead of it, up to the first wall: one ray straight on and one to either side, never the same.
function HuntSearch.Look(self: HuntSearch, feet: Vector3, center: Vector3, look: Vector3)
	local config, now = self._config, Workspace:GetServerTimeNow()
	self._looked[squareOf(feet)] = now
	local ahead = Vector3.new(look.X, 0, look.Z)
	if ahead.Magnitude < 1e-3 then
		return
	end
	local eye = feet + UP * math.min(center.Y - feet.Y, config.LookEye)
	for side = -1, 1 do
		local turn = math.rad(side * self._random:NextNumber(0.2, 1) * config.LookWide / 2)
		local way = CFrame.fromAxisAngle(UP, turn):VectorToWorldSpace(ahead.Unit)
		local hit = Workspace:Raycast(eye, way * config.LookFar, self._params())
		local far = if hit then (hit.Position - eye).Magnitude else config.LookFar
		for at = SQUARE / 2, far, SQUARE / 2 do
			self._looked[squareOf(feet + way * at)] = now
		end
	end
end

function HuntSearch.Fresh(self: HuntSearch, point: Vector3): boolean
	return Workspace:GetServerTimeNow() - (self._looked[squareOf(point)] or -math.huge) > self._config.LookAgain
end

function HuntSearch.Unseen(self: HuntSearch, feet: Vector3, look: Vector3): Vector3?
	local eye = feet + UP * 4
	local best, most = nil, -math.huge
	for k = 0, 7 do
		local way = Vector3.new(math.cos(k * math.pi / 4), 0, math.sin(k * math.pi / 4))
		for _, far in { 14, 26 } do
			local point = feet + way * far
			-- The nearest to where it looks already: one sweep round, not to and fro.
			local ahead = way:Dot(look)
			if ahead > most and self:Fresh(point) then
				if Workspace:Raycast(eye, way * (far + 3), self._params()) == nil then
					best, most = point + UP * 4, ahead
				end
				break
			end
		end
	end
	return best
end

function HuntSearch.Forget(self: HuntSearch, point: Vector3, radius: number)
	for x = -radius, radius, SQUARE / 2 do
		for z = -radius, radius, SQUARE / 2 do
			self._looked[squareOf(point + Vector3.new(x, 0, z))] = nil
		end
	end
end

local function overlap(at: Vector3, radius: number, rays: RaycastParams): { BasePart }
	local params = OverlapParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = rays.FilterDescendantsInstances
	return Workspace:GetPartBoundsInRadius(at, radius, params)
end

function HuntSearch.Clear(self: HuntSearch, floor: Vector3): boolean
	for _, part in overlap(floor + UP * (self._lift + 0.2), self._radius + 0.5, self._params()) do
		if part.CanCollide then
			return false
		end
	end
	return true
end

function HuntSearch.IsPlace(self: HuntSearch, floor: Vector3): boolean
	for _, part in overlap(floor + UP * 5, 22, self._params()) do
		-- (Not what is only over it: a ceiling makes no place.)
		local middle, half = part.Position.Y - floor.Y, part.Size.Y / 2
		if part.CanCollide and middle + half > 3 and middle - half < 10 then
			return true
		end
	end
	return false
end

function HuntSearch.Stand(self: HuntSearch, point: Vector3): Vector3?
	local best, bestDistance = nil, math.huge
	for _, ring in { 0, 3, 6 } do
		for k = 1, if ring == 0 then 1 else 8 do
			local angle = k * math.pi / 4
			local floor = self:Floor(point + Vector3.new(math.cos(angle), 0, math.sin(angle)) * ring)
			if
				floor
				and math.abs(floor.Y - point.Y) < 6
				and self:Clear(floor)
				and Workspace:Raycast(point, floor + UP * 2 - point, self._params()) == nil
			then
				local distance = (floor - point).Magnitude
				if distance < bestDistance then
					best, bestDistance = floor, distance
				end
			end
		end
		if best then
			return best
		end
	end
	return nil
end

function HuntSearch.Open(self: HuntSearch, from: Vector3, to: Vector3): boolean
	local way = to - from
	if way.Magnitude < 1e-3 then
		return true
	end
	local params = self._params()
	local side = way:Cross(UP).Unit * (self._radius + 0.5)
	for _, height in { 1, self._lift } do
		for k = -1, 1 do
			if Workspace:Raycast(from + UP * height + side * k, way, params) then
				return false
			end
		end
	end
	-- And a floor under all of it.
	for t = 0.25, 0.75, 0.25 do
		local floor = self:Floor(from + way * t)
		if floor == nil or math.abs(floor.Y - (from.Y + way.Y * t)) > 1 then
			return false
		end
	end
	return true
end

-- Up to `count` clear floor points `inner`..`outer` studs from `center`.
function HuntSearch.Around(
	self: HuntSearch,
	center: Vector3,
	inner: number,
	outer: number,
	count: number,
	tries: number?
): { Vector3 }
	local found = {}
	local turn = self._random:NextNumber(0, math.pi * 2)
	local total = tries or count * 3
	for k = 1, total do
		if #found >= count then
			break
		end
		local distance = math.sqrt(self._random:NextNumber(inner * inner, outer * outer))
		local angle = turn + k * GOLDEN
		local floor = self:Floor(center + Vector3.new(math.cos(angle), 0, math.sin(angle)) * distance)
		if floor and not ignored(floor) and not self:_avoided(floor) and self:Clear(floor) then
			table.insert(found, floor)
		end
	end
	return found
end

-- One pass of a search: `count` spots round `center`, starting from `from`.
function HuntSearch.Spots(
	self: HuntSearch,
	center: Vector3,
	inner: number,
	outer: number,
	count: number,
	from: Vector3
): { Spot }
	local config, random = self._config, self._random
	local params = self._params()
	local eye = center + UP * 4
	local scored = {}
	for _, floor in self:Around(center, inner, outer, count * 5, count * 10) do
		if not self:Fresh(floor) or not self:IsPlace(floor) then
			continue
		end
		-- Hidden from the middle, and closed in by walls: somewhere to hide.
		local head = floor + UP * 4
		local hidden = Workspace:Raycast(eye, head - eye, params) ~= nil
		local walls = 0
		for k = 0, 3 do
			if
				Workspace:Raycast(
					head,
					Vector3.new(math.cos(k * math.pi / 2), 0, math.sin(k * math.pi / 2)) * 9,
					params
				)
			then
				walls += 0.25
			end
		end
		table.insert(
			scored,
			{ Position = floor, Hidden = hidden, Score = (if hidden then 1 else 0) + walls + random:NextNumber(0, 0.8) }
		)
	end
	table.sort(scored, function(a, b)
		return a.Score > b.Score
	end)
	local chosen = {}
	for _, spot in scored do
		local apart = true
		for _, other in chosen do
			if (other.Position - spot.Position).Magnitude < 6 then
				apart = false
			end
		end
		if apart then
			table.insert(chosen, spot)
			if #chosen >= count then
				break
			end
		end
	end
	-- Nearest first, then two neighbours swapped: not the shortest round.
	local ordered: { Spot } = {}
	local at = from
	while #chosen > 0 do
		local nearest, least = 1, math.huge
		for i, spot in chosen do
			local distance = (spot.Position - at).Magnitude
			if distance < least then
				nearest, least = i, distance
			end
		end
		local spot = table.remove(chosen, nearest) :: any
		at = spot.Position
		local chance = random:NextNumber()
		local kind = "Walk"
		if spot.Hidden and chance < config.StalkFeelChance then
			kind = "Feel"
		elseif not spot.Hidden and chance < config.StalkLookChance then
			kind = "Look"
		end
		table.insert(ordered, { Position = spot.Position, Kind = kind })
	end
	if #ordered >= 3 then
		local i = random:NextInteger(1, #ordered - 1)
		ordered[i], ordered[i + 1] = ordered[i + 1], ordered[i]
	end
	return ordered
end

-- The way the body walks: its points, and how far it is.
function HuntSearch.Way(self: HuntSearch, from: Vector3, to: Vector3): any
	return Promise.new(function(resolve)
		local path = PathfindingService:CreatePath({
			AgentRadius = self._radius + MoveConfig.AgentPadding,
			AgentHeight = self._radius * 2 + MoveConfig.SurfaceGap,
			AgentCanJump = false,
			AgentCanClimb = false,
			WaypointSpacing = 4,
			Costs = { [MoveConfig.LinkLabel] = MoveConfig.ClimbCost },
		})
		local ok = pcall(function()
			path:ComputeAsync(from, to)
		end)
		if not ok or path.Status ~= Enum.PathStatus.Success then
			resolve({ Points = nil, Length = math.huge })
			return
		end
		local length, last, points = 0, from, {}
		for _, waypoint in path:GetWaypoints() do
			length += (waypoint.Position - last).Magnitude
			last = waypoint.Position
			table.insert(points, last)
		end
		resolve({ Points = points, Length = length })
	end)
end

function HuntSearch.WalkLength(self: HuntSearch, from: Vector3, to: Vector3): any
	return self:Way(from, to):andThen(function(way)
		return way.Length
	end)
end

return HuntSearch
