--!strict
--[[
	Doors: what closes the museum's doorways: the locked rooms' leaves, with the
	alcoves their keys are in, and the lift with its own. DoorService,
	KeyService, GameFlowService and ElevatorController take it from there by tag.

	  Doors.Build(L, room)   room(name) -> the Model for a space's parts
	    Doorway   a marker in every opening (tagged Doorway): From, To, Opening
	    Leaves    four panels to a closed doorway, two to a side, which slide one
	              behind the other into the wall (tagged Door, one DoorId to a room);
	              a lock on it, and an unseen button on both sides, which unlocks it, and
	              from then on shuts and opens it
	    Alcove    the lining of the hole behind a key's painting, its lamp, and a
	              KeyPlace in the middle
	    Lift      zone, lever, floor display and the spawn, in the room "Elevator"
]]

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")

local GameFlowConfig = require(ReplicatedStorage.Source.Shared.GameFlowConfig)
local KeyConfig = require(ReplicatedStorage.Source.Shared.KeyConfig)
local KeyShape = require(ServerStorage.Source.Components.KeyShape)
local LeverModel = require(ServerStorage.Source.Components.LeverModel)
local Locks = require(script.Parent.Parent.Locks)
local Materials = require(script.Parent.Materials)
local PromptLocation = require(ReplicatedStorage.Source.Shared.PromptLocation)
local RoomName = require(ReplicatedStorage.Source.Shared.RoomName)
local Sizes = require(script.Parent.Parent.Sizes)
local Solids = require(script.Parent.Solids)
local Tags = require(ReplicatedStorage.Source.Tags)

type Rooms = (string) -> Instance

local KEY_PLACE: string = (Tags :: any).KeyPlace or "KeyPlace" -- (Studio's command bar keeps an older Tags loaded)
local METAL = Enum.Material.Metal
local LEAF, ALCOVE = Sizes.Leaf, Sizes.Alcove
local IRON, RAIL = Materials.Plain("#4a4d52", METAL), Materials.Plain("#34363a", METAL)
local PLATE = Materials.Plain("#26282b", METAL)
local STEEL = Materials.Plain("#8c9196", METAL)
local LINING = Materials.Plain("#5b4636", Enum.Material.Wood)
local UNSEEN = Materials.Plain("#ffffff")
local LOCK = 2.6 -- studs: the lock's plate, and how high over the floor its middle is
local HIGH = 4
local BUTTON = 0.9 -- studs from the door to its button
local LIGHT = { Brightness = 1.6, Range = 7 } -- an alcove's lamp (KeyConfig has the same, for the ones cut by Alcove)

local Doors = {}

local function unseen(parent: Instance, name: string, cframe: CFrame, size: Vector3): Part
	local p = Solids.Ghost(Solids.Box(parent, name, cframe, size, UNSEEN))
	p.Transparency = 1
	return p
end

-- A part that moves with a panel: only what an anchored part holds moves when that is moved.
local function hang(panel: BasePart, p: BasePart)
	Solids.Ghost(p)
	p.Anchored = false
	p.Massless = true
	local weld = Instance.new("WeldConstraint")
	weld.Part0 = panel
	weld.Part1 = p
	weld.Parent = p
end

-- The four panels in a doorway. Returns the Model and the panel its lock goes on.
local function leaves(parent: Instance, door: Locks.Door, id: string, band: Materials.Look?): (Model, BasePart)
	local model = Instance.new("Model")
	model.Name = "Leaves"
	model.ModelStreamingMode = Enum.ModelStreamingMode.Atomic
	local u = Vector3.new(door.u[1], 0, door.u[2])
	local middle = CFrame.fromMatrix(Vector3.new(door.x, door.y0, door.z), u, Vector3.yAxis)
	local wide, low, high = door.half / 2 - 0.02, 0.05, door.y1 - door.y0
	local first: BasePart? = nil
	for _, side in { -1, 1 } do
		for n = 1, 2 do -- the inner one, then the outer
			local thick = LEAF.thick - (if n == 1 then 0 else 0.12)
			local at = middle * CFrame.new(side * (n - 0.5) * door.half / 2, (low + high) / 2, 0)
			local panel = Solids.Box(
				model,
				"Panel",
				at,
				Vector3.new(wide + 0.02, high - low, thick),
				if band then IRON else STEEL
			)
			panel:SetAttribute("DoorId", id)
			panel:SetAttribute("Style", "Slide")
			panel:SetAttribute("SlideSign", side)
			panel:SetAttribute("Locked", true)
			panel:SetAttribute("DoorTravel", door.half - (n - 1) * door.half / 2)
			panel:SetAttribute("DoorTravelOverride", true)
			first = first or panel
			local bars: { { any } } = { { 0.3, 0.7, 0.06, RAIL }, { high - 0.9, 0.6, 0.06, RAIL } }
			if band then
				table.insert(bars, { HIGH - 0.45, 0.9, 0.08, band })
			end
			for _, bar in bars do
				hang(
					panel,
					Solids.Box(
						model,
						"Rail",
						at * CFrame.new(0, bar[1] + bar[2] / 2 - (low + high) / 2, 0),
						Vector3.new(wide, bar[2], thick + bar[3] * 2),
						bar[4]
					)
				)
			end
			CollectionService:AddTag(panel, Tags.Door)
		end
	end
	if door.high - door.y1 > 0.1 then
		Solids.Box(
			model,
			"Sheet",
			middle * CFrame.new(0, (door.y1 + 0.03 + door.high - 0.02) / 2 - door.y0, 0),
			Vector3.new(door.half * 2 - 0.04, door.high - door.y1 - 0.05, LEAF.sheet * 2),
			if band then IRON else STEEL
		)
	end
	model.Parent = parent
	return model, first :: BasePart
end

-- A locked doorway's lock: a plate with the key's shape on both sides. KeySign hides it once it's open.
local function lock(panel: BasePart, middle: CFrame, def: KeyConfig.KeyDef)
	local model = Instance.new("Model")
	model.Name = "Lock"
	hang(panel, Solids.Box(model, "Plate", middle, Vector3.new(LOCK, LOCK, LEAF.lock * 2), PLATE))
	local look = Materials.Plain("#" .. def.Color:ToHex(), Enum.Material.Neon)
	for _, piece in KeyShape.Pieces(def.Shape, 0.95, LEAF.lock * 2 + 0.08) do
		local p: any = Instance.new(piece.Class :: any)
		p.Name = "Badge"
		if piece.Round then
			p.Shape = Enum.PartType.Cylinder
		end
		p.Size, p.CFrame = piece.Size, middle * piece.CFrame
		p.Color, p.Material = look.color, look.material
		p.Parent = model
		hang(panel, p)
	end
	model.Parent = panel
end

-- The hole behind a key's painting: its lining, a lamp in its roof, and the key's place.
local function alcove(parent: Instance, key: Locks.Key, id: string, painting: string, opens: string)
	local model = Instance.new("Model")
	model.Name = "Alcove"
	local n = Vector3.new(key.n[1], 0, key.n[2])
	local tall, wide, shell = key.high - key.low, ALCOVE.half * 2, ALCOVE.shell
	local deep = ALCOVE.deep
	-- In the middle of the hole behind the wall, looking into the room.
	local at =
		CFrame.lookAlong(Vector3.new(key.wall[1], (key.low + key.high) / 2, key.wall[2]) - n * (0.5 + deep / 2), n)
	local function slab(name: string, x: number, y: number, z: number, size: Vector3): Part
		return Solids.Box(model, name, at * CFrame.new(x, y, z), size, LINING)
	end
	for _, way in { -1, 1 } do
		slab("Lining", 0, way * (tall + shell) / 2, 0, Vector3.new(wide + shell * 2, shell, deep))
		slab("Lining", way * (wide + shell) / 2, 0, 0, Vector3.new(shell, tall, deep))
	end
	slab("Lining", 0, 0, (deep + shell) / 2, Vector3.new(wide + shell * 2, tall + shell * 2, shell))
	local lamp = Solids.Ghost(
		Solids.Box(
			model,
			"AlcoveLamp",
			at * CFrame.new(0, tall / 2 - 0.03, 0),
			Vector3.new(0.5, 0.06, 0.3),
			Materials.Plain("#ffe2b4", Enum.Material.Neon)
		)
	)
	local light = Instance.new("PointLight")
	light.Color = lamp.Color
	light.Brightness, light.Range = LIGHT.Brightness, LIGHT.Range
	light.Shadows = false
	light.Parent = lamp
	local place = unseen(model, "KeyPlace", at, Vector3.one * 0.5)
	place:SetAttribute("KeyId", id)
	place:SetAttribute("Painting", painting)
	place:SetAttribute("Opens", opens)
	CollectionService:AddTag(place, KEY_PLACE)
	model.Parent = parent
end

local function lift(L: any, room: Rooms)
	local cab: any, opening = nil, 0
	for _, s in L.spaces do
		cab = if s.name == "Elevator" then s else cab
	end
	for k, o in L.openings do
		opening = if o.a == "Elevator" or o.b == "Elevator" then k else opening
	end
	if not cab or opening == 0 then
		return
	end
	local T, parent = L.tile, room("Elevator")
	local door = Locks.Doorway(L, opening)
	leaves(parent, door, GameFlowConfig.DoorId, nil)

	local middle = Vector3.new((cab.box[1] + cab.box[2]) / 2 * T, cab.floor, (cab.box[3] + cab.box[4]) / 2 * T)
	local wide, deep = (cab.box[2] - cab.box[1]) * T - 1, (cab.box[4] - cab.box[3]) * T - 1
	local front = Vector3.new(door.x, cab.floor, door.z)
	-- On the floor in the middle, looking at the door.
	local at = CFrame.lookAt(middle, front)
	local tall = cab.top - cab.floor
	local zone =
		unseen(parent, "ElevatorZone", CFrame.new(middle + Vector3.yAxis * tall / 2), Vector3.new(wide, tall, deep))
	zone.CanQuery = true -- ZoneRoot's queries need it
	CollectionService:AddTag(zone, Tags.Elevator)

	local back = (middle - front).Magnitude - 0.5 -- from the middle to the wall
	local lever = LeverModel.new()
	lever:PivotTo(at * CFrame.new(0, 0, back - 1.4))
	lever.Parent = parent

	local display = Solids.Ghost(
		Solids.Box(
			parent,
			"ElevatorDisplay",
			at * CFrame.new(0, door.high - cab.floor + 1.4, 0.15 - back) * CFrame.Angles(0, math.pi, 0),
			Vector3.new(3, 1.4, 0.2),
			Materials.Plain("#101114")
		)
	)
	display:SetAttribute("Face", "Front")
	CollectionService:AddTag(display, Tags.ElevatorDisplay)
	for _, d in parent:GetDescendants() do
		if d.Name == "LightHolder" then
			CollectionService:AddTag(d, Tags.ElevatorLight)
		end
	end

	local spawn = Instance.new("SpawnLocation")
	spawn.Name = "Spawn"
	spawn.Anchored = true
	spawn.Size = Vector3.new(4, 1, 4)
	spawn.CFrame = at * CFrame.new(0, 0.5, 0)
	spawn.Transparency = 1
	spawn.CanCollide, spawn.CanTouch, spawn.CanQuery = false, false, false
	spawn.CastShadow = false
	spawn.Neutral = true
	spawn.Duration = 0
	for _, child in spawn:GetChildren() do
		child:Destroy() -- the default decal
	end
	spawn.Parent = parent
end

function Doors.Build(L: any, room: Rooms)
	for k, o in L.openings do
		local door = Locks.Doorway(L, k)
		local marker = unseen(
			room(o.a),
			"DoorwayMarker",
			CFrame.fromMatrix(
				Vector3.new(door.x, (door.y0 + door.high) / 2, door.z),
				Vector3.new(door.u[1], 0, door.u[2]),
				Vector3.yAxis
			),
			Vector3.new(door.half * 2, door.high - door.y0, 1)
		)
		marker:SetAttribute("From", o.a)
		marker:SetAttribute("To", o.b)
		marker:SetAttribute("Opening", k) -- its number in L.openings (HatchlingService: which are shut)
		CollectionService:AddTag(marker, Tags.Doorway)
	end
	for _, locked in L.locks do
		local id = locked.name:sub(1, 1):upper() .. locked.name:sub(2) -- KeyConfig's
		local def = KeyConfig.Keys[id]
		local band = Materials.Plain("#" .. def.Color:Lerp(Color3.new(), 0.25):ToHex(), METAL)
		local opens = RoomName(locked.room)
		for _, door in locked.doors do
			local model, panel = leaves(room(locked.room), door, "Lock" .. id, band)
			panel:SetAttribute("KeyId", id)
			local middle = CFrame.fromMatrix(
				Vector3.new(door.x, door.y0 + HIGH, door.z),
				Vector3.new(door.u[1], 0, door.u[2]),
				Vector3.yAxis
			)
			lock(panel, middle, def)
			for _, way in { -1, 1 } do
				local button = unseen(model, "Button", middle * CFrame.new(0, 0, way * BUTTON), Vector3.one * 0.5)
				button:SetAttribute("DoorId", "Lock" .. id)
				button:SetAttribute("KeyId", id)
				button:SetAttribute("Label", opens)
				local place = unseen(button, PromptLocation.Name, button.CFrame, button.Size)
				place:SetAttribute("ActionText", "Unlock")
				place:SetAttribute("ObjectText", opens)
				CollectionService:AddTag(button, Tags.DoorButton)
			end
		end
		alcove(room(locked.key.room), locked.key, id, L.hung[locked.key.hung + 1].name, opens)
	end
	lift(L, room)
end

return Doors
