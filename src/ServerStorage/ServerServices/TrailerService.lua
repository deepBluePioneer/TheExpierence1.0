--!strict
--[[
	TrailerService (server, every place): the trailer's shots, for the dev-only
	trailer player (TrailerController). Nothing here runs in normal play
	beyond reading the folder.

	The place's trailer folder is tagged Tags.Trailer. Each child folder is a
	shot made with the CutsceneService Helper plugin: parts named 1, 2, 3...
	(camera stops), plus the optional attributes TrailerConfig lists. The
	server reads them (it sees the whole place, so shots far from you work
	with streaming) and publishes them in Client.Shots, sorted by Order then
	name. During play the point parts are made invisible and non-colliding,
	so they never show in a recording (the place itself is untouched).

	Client.Shots: { { Name, Order, Points: { CFrame }, Duration, Easing,
	  FovStart, FovEnd, Transition, FadeTime, Skip } }

	Cues: attributes on a shot folder named Cue1, Cue2... (any name starting
	"Cue"), each "<seconds> <action> [target] [state]", run on the server at
	that time into the shot:
	  "1.5 Door HallEast open"     DoorService:SetOpen (open / close)
	  "4 Lights GreatHall on"      LightSwitchService:SetRoom (on / off),
	                               the switch lever, click and fixtures too
	  "0 AllLights off"            every room with a switch
	  "0 AllDoors close"           every door id
	  "0 Spider Spider"            the big spider onto the shot's mark part
	                               named Spider (its UpVector = the surface)
	  "0.6 Lightning 1"            a lightning strike now (power 0..1, optional;
	                               "0.6 Lightning 1 4" also sets how long the
	                               flash lingers, default LightningLinger)
	Marks: non-numbered parts in a shot folder (hidden like the points).
	Cues at 0 set the scene: they run while the screen is still black.

	Streaming: while it plays, the server holds replication focus on every
	camera point for that player, so the rooms stay streamed in.

	Off switches (TrailerConfig): Enabled = false turns it off everywhere;
	StudioOnly keeps it out of live servers. When off, the trailer folders
	are destroyed at start (the place file keeps them) and nothing here
	runs, so players never see a shot or a point part.

	Commands (Studio): Command("Refresh"), Command("Cue", shotName, index),
	Command("Focus", { Vector3 }).
]]

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Knit = require(ReplicatedStorage.Packages.Knit)
local Trove = require(ReplicatedStorage.Packages.Trove)
local Promise = require(ReplicatedStorage.Packages.promise)

local Tags = require(ReplicatedStorage.Source.Tags)
local Config = require(ReplicatedStorage.Source.Shared.TrailerConfig)
local DevAccess = require(ReplicatedStorage.Source.Shared.DevAccess)

export type Shot = {
	Name: string,
	Order: number,
	Points: { CFrame },
	Duration: number,
	Easing: string,
	FovStart: number,
	FovEnd: number,
	Transition: string,
	FadeTime: number,
	Skip: boolean,
	Cues: { Cue },
}
export type Cue = {
	At: number,
	Action: string,
	Target: string,
	On: boolean,
	Text: string,
	Power: number?, -- Lightning
	Linger: number?, -- Lightning: flash stretch (default TrailerConfig.LightningLinger)
	Mark: CFrame?, -- Spider: the mark part's CFrame
}

local ACTIONS = { Door = true, Lights = true, AllLights = true, AllDoors = true, Spider = true, Lightning = true }
local MAX_FOCUS = 32
local FOCUS_REACH = 20000 -- studs from the origin a focus point may be

local TrailerService = Knit.CreateService({
	Name = "TrailerService",
	Client = {
		Shots = Knit.CreateProperty({}),
		Command = Knit.CreateSignal(), -- Studio: (name, ...)
	},
})

local function active(): boolean
	return Config.Enabled and (RunService:IsStudio() or not Config.StudioOnly)
end

local function canTune(player: Player): boolean
	return active() and DevAccess.Allowed(player)
end

-- "1.5 Door HallEast open" -> a Cue, or nil if it doesn't parse.
local function parseCue(text: string): Cue?
	local words = string.split(text, " ")
	local list = {}
	for _, w in words do
		if w ~= "" then
			table.insert(list, w)
		end
	end
	local at = tonumber(list[1])
	local action = list[2]
	if not at or not action or not ACTIONS[action] then
		return nil
	end
	local target, state
	local power: number? = nil
	local linger: number? = nil
	if action == "Door" or action == "Lights" or action == "Spider" then
		target, state = list[3], list[4]
		if not target then
			return nil
		end
	elseif action == "Lightning" then
		power = if list[3] then tonumber(list[3]) else nil
		if power then
			power = math.clamp(power, 0, 1)
		end
		linger = if list[4] then tonumber(list[4]) else nil
	else
		state = list[3]
	end
	state = string.lower(state or "on")
	return {
		At = math.max(at, 0),
		Action = action,
		Target = target or "",
		On = state == "on" or state == "open",
		Text = text,
		Power = power,
		Linger = linger,
	}
end

local function attribute(instance: Instance, name: string, kind: string, default: any): any
	local value = instance:GetAttribute(name)
	return if typeof(value) == kind then value else default
end

function TrailerService:KnitInit()
	self._trove = Trove.new()
	self._roots = {} :: { [Instance]: any } -- root -> its watch trove
	self._dirty = false
	self._focus = {} :: { [Player]: { BasePart } }
end

-- One shot folder's points (by number) and settings.
-- Anchor: a shot framed on an object that the live game may build somewhere
-- else (the Studio preview and the runtime level can differ). Attributes:
--   Anchor    "Tag:Room", e.g. "LightSwitch:GreatHall" (first tagged
--             instance whose Room attribute matches; ":Room" optional)
--   AnchorAt  CFrame of that object when the shot was framed
-- Returns how far the live object moved (identity if it didn't or isn't found).
local function anchorShift(folder: Instance): CFrame
	local anchor, at = folder:GetAttribute("Anchor"), folder:GetAttribute("AnchorAt")
	if typeof(anchor) ~= "string" or typeof(at) ~= "CFrame" then
		return CFrame.identity
	end
	local tag, room = string.match(anchor, "^([^:]+):?(.*)$")
	for _, instance in CollectionService:GetTagged(tag or anchor) do
		if room == "" or room == nil or instance:GetAttribute("Room") == room then
			local live = if instance:IsA("Model")
				then instance:GetPivot()
				elseif instance:IsA("BasePart") then instance.CFrame
				else nil
			if live then
				return live * at:Inverse()
			end
		end
	end
	warn(string.format("[Trailer] %s: anchor %q not found", folder.Name, anchor))
	return CFrame.identity
end

local function readShot(folder: Instance, index: number): Shot?
	local points: { { n: number, cf: CFrame } } = {}
	for _, child in folder:GetChildren() do
		local n = tonumber(child.Name)
		if n and child:IsA("BasePart") then
			table.insert(points, { n = n, cf = child.CFrame })
		end
	end
	if #points == 0 then
		return nil
	end
	table.sort(points, function(a, b)
		return a.n < b.n
	end)
	local shift = anchorShift(folder)
	local cframes = {}
	for _, p in points do
		table.insert(cframes, shift * p.cf)
	end
	local fovStart = math.clamp(attribute(folder, "FovStart", "number", Config.Fov), 1, 120)
	local transition = attribute(folder, "Transition", "string", "Cut")
	return {
		Name = folder.Name,
		Order = attribute(folder, "Order", "number", index),
		Points = cframes,
		Duration = math.max(attribute(folder, "Duration", "number", Config.ShotDuration), 0.1),
		Easing = attribute(folder, "Easing", "string", Config.ShotEasing),
		FovStart = fovStart,
		FovEnd = math.clamp(attribute(folder, "FovEnd", "number", fovStart), 1, 120),
		Transition = if transition == "Fade" then "Fade" else "Cut",
		FadeTime = math.max(attribute(folder, "FadeTime", "number", Config.FadeTime), 0),
		Skip = attribute(folder, "Skip", "boolean", false),
		Cues = (function()
			local cues: { Cue } = {}
			for name, value in folder:GetAttributes() do
				if string.sub(name, 1, 3) == "Cue" and typeof(value) == "string" then
					local cue = parseCue(value)
					if cue and cue.Action == "Spider" then
						-- The spider goes to a mark: a non-numbered part in this shot.
						local mark = folder:FindFirstChild(cue.Target)
						if mark and mark:IsA("BasePart") then
							cue.Mark = shift * mark.CFrame
						else
							warn(string.format("[Trailer] %s.%s: no mark part named %q", folder.Name, name, cue.Target))
							cue = nil
						end
					end
					if cue then
						table.insert(cues, cue)
					else
						warn(string.format("[Trailer] %s.%s: can't read cue %q", folder.Name, name, value))
					end
				end
			end
			table.sort(cues, function(a, b)
				return a.At < b.At
			end)
			return cues
		end)(),
	}
end

-- Read every shot in every trailer folder and publish them.
function TrailerService:Refresh()
	self._dirty = false
	local shots: { Shot } = {}
	for root in self._roots do
		local folders = root:GetChildren()
		table.sort(folders, function(a, b)
			return a.Name < b.Name
		end)
		for i, folder in folders do
			local shot = readShot(folder, i)
			if shot then
				table.insert(shots, shot)
			end
		end
	end
	table.sort(shots, function(a, b)
		if a.Order ~= b.Order then
			return a.Order < b.Order
		end
		return a.Name < b.Name
	end)
	self.Client.Shots:Set(shots)
end

-- Re-read on the next frame (many edits in one frame read once).
function TrailerService:_markDirty()
	if self._dirty then
		return
	end
	self._dirty = true
	self._trove:AddPromise(Promise.defer(function(resolve)
		if self._dirty then
			self:Refresh()
		end
		resolve()
	end))
end

local function hidePoint(part: Instance)
	if part:IsA("BasePart") then
		part.Transparency = 1
		part.CanCollide = false
		part.CanQuery = false
		part.CanTouch = false
		part.CastShadow = false
		part.Anchored = true
		for _, d in part:GetDescendants() do
			if d:IsA("Decal") or d:IsA("Texture") then
				d.Transparency = 1
			end
		end
	end
end

function TrailerService:_onRoot(root: Instance)
	if self._roots[root] then
		return
	end
	local trove = Trove.new()
	self._roots[root] = trove
	for _, d in root:GetDescendants() do
		hidePoint(d)
	end
	trove:Connect(root.DescendantAdded, function(d)
		hidePoint(d)
		self:_markDirty()
	end)
	trove:Connect(root.DescendantRemoving, function()
		self:_markDirty()
	end)
	local function watch(folder: Instance)
		trove:Connect(folder.AttributeChanged, function()
			self:_markDirty()
		end)
	end
	for _, folder in root:GetChildren() do
		watch(folder)
	end
	trove:Connect(root.ChildAdded, watch)
	self:_markDirty()
end

function TrailerService:_offRoot(root: Instance)
	local trove = self._roots[root]
	if trove then
		self._roots[root] = nil
		trove:Destroy()
		self:_markDirty()
	end
end

-- Run one cue (Door / Lights / AllLights / AllDoors / Spider / Lightning).
function TrailerService:RunCue(cue: Cue)
	local ok, err = pcall(function()
		if cue.Action == "Spider" then
			if cue.Mark then
				Knit.GetService("SpiderService"):PlaceForTrailer(cue.Mark)
			end
		elseif cue.Action == "Lightning" then
			Knit.GetService("StormService"):Strike(cue.Power, cue.Linger or Config.LightningLinger)
		elseif cue.Action == "Door" or cue.Action == "AllDoors" then
			local doors = Knit.GetService("DoorService")
			if cue.Action == "Door" then
				doors:SetOpen(cue.Target, cue.On)
			else
				local ids = {}
				for _, door in CollectionService:GetTagged(Tags.Door) do
					local id = door:GetAttribute("DoorId")
					if typeof(id) == "string" and not ids[id] then
						ids[id] = true
						doors:SetOpen(id, cue.On)
					end
				end
			end
		else
			local lights = Knit.GetService("LightSwitchService")
			if cue.Action == "Lights" then
				lights:SetRoom(cue.Target, cue.On)
			else
				for room in lights.Client.RoomLights:Get() do
					lights:SetRoom(room, cue.On)
				end
			end
		end
	end)
	if not ok then
		warn("[Trailer] cue failed: " .. cue.Text .. ": " .. tostring(err))
	end
end

-- Hold streaming around these points for this player (empty clears).
function TrailerService:_setFocus(player: Player, points: { Vector3 })
	local parts = self._focus[player]
	if not parts then
		parts = {}
		self._focus[player] = parts
	end
	for i = 1, MAX_FOCUS do
		local point = points[i]
		local part = parts[i]
		if point and not part then
			local new = Instance.new("Part")
			new.Name = "TrailerFocus"
			new.Anchored = true
			new.CanCollide = false
			new.CanQuery = false
			new.CanTouch = false
			new.Transparency = 1
			new.Size = Vector3.one
			new.Parent = workspace.Terrain
			player:AddReplicationFocus(new)
			parts[i] = new
			part = new
		end
		if point and part then
			part.Position = point
		elseif part then
			pcall(function()
				player:RemoveReplicationFocus(part)
			end)
			part:Destroy()
			parts[i] = nil
		end
	end
end

function TrailerService:_clearFocus(player: Player)
	self:_setFocus(player, {})
	self._focus[player] = nil
end

function TrailerService:KnitStart()
	local trove = self._trove
	if not active() then
		-- Switched off, or a live server: remove the shots so nothing shows.
		for _, root in CollectionService:GetTagged(Tags.Trailer) do
			root:Destroy()
		end
		trove:Connect(CollectionService:GetInstanceAddedSignal(Tags.Trailer), function(root)
			root:Destroy()
		end)
		return
	end
	trove:Connect(CollectionService:GetInstanceAddedSignal(Tags.Trailer), function(root)
		self:_onRoot(root)
	end)
	trove:Connect(CollectionService:GetInstanceRemovedSignal(Tags.Trailer), function(root)
		self:_offRoot(root)
	end)
	for _, root in CollectionService:GetTagged(Tags.Trailer) do
		self:_onRoot(root)
	end
	trove:Add(function()
		for _, t in self._roots do
			t:Destroy()
		end
		table.clear(self._roots)
	end)
	-- Anchored shots need the level: read again once it's built.
	trove:Connect(workspace:GetAttributeChangedSignal("LevelReady"), function()
		self:_markDirty()
	end)
	trove:Connect(self.Client.Command, function(player: Player, name: unknown, a: unknown, b: unknown)
		if not canTune(player) then
			return
		end
		if name == "Refresh" then
			self:Refresh()
		elseif name == "Cue" and typeof(a) == "string" and typeof(b) == "number" then
			for _, shot in self.Client.Shots:Get() do
				if shot.Name == a and shot.Cues[b] then
					self:RunCue(shot.Cues[b])
					return
				end
			end
		elseif name == "Focus" and typeof(a) == "table" then
			local points = {}
			for i = 1, MAX_FOCUS do
				local p = (a :: any)[i]
				-- (inside the world, and a number at all: p == p is false for NaN)
				if typeof(p) == "Vector3" and p == p and p.Magnitude < FOCUS_REACH then
					table.insert(points, p)
				end
			end
			self:_setFocus(player, points)
		end
	end)
	trove:Connect(game:GetService("Players").PlayerRemoving, function(player)
		self:_clearFocus(player)
	end)
	trove:Add(function()
		for player in self._focus do
			self:_clearFocus(player)
		end
	end)
end

return TrailerService
