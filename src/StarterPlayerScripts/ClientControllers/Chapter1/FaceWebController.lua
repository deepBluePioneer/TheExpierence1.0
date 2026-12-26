--!strict
--[[
	FaceWebController (client): the web the Hatchlings spin over your face, and
	shaking them off. The server keeps it (HatchlingService: the Web attributes on
	your Player); this draws it (Components/FaceWeb, or on your helmet's glass while
	you wear it: HelmetController), reads how your head turns
	and tells the server of each shake (WebStruggle.Turn). It is the camera's own
	turning that counts, so a mouse, a stick and a finger all do.

	A shake shows at once; the server's word comes a moment later. Where the two
	differ for longer than AGREE seconds, the server's holds.

	Other players' heads get a ball of silk, as thick as their web.

	Debug window (F4) section "Web on your face": how things stand, a web to try
	(only drawn), and gizmos: the mark and the turning. The numbers are among the
	"Hatchlings" sliders (Web..., Shake..., Face...).

	Demo step "Shake" (DemoConfig): shakes your head for you, as asked, so many
	times a second; none: stops.

	Patterns: Knit controller; prediction with the server's correction; Timer.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Knit = require(ReplicatedStorage.Packages.Knit)
local Trove = require(ReplicatedStorage.Packages.Trove)
local Iris = require(ReplicatedStorage.Packages.iris)
local Ceive = require(ReplicatedStorage.Packages.imgizmo)

local IrisBind = require(ReplicatedStorage.Source.Shared.IrisBind)
local WebStruggle = require(ReplicatedStorage.Source.Shared.WebStruggle)
local WebVeil = require(ReplicatedStorage.Source.Shared.WebVeil)
local FaceWeb = require(script.Parent.Parent.Parent.Components.FaceWeb)

local STEP_NAME, SHAKE_NAME = "FaceWeb", "FaceWebShake"
local AGREE = 0.7 -- seconds
local EASE = 8 -- how fast the web on the screen follows the server's, a second
local WRAPS = 0.45 -- seconds in which the last of it closes, and opens
local FAR = 60 -- degrees in one frame: the camera was put there, no head turned so
local SWING = 0.02 -- screen heights the web hangs back at the end of a shake
local GROW = 60 -- threads made in a frame, at the start
local BALL = 2.1 -- studs across: the silk round another's head

local FaceWebController = Knit.CreateController({ Name = "FaceWebController" })

function FaceWebController:KnitInit()
	self._trove = Trove.new()
	self._head = WebStruggle.Head()
	self._ask, self._hits, self._thrown = 0, 0, 0 -- as this screen has it; thrown: spiders off that the server has not told of
	self._apart = 0 -- seconds this and the server's have differed
	self._yaw, self._pitch = nil :: number?, 0
	self._share, self._wrap, self._stuck = 0, 0, 0
	self._nudge = Vector2.zero
	self._balls = {} :: { [Player]: Part }
	self._try = { On = false, Share = 0.5 }
	self._debug = { Enabled = false }
	self._rate = 0 -- a demo's shakes a second
	self._whole = false
end

local function told(player: Player, name: string): number
	local value = player:GetAttribute(name)
	return if typeof(value) == "number" then value else 0
end

-- How far the head has turned since the last frame, in degrees: to the right, and up.
function FaceWebController:_turned(camera: Camera): (number, number)
	local pitch, yaw = camera.CFrame:ToEulerAnglesYXZ()
	local was, wasPitch = self._yaw, self._pitch
	self._yaw, self._pitch = yaw, pitch
	if not was then
		return 0, 0
	end
	local right = -math.deg((yaw - was + math.pi) % (2 * math.pi) - math.pi)
	local up = math.deg(pitch - wasPitch)
	if math.abs(right) > FAR or math.abs(up) > FAR then
		return 0, 0
	end
	return right, up
end

-- What is asked, and how much of it is done: as this screen has it, unless the server has said otherwise for a while.
function FaceWebController:_agree(ask: number, hits: number, on: number, dt: number)
	local same = self._ask == ask and self._hits == hits
	local behind = ask < self._ask or (ask == self._ask and hits < self._hits)
	self._apart = if behind then self._apart + dt else 0
	if not same and (not behind or self._apart > AGREE or self._ask - ask > on) then
		self._ask, self._hits = ask, hits
	end
	self._thrown = math.max(0, self._ask - ask)
end

function FaceWebController:_step(dt: number)
	local camera = Workspace.CurrentCamera
	if not camera then
		return
	end
	local web, tuning, me = self._web, self._hatchlings.Tuning, Players.LocalPlayer
	if not self._whole then
		self._whole = web:Grow(GROW)
	end
	local right, up = self:_turned(camera)
	local share, on = told(me, "WebShare"), told(me, "WebOn")
	local wrapped = me:GetAttribute("WebWrapped") == true

	-- Shaking.
	local bar: FaceWeb.Bar? = nil
	if on > 0 and not wrapped then
		self:_agree(told(me, "WebAsk"), told(me, "WebHits"), on, dt)
		if on > self._thrown then
			local head = self._head
			if WebStruggle.Turn(head, tuning, self._ask, right, up) then
				self._service.Shake:Fire(self._ask)
				self._hits += 1
				if self._hits >= tuning.ShakeHits then
					self._ask, self._hits = self._ask + 1, 0
					self._thrown += 1
				end
			end
			if on > self._thrown then
				bar = { Sideways = WebStruggle.Sideways(self._ask), Mark = head.Mark, End = head.End }
			end
		end
	else
		self._thrown, self._apart = 0, 0
		self._ask, self._hits = -1, 0
	end
	web.Bar:set(bar)
	web.Hits:set(self._hits)
	web.Need:set(tuning.ShakeHits)
	web.Left:set(if wrapped then 0 else math.max(0, on - self._thrown))
	web.Share:set(share)
	self._stuck = if wrapped then self._stuck + dt else 0
	web.Wrapped:set(if wrapped then math.min(1, self._stuck / tuning.WrapFor) else nil)

	-- The web.
	local try = self._try
	local want = if try.On then try.Share else share
	self._share += (want - self._share) * (1 - math.exp(-EASE * dt))
	if math.abs(want - self._share) < 0.002 then
		self._share = want
	end
	self._wrap = math.clamp(self._wrap + (if wrapped then dt else -dt) / WRAPS, 0, 1)
	-- It hangs back as the head turns.
	local swing = Vector2.new(-math.clamp(right, -8, 8), math.clamp(up, -8, 8)) / 8 * SWING
	self._nudge = self._nudge:Lerp(swing, 1 - math.exp(-18 * dt))
	local spiders, size = {}, camera.ViewportSize
	if not wrapped then
		for _, at in self._hatchlings.Face do
			local point = camera:WorldToViewportPoint(at)
			if point.Z > 0 then
				table.insert(spiders, Vector2.new((point.X - size.X / 2) / size.Y, (point.Y - size.Y / 2) / size.Y))
			end
		end
	end
	web:Fit(size.Y)
	local helmet = self._helmet
	local onGlass = helmet:On()
	if onGlass then
		helmet:Web(web:Strands(), self._share, WebVeil.Film(self._share, self._wrap))
	end
	web:Draw(self._share, self._wrap, if onGlass then helmet:Hang() else self._nudge, spiders, onGlass)
	self:_others()
	if self._debug.Enabled and Ceive.Enabled ~= false and bar then
		local at = camera.CFrame * CFrame.new(0, -0.6, -3)
		Ceive.PushProperty("Color3", Color3.fromRGB(255, 220, 120))
		Ceive.Ray:Draw(at.Position, (at * CFrame.new(if bar.Sideways then bar.Mark else 0, if bar.Sideways then 0 else bar.Mark, 0)).Position)
		Ceive.Text:Draw(at.Position, string.format("%+.1f %+.1f", right, up), 14)
	end
end

-- The silk round the others' heads.
function FaceWebController:_others()
	for _, player in Players:GetPlayers() do
		if player == Players.LocalPlayer then
			continue
		end
		local share, ball = told(player, "WebShare"), self._balls[player]
		local head = player.Character and player.Character:FindFirstChild("Head")
		if share <= 0 or not (head and head:IsA("BasePart")) then
			if ball then
				self._balls[player] = nil
				ball:Destroy()
			end
			continue
		end
		if not ball then
			ball = Instance.new("Part")
			ball.Name = "Web"
			ball.Shape = Enum.PartType.Ball
			ball.Size = Vector3.one * BALL
			ball.Material = Enum.Material.Fabric
			ball.Color = Color3.fromRGB(table.unpack(WebVeil.Colors.Silk))
			ball.Anchored, ball.CanCollide, ball.CanQuery, ball.CanTouch = true, false, false, false
			ball.Parent = self._folder
			self._balls[player] = ball
		end
		ball.CFrame = head.CFrame
		ball.Transparency = 1 - 0.95 * share
	end
end

function FaceWebController:_drawPanel()
	local me, web = Players.LocalPlayer, self._web
	Iris.Text({
		string.format(
			"%d on your face, web %d%%, shake %d of %d%s",
			told(me, "WebOn"),
			told(me, "WebShare") * 100,
			self._hits,
			web.Need:get(),
			if me:GetAttribute("WebWrapped") == true then ", wrapped" else ""
		),
	})
	IrisBind.Checkbox(self._try, "On", "Draw a web to try")
	IrisBind.Slider(self._try, "Share", "How much of it", 0, 1, 0.01)
	IrisBind.Checkbox(self._debug, "Enabled", "Draw gizmos: the mark on the bar and the head's turning (yellow)")
	Iris.Text({ "Its numbers: Web..., Wrap..., Shake... and Face... under Hatchlings" })
end

-- A demo's head: to the end that is asked for, so many times a second.
function FaceWebController:_shake(dt: number)
	local bar = self._web.Bar:get()
	if self._rate <= 0 or not bar then
		return
	end
	local much = math.rad(self._hatchlings.Tuning.ShakeWide * 2.2 * self._rate * dt) * bar.End
	self._demos:Look(if bar.Sideways then much else 0, if bar.Sideways then 0 else much)
end

function FaceWebController:KnitStart()
	local trove = self._trove
	self._service = Knit.GetService("HatchlingService")
	self._hatchlings = Knit.GetController("HatchlingController")
	self._demos = Knit.GetController("DemoController")
	self._helmet = Knit.GetController("HelmetController")
	self._web = trove:Add(FaceWeb.new(Players.LocalPlayer.UserId % 1000))
	local folder = trove:Add(Instance.new("Folder"))
	folder.Name = "FaceWebs"
	folder.Parent = Workspace
	self._folder = folder

	-- After the camera, and after whatever else moves it.
	RunService:BindToRenderStep(STEP_NAME, Enum.RenderPriority.Last.Value, function(dt: number)
		self:_step(dt)
	end)
	trove:Add(function()
		RunService:UnbindFromRenderStep(STEP_NAME)
	end)
	trove:Connect(Players.PlayerRemoving, function(player: Player)
		local ball = self._balls[player]
		if ball then
			self._balls[player] = nil
			ball:Destroy()
		end
	end)
	trove:Add(Knit.GetController("DebugPanelController"):Register("Web on your face", function()
		self:_drawPanel()
	end))
	if RunService:IsStudio() then
		self._demos:On("Shake", function(rate: any)
			self._rate = if typeof(rate) == "number" then rate else 0
		end)
		RunService:BindToRenderStep(SHAKE_NAME, Enum.RenderPriority.Input.Value + 20, function(dt: number)
			self:_shake(dt)
		end)
		trove:Add(function()
			RunService:UnbindFromRenderStep(SHAKE_NAME)
		end)
	end
end

return FaceWebController
