--!strict
--[[
	HuntSenses (server): what the hunting ball (NavHunt) sees, hears and feels.
	It is the only way NavHunt learns where a player is; HuntDirector, which
	always knows, never tells it exactly.

	Contacts[player] = {
	  Sight      1 while they are in a view cone (HuntConfig.Cones), fading otherwise
	  Certain    seen or touched: it attacks. Lost again when Sight fades below
	             SightKeep
	  Visible    in a cone right now, with nothing in between
	  Cone       which one ("" = none)
	  Hearing    0..1, filled by their steps
	  LastSeen, LastSeenAt, Velocity, Facing   the last time they were visible or touched
	}
	Players nothing is known of have no contact. Light doesn't matter to it, but
	a flashlight that is on is seen from further off.

	Step(dt, center, look)   look: the way it faces, up or down too
	TakeNoise()       the loudest new noise worth a visit: { Position, Loud }
	TakeHidden()      a hiding spot it saw someone go into
	Feel(position)    the feeler's tip is here: whoever is close is certain
	HuntSenses.Make(position, loudness)   any script: something made a noise.
	                  Loudness is how far it carries in studs.
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local HidingSpots = require(ReplicatedStorage.Source.Shared.HidingSpots)
local Tags = require(ReplicatedStorage.Source.Tags)

export type Contact = {
	Sight: number,
	Certain: boolean,
	Visible: boolean,
	Cone: string,
	Hearing: number,
	LastSeen: Vector3?,
	LastSeenAt: number,
	Velocity: Vector3,
	Facing: Vector3, -- the way they look (level: players are in first person)
}
export type Noise = { Position: Vector3, Loud: boolean }

type SensesData = {
	Contacts: { [Player]: Contact },
	_ball: BasePart,
	_config: { [string]: any },
	_params: RaycastParams,
	_paramsAt: number,
	_bodies: { [Player]: Model }, -- of whom it leaves out of its rays
	_noise: Noise?,
	_noiseWeight: number,
	_hidden: BasePart?,
	_hiding: { [Player]: string }, -- the spot each is in
	_heardTo: number, -- noises made up to here have been listened to
}

local HuntSenses = {}
HuntSenses.__index = HuntSenses
export type HuntSenses = typeof(setmetatable({} :: SensesData, HuntSenses))

-- Noises made by anything (Make), kept for a moment for every ball to hear.
type Made = { Position: Vector3, Loudness: number, At: number, Id: number }
local made: { Made } = {}
local madeCount = 0

function HuntSenses.Make(position: Vector3, loudness: number)
	local now = Workspace:GetServerTimeNow()
	while #made > 0 and now - made[1].At > 2 do
		table.remove(made, 1)
	end
	madeCount += 1
	table.insert(made, { Position = position, Loudness = loudness, At = now, Id = madeCount })
end

function HuntSenses.new(ball: BasePart, config: { [string]: any }): HuntSenses
	HidingSpots.Watch()
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	local self: SensesData = {
		Contacts = {},
		_ball = ball,
		_config = config,
		_params = params,
		_paramsAt = -math.huge,
		_bodies = {},
		_noise = nil,
		_noiseWeight = 0,
		_hidden = nil,
		_hiding = {},
		_heardTo = madeCount,
	}
	return setmetatable(self, HuntSenses)
end

-- Rays that only the level stops: not the ball, players or climb routes.
function HuntSenses.Params(self: HuntSenses): RaycastParams
	local now = Workspace:GetServerTimeNow()
	local new = now - self._paramsAt > 0.5
	for _, player in Players:GetPlayers() do
		if player.Character and self._bodies[player] ~= player.Character then
			new = true -- just come (back): their own body would hide them
		end
	end
	if new then
		self._paramsAt = now
		self._bodies = {}
		local ignore: { Instance } = { self._ball }
		for _, route in CollectionService:GetTagged(Tags.ClimbRoute) do
			table.insert(ignore, route)
		end
		for _, player in Players:GetPlayers() do
			if player.Character then
				self._bodies[player] = player.Character
				table.insert(ignore, player.Character)
			end
		end
		self._params.FilterDescendantsInstances = ignore
	end
	return self._params
end

function HuntSenses._open(self: HuntSenses, from: Vector3, to: Vector3): boolean
	return Workspace:Raycast(from, to - from, self:Params()) == nil
end

local function aliveRoot(player: Player): BasePart?
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if root and root:IsA("BasePart") and humanoid and humanoid.Health > 0 then
		return root
	end
	return nil
end

-- A tool in their hands that is switched on (FlashlightService: attribute On).
local function flashlightOn(player: Player): boolean
	local character = player.Character
	local tool = character and character:FindFirstChildOfClass("Tool")
	return tool ~= nil and tool:GetAttribute("On") == true
end

-- The cone a point is in, if any (what is in between is not looked at here).
function HuntSenses._view(self: HuntSenses, center: Vector3, look: Vector3, point: Vector3, lit: boolean): string
	local config = self._config
	local offset = point - center
	local distance = offset.Magnitude
	-- How far to the side and how far up it is, from the way it looks.
	local right = look:Cross(Vector3.yAxis).Unit
	local ahead, aside = offset:Dot(look), offset:Dot(right)
	local side = math.deg(math.atan2(aside, ahead))
	local up = math.deg(math.atan2(offset:Dot(right:Cross(look)), math.sqrt(ahead * ahead + aside * aside)))
	local reach = config.SightRange * (if lit then config.FlashlightRange else 1)
	for _, cone in config.Cones do
		local range = cone.Range * (if cone.Angle >= 360 then 1 else reach)
		-- As it widens to all round, its ends fill out: behind it, it sees as far up and down as ahead.
		local wide = config.SightWide
		local across, high = math.abs(side) / ((cone.Angle + (360 - cone.Angle) * wide) / 2), up / (cone.Height / 2)
		local round = if wide >= 1 then 0 else across ^ (2 / (1 - wide))
		if distance <= range and (cone.Angle >= 360 or round + high * high <= 1) then
			return cone.Name
		end
	end
	return ""
end

function HuntSenses._hear(self: HuntSenses, noise: Noise, weight: number)
	if weight > self._noiseWeight then
		self._noise, self._noiseWeight = noise, weight
	end
end

-- How strongly a noise of this loudness arrives, 0..1 (0 = not at all).
function HuntSenses._carries(self: HuntSenses, center: Vector3, from: Vector3, loudness: number): number
	local distance = (from - center).Magnitude
	if distance >= loudness then
		return 0
	end
	local reach = if self:_open(center, from) then loudness else loudness / 2
	return math.max(0, 1 - distance / reach)
end

function HuntSenses.Step(self: HuntSenses, dt: number, center: Vector3, look: Vector3)
	local config = self._config
	local now = Workspace:GetServerTimeNow()
	local present: { [Player]: boolean } = {}
	for _, player in Players:GetPlayers() do
		local root = aliveRoot(player)
		if root == nil then
			continue
		end
		present[player] = true
		local contact: Contact = self.Contacts[player]
			or {
				Sight = 0,
				Certain = false,
				Visible = false,
				Cone = "",
				Hearing = 0,
				LastSeen = nil,
				LastSeenAt = -math.huge,
				Velocity = Vector3.zero,
				Facing = Vector3.zero,
			}
		local position = root.Position
		local distance = (position - center).Magnitude
		local velocity = Vector3.new(root.AssemblyLinearVelocity.X, 0, root.AssemblyLinearVelocity.Z)
		local lit = flashlightOn(player)

		-- Hiding: a cabinet hides them wholly; a crawlspace unless it is close, or they are lit.
		local spotId, kind = HidingSpots.StateOf(root)
		local hidden = spotId ~= "" and (kind == "Cabinet" or (distance > config.RevealRange and not lit))
		if spotId ~= "" and self._hiding[player] ~= spotId then
			local spot = HidingSpots.ById(spotId)
			local last = contact.LastSeen
			if
				spot
				and last
				and now - contact.LastSeenAt <= config.SawHideTime
				and (spot.Position - last).Magnitude <= config.SawHideRange
			then
				self._hidden = spot
			end
		end
		self._hiding[player] = spotId

		-- Sight.
		local cone = if hidden then "" else self:_view(center, look, position, lit)
		if
			cone ~= "" and not (self:_open(center, position) or self:_open(center, position + Vector3.new(0, 1.5, 0)))
		then
			cone = ""
		end
		contact.Visible, contact.Cone = cone ~= "", cone
		if contact.Visible then
			contact.Sight = 1
		else
			contact.Sight = math.max(0, contact.Sight - dt / config.SightFade)
		end

		-- Touch.
		if not hidden and distance <= config.TouchRange then
			contact.Sight, contact.Visible = 1, true
		end

		if contact.Visible then
			contact.LastSeen, contact.LastSeenAt, contact.Velocity = position, now, velocity
			contact.Facing = root.CFrame.LookVector
		end
		if contact.Sight >= 1 then
			contact.Certain = true
		elseif contact.Sight < config.SightKeep then
			contact.Certain = false
		end

		-- Hearing: their steps.
		local speed = velocity.Magnitude
		local strength = 0
		if speed >= config.SilentSpeed and spotId == "" then
			strength = self:_carries(center, position, config.WalkLoudness * math.min(speed / config.WalkSpeed, 1.5))
		end
		if strength > 0 then
			contact.Hearing += dt / config.HearFill * strength
			if contact.Hearing >= 1 then
				contact.Hearing = 0.5
				self:_hear({ Position = position, Loud = false }, strength)
			end
		else
			contact.Hearing = math.max(0, contact.Hearing - dt / config.HearFade)
		end

		self.Contacts[player] = if contact.Sight > 0
				or contact.Hearing > 0
				or contact.LastSeen
			then contact
			else nil :: any
	end
	for player in self.Contacts do
		if not present[player] then
			self.Contacts[player] = nil
		end
	end
	for player in self._hiding do
		if not present[player] then
			self._hiding[player] = nil
		end
	end

	-- Hearing: everything else.
	for _, noise in made do
		if noise.Id > self._heardTo then
			local strength = self:_carries(center, noise.Position, noise.Loudness)
			if strength > 0 then
				local loud = noise.Loudness >= config.LoudNoise
				self:_hear({ Position = noise.Position, Loud = loud }, strength + (if loud then 1 else 0))
			end
		end
	end
	self._heardTo = madeCount
end

function HuntSenses.TakeNoise(self: HuntSenses): Noise?
	local noise = self._noise
	self._noise, self._noiseWeight = nil, 0
	return noise
end

function HuntSenses.TakeHidden(self: HuntSenses): BasePart?
	local spot = self._hidden
	self._hidden = nil
	return spot
end

-- The feeler's tip, or a hanging limb's: true if it found someone, no further than `range` from it.
function HuntSenses.Feel(self: HuntSenses, tip: Vector3, range: number): boolean
	local found = false
	for _, player in Players:GetPlayers() do
		local root = aliveRoot(player)
		if root == nil then
			continue
		end
		local spotId, kind = HidingSpots.StateOf(root)
		if
			(spotId ~= "" and kind == "Cabinet")
			or (root.Position - tip).Magnitude > range
			or not self:_open(tip, root.Position)
		then
			continue
		end
		self.Contacts[player] = {
			Sight = 1,
			Certain = true,
			Visible = true,
			Cone = "Feeler",
			Hearing = 0,
			LastSeen = root.Position,
			LastSeenAt = Workspace:GetServerTimeNow(),
			Velocity = Vector3.new(root.AssemblyLinearVelocity.X, 0, root.AssemblyLinearVelocity.Z),
			Facing = root.CFrame.LookVector,
		}
		found = true
	end
	return found
end

-- The nearest player it is certain of.
function HuntSenses.Target(self: HuntSenses, center: Vector3): (Player?, Contact?)
	local best, bestContact, bestDistance = nil, nil, math.huge
	for player, contact in self.Contacts do
		if contact.Certain and contact.LastSeen then
			local distance = (contact.LastSeen - center).Magnitude
			if distance < bestDistance then
				best, bestContact, bestDistance = player, contact, distance
			end
		end
	end
	return best, bestContact
end

-- Forgets everyone (a grab is over, or it leaves on purpose).
function HuntSenses.Forget(self: HuntSenses)
	table.clear(self.Contacts)
	self:TakeNoise()
end

return HuntSenses
