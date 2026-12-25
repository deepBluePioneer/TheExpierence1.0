--!strict
--[[
	CageController (client, proving grounds only)

	Sounds for the caged ball (NavCrawlerConfig Behavior "Caged", NavCage):
	each arm that lands on the inside of the glass box plays Cage.GlassThud
	where it hits; a surprise head shot (the ball's CageLunge is that shot)
	plays the louder Cage.GlassSlam instead. Both keys are silent until
	SoundConfig gives them an Asset.

	It listens to the ball's StrikeAimShot (set when an arm fires, with
	StrikeAim = where it lands and StrikeShotTime = its flight) and plays
	once the flight is over. When the ball breaks a pane (NavCageBreak,
	Behavior "CageBreak") its CageShatter changes and Cage.GlassShatter plays
	at CageShatterAt. Tag pattern on Tags.TentacleBall, so balls
	streaming in and out (and respawns) are handled.
]]

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Knit = require(ReplicatedStorage.Packages.Knit)
local Trove = require(ReplicatedStorage.Packages.Trove)
local Promise = require(ReplicatedStorage.Packages.promise)

local Tags = require(ReplicatedStorage.Source.Tags)
local BallState = require(ReplicatedStorage.Source.Shared.BallState)

local THUD = "Cage.GlassThud"
local SLAM = "Cage.GlassSlam"
local SHATTER = "Cage.GlassShatter"

local CageController = Knit.CreateController({ Name = "CageController" })

function CageController:KnitInit()
	self._trove = Trove.new()
	self._balls = {} :: { [Instance]: any }
end

-- One arm fired: play its hit on the glass when it gets there.
function CageController:_onFired(ball: BasePart, trove: any)
	if ball:GetAttribute("Behavior") ~= "Caged" then
		return
	end
	local shot = BallState.Get(ball, "StrikeAimShot")
	local aim = BallState.Get(ball, "StrikeAim")
	if typeof(shot) ~= "number" or shot <= 0 or typeof(aim) ~= "Vector3" then
		return
	end
	local flight = tonumber(BallState.Get(ball, "StrikeShotTime")) or 0
	local key = if ball:GetAttribute("CageLunge") == shot then SLAM else THUD
	local audio = self._audio
	trove:AddPromise(Promise.delay(math.max(flight, 0)):andThen(function()
		audio:Play(key, aim)
	end))
end

function CageController:_onAdded(ball: Instance)
	if not ball:IsA("BasePart") or self._balls[ball] then
		return
	end
	local trove = self._trove:Extend()
	self._balls[ball] = trove
	trove:Add(BallState.Observe(ball, "StrikeAimShot", function()
		self:_onFired(ball, trove)
	end))
	trove:Connect(ball:GetAttributeChangedSignal("CageShatter"), function()
		local at = ball:GetAttribute("CageShatterAt")
		if ball:GetAttribute("CageShatter") ~= nil and typeof(at) == "Vector3" then
			self._audio:Play(SHATTER, at)
		end
	end)
end

function CageController:_onRemoved(ball: Instance)
	local trove = self._balls[ball]
	if trove then
		self._balls[ball] = nil
		trove:Destroy()
	end
end

function CageController:KnitStart()
	self._audio = Knit.GetController("AudioController")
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

return CageController
