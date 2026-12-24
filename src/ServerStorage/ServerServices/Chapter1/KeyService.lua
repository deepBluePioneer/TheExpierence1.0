--!strict
--[[
	KeyService (server, Chapter 1): the colored keys.

	Each key with a Room in KeyConfig is hidden, a new place every night, in an
	alcove in the wall behind one of that room's paintings. Lifting the painting
	and moving it RevealDistance off its place reveals the key (its model's
	Revealed attribute: the prompt shows, KeyController makes it bob); taking it
	puts a Tool in that player's backpack. Used at one of its doors, from either
	side, it opens every door with that key and is spent.
	The tagged KeyNote in the room shows which painting to look behind.

	A generated museum has places of its own instead (Tags.KeyPlace: an alcove built
	behind one painting, see Museum/Locks): each key goes there, nothing tells where,
	and it opens every doorway of its room at once.

	While a key is in its alcove its painting (HidesKey) won't go back on the
	wall, whoever throws it (RestorationService).

	A key is never lost: if its holder dies or leaves it goes back to its alcove,
	or, if the painting has been restored over that by then (it can't be lifted
	again), onto the front desk by the note; without a desk, onto the floor below it.

	DoorService owns the doors; it tells us about presses on locked ones
	(LockedPressed) and we answer with Unlock.

	State machine (one per key; _transition is the only way in), replicated as
	Client.State, { [keyId] = { State, Holder, Opens } }:
	  Hidden  in its alcove
	  Desk    on the front desk (or the floor)
	  Held    Holder (UserId) has the Tool
	  Used    spent: its doors are open
	The KeyNote part gets KeyId, Image and Title (the painting's).

	Dev only (Studio / DebugConfig.AllowedUserIds): SetTuning, Command
	("Give", "Return", "Rehide", "Unlock", "Lock"), from the "Keys" section.
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerStorage = game:GetService("ServerStorage")
local Workspace = game:GetService("Workspace")

local Knit = require(ReplicatedStorage.Packages.Knit)
local Trove = require(ReplicatedStorage.Packages.Trove)
local Timer = require(ReplicatedStorage.Packages.timer)
local Promise = require(ReplicatedStorage.Packages.promise)

local Tags = require(ReplicatedStorage.Source.Tags)
local KeyConfig = require(ReplicatedStorage.Source.Shared.KeyConfig)
local LevelConfig = require(ReplicatedStorage.Source.Shared.LevelConfig)
local DebugConfig = require(ReplicatedStorage.Source.Shared.DebugConfig)
local PromptLocation = require(ReplicatedStorage.Source.Shared.PromptLocation)
local Alcove = require(ServerStorage.Source.Components.Alcove)
local KeyModel = require(ServerStorage.Source.Components.KeyModel)
local HoldGrip = require(ServerStorage.Source.Components.HoldGrip)

local REVEAL_STEP = 0.1 -- seconds between checks of whether its painting is out of the way
local TUNABLE = { PickupRange = true, RevealDistance = true, AlcoveSize = true, AlcoveDepth = true, AlcoveMaxHeight = true, LightBrightness = true, LightRange = true }

export type KeyState = "Hidden" | "Desk" | "Held" | "Used"
type Painting = { Root: BasePart, Canvas: BasePart, Title: string, Home: CFrame }
type Key = {
	Id: string,
	Def: KeyConfig.KeyDef,
	State: KeyState,
	Holder: number,
	Place: BasePart?, -- where the level says it is hidden
	Painting: Painting?,
	Alcove: Alcove.Alcove?,
	Trove: any, -- its hiding place
	Out: any, -- this state's things: the waiting key or the Tool, and their connections
	At: Vector3?, -- where it waits to be taken
	Prompt: ProximityPrompt?,
}

local KeyService = Knit.CreateService({
	Name = "KeyService",
	Client = {
		State = Knit.CreateProperty({}),
		Event = Knit.CreateSignal(), -- (kind, keyId, userId, where it happened?): "Taken" | "Returned" | "Desk" | "Floor" | "Opened" | "Need"
		SetTuning = Knit.CreateSignal(), -- dev: (key, value)
		Command = Knit.CreateSignal(), -- dev: (name)
	},
})

local function canTune(player: Player): boolean
	return RunService:IsStudio() or table.find(DebugConfig.AllowedUserIds, player.UserId) ~= nil
end

local function aliveRoot(player: Player): BasePart?
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	return if root and root:IsA("BasePart") and humanoid and humanoid.Health > 0 then root else nil
end

function KeyService:KnitInit()
	self.Tuning = table.clone(KeyConfig) :: { [string]: any }
	self._trove = Trove.new()
	self._keys = {} :: { [string]: Key }
	self._random = Random.new()
end

function KeyService:_publish()
	local state = {}
	for id, key in self._keys do
		state[id] = { State = key.State, Holder = key.Holder, Opens = key.Def.Opens }
	end
	self.Client.State:Set(state)
end

-- Leave the state a key is in (its model, Tool and connections go) and enter another.
function KeyService:_transition(key: Key, state: KeyState, holder: number?)
	key.Out:Clean()
	key.At, key.Prompt = nil, nil
	key.State = state
	key.Holder = holder or 0
	if key.Painting then
		key.Painting.Root:SetAttribute("HidesKey", if state == "Hidden" then true else nil)
	end
	self:_publish()
end

---------------------------------------------------------------------------
-- Where the key is
---------------------------------------------------------------------------
local function noteFor(id: string): BasePart?
	for _, note in CollectionService:GetTagged(Tags.KeyNote) do
		if note:IsA("BasePart") and note:GetAttribute("KeyId") == id then
			return note
		end
	end
	return nil
end

local function restored(painting: Painting?): boolean
	return painting ~= nil and painting.Root:GetAttribute("Web") == "Restored"
end

-- Stand the key somewhere to be taken. Returns a function that reveals or hides it.
function KeyService:_show(key: Key, at: CFrame): (boolean) -> ()
	local trove = key.Out
	local model = trove:Add(KeyModel.Display(key.Def))
	model:SetAttribute("KeyId", key.Id)
	model:SetAttribute("Revealed", false)
	model:PivotTo(at)
	local location = Instance.new("Part")
	location.Name = PromptLocation.Name
	location.Anchored = true
	location.CanCollide = false
	location.CanTouch = false
	location.CanQuery = false
	location.Transparency = 1
	location.Size = Vector3.one * 0.5
	location.CFrame = at * CFrame.new(0, 0, -1)
	location:SetAttribute("ActionText", "Take")
	location:SetAttribute("ObjectText", string.upper(string.sub(key.Def.Name, 1, 1)) .. string.sub(key.Def.Name, 2))
	location.Parent = model
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "KeyPrompt"
	prompt.ActionText = location:GetAttribute("ActionText") :: string
	prompt.ObjectText = location:GetAttribute("ObjectText") :: string
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = self.Tuning.PickupRange
	prompt.RequiresLineOfSight = false
	prompt.Exclusivity = Enum.ProximityPromptExclusivity.OnePerButton
	prompt.Enabled = false
	prompt.Parent = location
	trove:Connect(prompt.Triggered, function(player: Player)
		local root = aliveRoot(player)
		if root and prompt.Enabled and (root.Position - location.Position).Magnitude <= self.Tuning.PickupRange + 3 then
			self:_give(key, player)
		end
	end)
	model.Parent = Workspace
	CollectionService:AddTag(model, Tags.Key)
	key.At, key.Prompt = at.Position, prompt
	return function(revealed: boolean)
		if prompt.Enabled ~= revealed then
			prompt.Enabled = revealed
			model:SetAttribute("Revealed", revealed)
		end
	end
end

-- Back where it belongs: its alcove, or the desk if a restored painting covers that for good.
function KeyService:_putBack(key: Key): string
	local alcove, painting = key.Alcove, key.Painting
	if alcove and painting and not restored(painting) then
		self:_transition(key, "Hidden")
		local reveal = self:_show(key, alcove.Center * CFrame.new(0, 0.3, 0))
		local function check()
			local root = painting.Root
			local away = (root.Position - painting.Home.Position).Magnitude >= self.Tuning.RevealDistance
			reveal(away and root:GetAttribute("Lifted") == true)
		end
		check()
		local timer = key.Out:Add(Timer.new(REVEAL_STEP))
		key.Out:Connect(timer.Tick, check)
		timer:Start()
		return "Returned"
	end
	self:_transition(key, "Desk")
	local note, place = noteFor(key.Id), key.Place
	if place then
		-- (its place looks into the room, over the floor before the painting)
		local out = place.CFrame * CFrame.new(0, 0, -5)
		local params = RaycastParams.new()
		params.CollisionGroup = "Default"
		params.FilterDescendantsInstances = CollectionService:GetTagged(Tags.Carryable)
		local down = Workspace:Raycast(out.Position, -Vector3.yAxis * 12, params)
		self:_show(key, CFrame.new((if down then down.Position else out.Position) + Vector3.yAxis * 1.2) * out.Rotation)(true)
		return "Floor"
	elseif note then
		self:_show(key, note.CFrame * CFrame.new(-2.2, 0.2, 0))(true)
	else
		warn("[KeyService] nowhere to put the " .. key.Def.Name)
	end
	return "Desk"
end

-- Into a player's backpack (and hand, if it's free).
function KeyService:_give(key: Key, player: Player)
	if key.State ~= "Hidden" and key.State ~= "Desk" then
		return
	end
	local root = aliveRoot(player)
	local backpack = player:FindFirstChildOfClass("Backpack")
	local humanoid = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
	if not (root and backpack and humanoid) then
		return
	end
	local at = key.At -- where it was: its sound plays there
	self:_transition(key, "Held", player.UserId)
	local tool = key.Out:Add(KeyModel.Tool(key.Id, key.Def))
	HoldGrip.Fit(tool, player.Character :: Model)
	tool.Parent = backpack
	if (root:GetAttribute("CarryId") or "") == "" then
		humanoid:EquipTool(tool)
	end
	local function lost()
		if key.State == "Held" and key.Holder == player.UserId then
			self.Client.Event:FireAll(self:_putBack(key), key.Id, player.UserId)
		end
	end
	key.Out:Connect(humanoid.Died, lost)
	key.Out:Connect(player.CharacterRemoving, lost)
	key.Out:Connect(Players.PlayerRemoving, function(leaving: Player)
		if leaving == player then
			lost()
		end
	end)
	self.Client.Event:FireAll("Taken", key.Id, player.UserId, at)
end

---------------------------------------------------------------------------
-- Hiding it
---------------------------------------------------------------------------
function KeyService:_hide(key: Key)
	key.Out:Clean()
	key.Trove:Clean()
	key.Alcove = nil
	local last = key.Painting
	if last then
		last.Root:SetAttribute("HidesKey", nil) -- (_transition only knows the next one)
	end
	key.Painting = nil

	if key.Place then
		local painting = Knit.GetService("RestorationService"):Painting(key.Place:GetAttribute("Painting"))
		if painting then
			self:_hideAt(key, painting, Alcove.Built(key.Place))
		else
			warn(string.format("[KeyService] no painting before the %s", key.Def.Name))
			self:_putBack(key)
		end
		return
	end

	local options = {}
	for _, painting in Knit.GetService("RestorationService"):PaintingsIn(key.Def.Room) do
		local web = painting.Root:GetAttribute("Web")
		if web == "Webbed" and painting.Root:GetAttribute("Lifted") ~= true then
			local spot = Alcove.Spot(painting.Canvas, self.Tuning :: any)
			if spot then
				table.insert(options, { Painting = painting, Spot = spot })
			end
		end
	end
	if #options > 1 and last then
		for i, option in options do
			if option.Painting.Root == last.Root then
				table.remove(options, i) -- somewhere new
				break
			end
		end
	end
	if #options == 0 then
		warn(string.format("[KeyService] no painting in %s has room for an alcove", tostring(key.Def.Room)))
		self:_putBack(key)
		return
	end
	local chosen = options[self._random:NextInteger(1, #options)]
	local painting: Painting = chosen.Painting
	self:_hideAt(key, painting, Alcove.new(chosen.Spot, self.Tuning :: any))
	print(string.format("[KeyService] %s behind \"%s\" (%d places it could be)", key.Def.Name, painting.Title, #options))
end

function KeyService:_hideAt(key: Key, painting: Painting, alcove: Alcove.Alcove)
	key.Trove:Add(alcove)
	alcove:Light(self.Tuning.LightBrightness, self.Tuning.LightRange)
	key.Painting, key.Alcove = painting, alcove
	key.Trove:Connect(painting.Root:GetAttributeChangedSignal("Web"), function()
		if key.State == "Hidden" and restored(painting) then
			self.Client.Event:FireAll(self:_putBack(key), key.Id, 0)
		end
	end)
	self:_writeNote(key)
	self:_putBack(key)
end

-- The note on the desk: a photo of the painting.
function KeyService:_writeNote(key: Key)
	local note, painting = noteFor(key.Id), key.Painting
	local art = painting and painting.Canvas:FindFirstChildOfClass("Decal")
	if not (note and painting and art) then
		return
	end
	local shape = painting.Canvas.Size
	local scale = 1.9 / math.max(shape.X, shape.Y)
	local photo = note:FindFirstChild("Photo")
	if photo and photo:IsA("BasePart") then
		photo.Size = Vector3.new(shape.X * scale, shape.Y * scale, photo.Size.Z)
		local picture = photo:FindFirstChildOfClass("Decal") or Instance.new("Decal")
		picture.Face = Enum.NormalId.Front
		picture.Texture = art.Texture
		picture.Parent = photo
	end
	note:SetAttribute("Image", art.Texture)
	note:SetAttribute("Aspect", shape.X / shape.Y)
	note:SetAttribute("Title", painting.Title)
end

---------------------------------------------------------------------------
-- Using it
---------------------------------------------------------------------------
function KeyService:_useAt(player: Player, doorId: string, keyId: string, at: Vector3)
	local key = self._keys[keyId]
	if not (key and key.State == "Held" and key.Holder == player.UserId) then
		self.Client.Event:Fire(player, "Need", keyId, player.UserId, at)
		return
	end
	self:_spend(key, player.UserId, doorId, at)
end

function KeyService:_spend(key: Key, userId: number, doorId: string?, at: Vector3?)
	self:_transition(key, "Used")
	self._doors:UnlockKey(key.Id, if key.Place then nil else doorId)
	self.Client.Event:FireAll("Opened", key.Id, userId, at)
end

function KeyService:_command(player: Player, name: string)
	for _, key in self._keys do
		if name == "Give" and key.State ~= "Used" then
			if key.State == "Held" then
				self:_putBack(key)
			end
			self:_give(key, player)
		elseif name == "Return" and key.State == "Held" then
			self:_putBack(key)
		elseif name == "Rehide" then
			self:_hide(key)
		elseif name == "Unlock" and key.State ~= "Used" then
			self:_spend(key, player.UserId)
		elseif name == "Lock" then
			self._doors:LockKey(key.Id)
			self:_hide(key)
		end
	end
end

---------------------------------------------------------------------------
-- Which keys there are
---------------------------------------------------------------------------
function KeyService:_addKey(id: string, def: KeyConfig.KeyDef, place: BasePart?): Key
	local key: Key = {
		Id = id,
		Def = def,
		State = "Hidden",
		Holder = 0,
		Place = place,
		Painting = nil,
		Alcove = nil,
		Trove = self._trove:Extend(),
		Out = self._trove:Extend(),
	}
	self._keys[id] = key
	return key
end

function KeyService:_addPlace(place: Instance)
	local id = place:GetAttribute("KeyId") :: string
	local def = KeyConfig.Keys[id]
	if not (place:IsA("BasePart") and place:IsDescendantOf(Workspace) and def) then
		return
	end
	self:_removePlace(place)
	local own = table.clone(def) :: any
	own.Opens = place:GetAttribute("Opens") or def.Opens
	self:_hide(self:_addKey(id, own, place))
end

function KeyService:_removePlace(place: Instance)
	local id = place:GetAttribute("KeyId") :: string
	local key = self._keys[id]
	if key and key.Place == place then
		self._keys[id] = nil
		key.Out:Destroy()
		key.Trove:Destroy()
		self:_publish()
	end
end

function KeyService:KnitStart()
	local trove = self._trove
	self._doors = Knit.GetService("DoorService")

	trove:AddPromise(Knit.GetService("RestorationService"):OnIndexed():andThen(function()
		if LevelConfig.Builder == "Generated" then
			for _, place in CollectionService:GetTagged(Tags.KeyPlace) do
				self:_addPlace(place)
			end
			trove:Connect(CollectionService:GetInstanceAddedSignal(Tags.KeyPlace), function(place: Instance)
				-- (a rebuild in Studio: once its painting is known too)
				trove:AddPromise(Promise.delay(0.2):andThen(function()
					self:_addPlace(place)
				end))
			end)
			trove:Connect(CollectionService:GetInstanceRemovedSignal(Tags.KeyPlace), function(place: Instance)
				self:_removePlace(place)
			end)
			return
		end
		for id, def in KeyConfig.Keys do
			if def.Room then
				self:_hide(self:_addKey(id, def))
			end
		end
	end))
	trove:Connect(self._doors.LockedPressed, function(player: Player, doorId: string, keyId: string, at: Vector3)
		self:_useAt(player, doorId, keyId, at)
	end)

	trove:Connect(self.Client.Command, function(player: Player, name: unknown)
		if canTune(player) and typeof(name) == "string" then
			self:_command(player, name)
		end
	end)
	trove:Connect(self.Client.SetTuning, function(player: Player, name: unknown, value: unknown)
		if not canTune(player) or typeof(name) ~= "string" or not TUNABLE[name] then
			return
		end
		if typeof(value) ~= "number" or value ~= value or value < 0 or value > 100 then
			return
		end
		self.Tuning[name] = value
		for _, key in self._keys do
			if key.Alcove then
				key.Alcove:Light(self.Tuning.LightBrightness, self.Tuning.LightRange)
			end
			if key.Prompt then
				key.Prompt.MaxActivationDistance = self.Tuning.PickupRange
			end
		end
	end)
end

return KeyService
