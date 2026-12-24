--!strict
--[[
	LivesController (client): shows what LivesService publishes on the players
	(LivesState, Lives, RespawnAt, RespawnRoom): everyone's lives under the
	counter, and while you wait to come back, how long and where. Owns the
	LivesHud; SpectateController fills in its bar at the bottom (Hud()).

	Debug window (F4) section "Lives": the server's rules, the spectating
	camera, buttons to lose lives and get them back, and a gizmo of where you'll
	come back.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Knit = require(ReplicatedStorage.Packages.Knit)
local Timer = require(ReplicatedStorage.Packages.timer)
local Trove = require(ReplicatedStorage.Packages.Trove)
local Iris = require(ReplicatedStorage.Packages.iris)
local Ceive = require(ReplicatedStorage.Packages.imgizmo)

local Config = require(ReplicatedStorage.Source.Shared.LivesConfig)
local IrisBind = require(ReplicatedStorage.Source.Shared.IrisBind)
local RoomName = require(ReplicatedStorage.Source.Shared.RoomName)
local LivesHud = require(script.Parent.Parent.Parent.Components.LivesHud)

local STEP = 0.1 -- seconds between looks
local OUT_NOTICE = 3 -- seconds "Out of lives" stays

local Tuning = table.clone(Config) :: { [string]: any }
local SERVER_TUNING = {
	{ "Lives", 1, 9, 1 },
	{ "RespawnTime", 0, 60, 1 },
	{ "EndDelay", 0, 30, 0.5 },
}
local CAMERA_TUNING = {
	{ "Behind", 3, 30, 0.5 },
	{ "Above", 0, 15, 0.25 },
	{ "Side", -6, 6, 0.25 },
	{ "BallBehind", 5, 50, 1 },
	{ "BallAbove", 0, 25, 0.5 },
	{ "Follow", 1, 30, 0.5 },
	{ "Turn", 1, 30, 0.5 },
	{ "Fov", 40, 100, 1 },
	{ "SwitchAfter", 0, 60, 1 },
}
local DebugDraw = { Spot = false }

local LivesController = Knit.CreateController({ Name = "LivesController" })

function LivesController:KnitInit()
	self._trove = Trove.new()
	self._hud = self._trove:Add(LivesHud.new())
	self._outAt = nil :: number? -- when you ran out
	self._drawn = "" -- the crew as last drawn
end

function LivesController:Hud(): LivesHud.LivesHud
	return self._hud
end

-- The live settings (SpectateController reads the camera's).
function LivesController:Tuning(): { [string]: any }
	return Tuning
end

local function stateOf(player: Player): string
	return player:GetAttribute("LivesState") or "Loading"
end

function LivesController:_crew()
	local me = Players.LocalPlayer
	local crew: { LivesHud.Member } = {}
	for _, player in Players:GetPlayers() do
		table.insert(crew, {
			Name = player.DisplayName,
			Lives = player:GetAttribute("Lives") or Tuning.Lives,
			State = stateOf(player),
			Mine = player == me,
		})
	end
	table.sort(crew, function(a, b)
		if a.Mine ~= b.Mine then
			return a.Mine
		end
		return a.Name < b.Name
	end)
	local parts = { tostring(Tuning.Lives) }
	for _, member in crew do
		table.insert(parts, `{member.Name}|{member.Lives}|{member.State}`)
	end
	local drawn = table.concat(parts, "/")
	if drawn ~= self._drawn then
		self._drawn = drawn
		self._hud.Lives:set(Tuning.Lives)
		self._hud.Crew:set(crew)
	end
end

function LivesController:_notice()
	local me = Players.LocalPlayer
	local state = stateOf(me)
	local lives = me:GetAttribute("Lives") or 0
	local night = Workspace:GetAttribute("FlowState") == "Play"
	local title, detail: string? = nil, nil
	if state == "Waiting" and night then
		local dueAt = me:GetAttribute("RespawnAt")
		local left = if typeof(dueAt) == "number" then math.ceil(dueAt - Workspace:GetServerTimeNow()) else 0
		local room = me:GetAttribute("RespawnRoom")
		title = "Caught"
		if typeof(room) ~= "string" then
			detail = "Waiting for it to leave the only place you know"
		else
			detail = string.format(
				"%s left  \u{00B7}  back in the %s%s",
				if lives == 1 then "One life" else `{lives} lives`,
				RoomName(room),
				if left > 0 then ` in {left}` else ""
			)
		end
	elseif state == "Out" and night then
		self._outAt = self._outAt or os.clock()
		if os.clock() - self._outAt < OUT_NOTICE then
			title, detail = "Out of Lives", "The others are on their own now"
			if #Players:GetPlayers() == 1 then
				detail = "Nobody is left to finish the night"
			end
		end
	end
	if state ~= "Out" then
		self._outAt = nil
	end
	local shown = self._hud.Notice:get(false)
	if title == nil then
		if shown then
			self._hud.Notice:set(nil)
		end
	elseif not shown or shown.Title ~= title or shown.Detail ~= detail then
		self._hud.Notice:set({ Title = title, Detail = detail })
	end
end

function LivesController:_step()
	local night = Workspace:GetAttribute("FlowState") == "Play"
	if self._hud.Shown:get(false) ~= night then
		self._hud.Shown:set(night)
	end
	self:_crew()
	self:_notice()
end

function LivesController:_drawGizmos()
	local spot = Players.LocalPlayer:GetAttribute("RespawnSpot")
	if DebugDraw.Spot and Ceive.Enabled ~= false and typeof(spot) == "Vector3" then
		Ceive.PushProperty("Color3", Color3.fromRGB(120, 255, 160))
		Ceive.Sphere:Draw(CFrame.new(spot + Vector3.yAxis * 3), 2, 12, 360)
		Ceive.Text:Draw(spot + Vector3.yAxis * 6, "you come back here", 14)
	end
end

function LivesController:_drawPanel()
	for _, player in Players:GetPlayers() do
		Iris.Text({
			string.format(
				"%s: %s, %d lives, in %s",
				player.Name,
				stateOf(player),
				player:GetAttribute("Lives") or 0,
				tostring(player:GetAttribute("Room"))
			),
		})
	end
	for _, button in { { "Lose a life", "LoseLife" }, { "Lose them all", "LastLife" }, { "All lives back", "Refill" } } do
		if Iris.Button({ button[1] }).clicked() then
			self._service.Command:Fire(button[2])
		end
	end
	IrisBind.Checkbox(DebugDraw, "Spot", "Where you come back (green)")
	Iris.SeparatorText({ "Server (lives: from the next refill)" })
	for _, e in SERVER_TUNING do
		if IrisBind.Slider(Tuning, e[1], e[1], e[2], e[3], e[4]) then
			self._service.SetTuning:Fire(e[1], Tuning[e[1]])
		end
	end
	Iris.SeparatorText({ "Spectating camera" })
	for _, e in CAMERA_TUNING do
		IrisBind.Slider(Tuning, e[1], e[1], e[2], e[3], e[4])
	end
	if Iris.Button({ "Reset to defaults" }).clicked() then
		for key, value in Config do
			Tuning[key] = value
		end
		for _, e in SERVER_TUNING do
			self._service.SetTuning:Fire(e[1], Tuning[e[1]])
		end
	end
end

function LivesController:KnitStart()
	local trove = self._trove
	self._service = Knit.GetService("LivesService")
	local clock = trove:Add(Timer.new(STEP))
	trove:Connect(clock.Tick, function()
		self:_step()
	end)
	clock:StartNow()
	trove:Connect(RunService.RenderStepped, function()
		self:_drawGizmos()
	end)
	trove:Add(Knit.GetController("DebugPanelController"):Register("Lives", function()
		self:_drawPanel()
	end))
end

return LivesController
