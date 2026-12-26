--!strict
--[[
	HidingSpots: the registry of hiding spots plus the maths every side shares
	(the Hiding simulation group, HidingService, HidingController and the
	tentacle ball).

	A hiding spot is one invisible anchor part tagged Tags.HidingSpot:
	  CFrame                where a hidden player's HumanoidRootPart is pinned
	  HideId     string     unique id (players store it while hidden)
	  HideType   string     "Cabinet" (fully hidden) | "Crawlspace" (hidden unless the ball is close)
	  Exit       CFrame     where they stand when they come out (LookVector = out of the spot)
	  Eye        CFrame     the hidden view (client camera)
	  FlushAt    number     time() the ball last pulled someone out (server)
	  PryStart   number     time() the ball started prying it (server; cosmetic)

	A hidden player's state lives on their HumanoidRootPart (predicted):
	  HideSpotId string ("" = not hiding), HideType string, HideSince number,
	  HidePressed boolean (last step's input), StunUntil number, HideWalkSpeed number.
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Tags = require(ReplicatedStorage.Source.Tags)
local HidingConfig = require(script.Parent.HidingConfig)

local HidingSpots = {}

-- Live tunables (the debug window writes here; HidingService keeps the server's in step).
HidingSpots.Tuning = table.clone(HidingConfig) :: { [string]: any }

export type HideType = "Cabinet" | "Crawlspace"

local spots: { [BasePart]: boolean } = {}
local byId: { [string]: BasePart } = {}
local watching = false

local function add(instance: Instance)
	if not instance:IsA("BasePart") then
		return
	end
	spots[instance] = true
	local id = instance:GetAttribute("HideId")
	if typeof(id) == "string" and id ~= "" then
		byId[id] = instance
	end
end

local function remove(instance: Instance)
	spots[instance :: BasePart] = nil
	local id = instance:GetAttribute("HideId")
	if typeof(id) == "string" and byId[id] == instance then
		byId[id] = nil
	end
end

-- Starts tracking the tag (safe to call more than once). Call from startup
-- code, never from inside the simulation.
function HidingSpots.Watch()
	if watching then
		return
	end
	watching = true
	CollectionService:GetInstanceAddedSignal(Tags.HidingSpot):Connect(add)
	CollectionService:GetInstanceRemovedSignal(Tags.HidingSpot):Connect(remove)
	for _, instance in CollectionService:GetTagged(Tags.HidingSpot) do
		add(instance)
	end
end

function HidingSpots.All(): { [BasePart]: boolean }
	return spots
end

function HidingSpots.ById(id: string): BasePart?
	local spot = byId[id]
	if spot and spot.Parent then
		return spot
	end
	return nil
end

function HidingSpots.Id(spot: BasePart): string
	local id = spot:GetAttribute("HideId")
	return if typeof(id) == "string" then id else ""
end

function HidingSpots.Type(spot: BasePart): HideType
	return if spot:GetAttribute("HideType") == "Crawlspace" then "Crawlspace" else "Cabinet"
end

function HidingSpots.Exit(spot: BasePart): CFrame
	local exit = spot:GetAttribute("Exit")
	if typeof(exit) == "CFrame" then
		return exit
	end
	return spot.CFrame + spot.CFrame.LookVector * 4
end

function HidingSpots.Eye(spot: BasePart): CFrame
	local eye = spot:GetAttribute("Eye")
	return if typeof(eye) == "CFrame" then eye else HidingSpots.Exit(spot)
end

function HidingSpots.Number(spot: BasePart, name: string): number
	local value = spot:GetAttribute(name)
	return if typeof(value) == "number" then value else -math.huge
end

-- Where a ball of `radius` sits to pry the spot open: just outside its exit, on the floor.
function HidingSpots.Front(spot: BasePart, radius: number): Vector3
	local exit = HidingSpots.Exit(spot)
	local look = exit.LookVector
	local flat = Vector3.new(look.X, 0, look.Z)
	flat = if flat.Magnitude > 1e-3 then flat.Unit else Vector3.zAxis
	local floorY = exit.Position.Y - 3 -- Exit is a standing root pose: about 3 above the floor
	local p = exit.Position + flat * math.max(radius - 1, 1)
	return Vector3.new(p.X, floorY + radius, p.Z)
end

-- Which spot (if any) each player is hiding in, by spot id.
function HidingSpots.Occupants(): { [string]: Player }
	local out = {}
	for _, player in Players:GetPlayers() do
		local character = player.Character
		local root = if character then character:FindFirstChild("HumanoidRootPart") else nil
		local id = if root then root:GetAttribute("HideSpotId") else nil
		if typeof(id) == "string" and id ~= "" then
			out[id] = player
		end
	end
	return out
end

-- The free spot whose exit is closest to `position`, within `reach`.
function HidingSpots.Nearest(position: Vector3, reach: number, occupied: { [string]: Player }?): BasePart?
	local best, bestDistance = nil, reach
	for spot in spots do
		if spot.Parent == nil then
			continue
		end
		local id = HidingSpots.Id(spot)
		if id == "" or (occupied and occupied[id]) then
			continue
		end
		local distance = (HidingSpots.Exit(spot).Position - position).Magnitude
		if distance <= bestDistance then
			best, bestDistance = spot, distance
		end
	end
	return best
end

-- Server only (outside the simulation): the ball starts prying a spot (cosmetic
-- rattle on clients) / pulls whoever is hiding there out (the Hiding group ejects them).
function HidingSpots.Pry(spot: BasePart)
	spot:SetAttribute("PryStart", time())
end

function HidingSpots.Flush(spot: BasePart)
	spot:SetAttribute("FlushAt", time())
end

-- They can't walk until then (time()'s clock); the Hiding group lets them go again.
function HidingSpots.Stun(root: BasePart, humanoid: Humanoid, untilWhen: number)
	root:SetAttribute("StunUntil", untilWhen)
	if humanoid.WalkSpeed > 0 then
		root:SetAttribute("HideWalkSpeed", humanoid.WalkSpeed)
	end
	humanoid.WalkSpeed = 0
end

-- A character's hiding state (from its HumanoidRootPart).
function HidingSpots.StateOf(root: Instance): (string, HideType?, number)
	local id = root:GetAttribute("HideSpotId")
	if typeof(id) ~= "string" or id == "" then
		return "", nil, 0
	end
	local since = root:GetAttribute("HideSince")
	local kind: HideType = if root:GetAttribute("HideType") == "Crawlspace" then "Crawlspace" else "Cabinet"
	return id, kind, if typeof(since) == "number" then since else 0
end

return HidingSpots
