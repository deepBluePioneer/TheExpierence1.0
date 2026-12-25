--!strict
--[[
	CageShakeController (client, proving grounds only)

	Shakes the local player's camera when the caged ball's arms slam into
	its glass (Behaviors CageCrack, CageBreak and CageEscape, which runs
	CageBreak first), and hardest when the glass shatters, but only when
	the player is close (CageShakeRange), wherever they're looking.

	How hard each hit shakes: the ball's StrikeForce for that arm (CageCrack
	barrages grow 1, 1.4, 1.8...; the smash is NavCrawlerConfig
	CageBreakForce) x CageShakeAmount, fading out with distance; the shatter
	uses CageShakeShatter. It also scales with how close the player stands to
	the glass: CageShakeGlassBoost right up against it, down to
	CageShakeGlassFloor at CageShakeGlassRange or further. Each hit is its own short Shake (the Shake
	package), so hits that land together stack.

	It listens to the ball's StrikeAimShot (with StrikeAim = where the arm
	lands, StrikeShotTime = its flight) and CageShatter / CageShatterAt.
	Tag pattern on Tags.TentacleBall, so balls streaming in and out are
	handled. Settings: TentacleBallConfig "Cage camera shake".
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Knit = require(ReplicatedStorage.Packages.Knit)
local Trove = require(ReplicatedStorage.Packages.Trove)
local Promise = require(ReplicatedStorage.Packages.promise)
local Shake = require(ReplicatedStorage.Packages.Shake)

local Tags = require(ReplicatedStorage.Source.Tags)
local Config = require(ReplicatedStorage.Source.Shared.TentacleBallConfig)
local BallState = require(ReplicatedStorage.Source.Shared.BallState)

-- Behaviors whose arms hit the glass hard enough to shake the camera.
local SHAKES: { [string]: boolean } = { CageCrack = true, CageBreak = true, CageEscape = true }

local CageShakeController = Knit.CreateController({ Name = "CageShakeController" })

function CageShakeController:KnitInit()
	self._trove = Trove.new()
	self._balls = {} :: { [Instance]: any }
end

-- How hard a hit of this force at this point shakes this player's camera (0: not at all).
-- Where the player is: their character, or the camera if they have none.
local function playerAt(camera: Camera): Vector3
	local character = Players.LocalPlayer.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if root and root:IsA("BasePart") then
		return root.Position
	end
	return camera.CFrame.Position
end

-- Studs from `position` to the nearest glass of the cage (nil if there's none left).
local function glassDistance(position: Vector3): number?
	local best: number? = nil
	for _, pane in CollectionService:GetTagged(Tags.CageWall) do
		if not pane:IsA("BasePart") then
			continue
		end
		local here = pane.CFrame:PointToObjectSpace(position)
		local half = pane.Size / 2
		local closest = Vector3.new(
			math.clamp(here.X, -half.X, half.X),
			math.clamp(here.Y, -half.Y, half.Y),
			math.clamp(here.Z, -half.Z, half.Z)
		)
		local distance = (here - closest).Magnitude
		if best == nil or distance < best then
			best = distance
		end
	end
	return best
end

-- Up close to the glass it shakes harder (CageShakeGlassBoost), far from it less (CageShakeGlassFloor).
local function glassFactor(position: Vector3, point: Vector3): number
	local distance = glassDistance(position) or (point - position).Magnitude -- glass all gone: the hit itself
	local near = math.clamp(1 - distance / Config.CageShakeGlassRange, 0, 1)
	return Config.CageShakeGlassFloor + (Config.CageShakeGlassBoost - Config.CageShakeGlassFloor) * near * near
end

local function strengthAt(point: Vector3, force: number): number
	local camera = Workspace.CurrentCamera
	if camera == nil then
		return 0
	end
	local toHit = point - camera.CFrame.Position
	local distance = toHit.Magnitude
	if distance > Config.CageShakeRange then
		return 0
	end
	local near = 1 - distance / Config.CageShakeRange
	return force * Config.CageShakeAmount * near * near * glassFactor(playerAt(camera), point)
end

-- One jolt of the camera: its own Shake, gone when it fades out.
function CageShakeController:_jolt(strength: number)
	if strength <= 0 then
		return
	end
	local camera = Workspace.CurrentCamera
	local jolt = Shake.new()
	jolt.Amplitude = math.min(strength, Config.CageShakeMax)
	jolt.Frequency = Config.CageShakeFrequency
	jolt.FadeInTime = 0.02
	jolt.SustainTime = 0
	jolt.FadeOutTime = Config.CageShakeFade
	jolt.PositionInfluence = Vector3.one * Config.CageShakeMove
	jolt.RotationInfluence = Vector3.new(1, 1, 0.5) * Config.CageShakeTurn
	jolt:Start() -- it unbinds itself when it has faded out
	jolt:BindToRenderStep(
		Shake.NextRenderName(),
		Enum.RenderPriority.Camera.Value + 1,
		function(pos: Vector3, rot: Vector3)
			if camera then
				camera.CFrame *= CFrame.new(pos) * CFrame.Angles(rot.X, rot.Y, rot.Z)
			end
		end
	)
end

-- An arm fired at the glass: shake when it lands.
function CageShakeController:_onFired(ball: BasePart, trove: any)
	if not SHAKES[tostring(ball:GetAttribute("Behavior"))] then
		return
	end
	local aim = BallState.Get(ball, "StrikeAim")
	if typeof(aim) ~= "Vector3" then
		return
	end
	local force = tonumber(BallState.Get(ball, "StrikeForce")) or 1
	local flight = tonumber(BallState.Get(ball, "StrikeShotTime")) or 0
	trove:AddPromise(Promise.delay(math.max(flight, 0)):andThen(function()
		self:_jolt(strengthAt(aim, force)) -- judged when it lands: where they are then
	end))
end

function CageShakeController:_onShatter(ball: BasePart)
	local at = ball:GetAttribute("CageShatterAt")
	if ball:GetAttribute("CageShatter") == nil or typeof(at) ~= "Vector3" then
		return
	end
	self:_jolt(strengthAt(at, Config.CageShakeShatter))
end

function CageShakeController:_onAdded(ball: Instance)
	if not ball:IsA("BasePart") or self._balls[ball] then
		return
	end
	local trove = self._trove:Extend()
	self._balls[ball] = trove
	trove:Add(BallState.Observe(ball, "StrikeAimShot", function()
		self:_onFired(ball, trove)
	end))
	trove:Connect(ball:GetAttributeChangedSignal("CageShatter"), function()
		self:_onShatter(ball)
	end)
end

function CageShakeController:_onRemoved(ball: Instance)
	local trove = self._balls[ball]
	if trove then
		self._balls[ball] = nil
		trove:Destroy()
	end
end

function CageShakeController:KnitStart()
	local trove = self._trove
	trove:Connect(CollectionService:GetInstanceAddedSignal(Tags.TentacleBall), function(ball)
		self:_onAdded(ball)
	end)
	trove:Connect(CollectionService:GetInstanceRemovedSignal(Tags.TentacleBall), function(ball)
		self:_onRemoved(ball)
	end)
	for _, ball in CollectionService:GetTagged(Tags.TentacleBall) do
		self:_onAdded(ball)
	end
end

return CageShakeController
