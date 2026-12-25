--!strict
--[[
	Fittings: all that stands, hangs or is let into the rooms: windows, lamps,
	spotlights, speakers, signs, aircraft, props and eggs. Props and aircraft are
	placeholder blocks, to be swapped for models: each has the attributes Kind and
	Role, and its front to its LookVector.

	  Fittings.Build(L, room)   room(name) -> the Model for a space's parts
]]

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Crafts = require(script.Parent.Parent.Crafts)
local EggConfig = require(ReplicatedStorage.Source.Shared.EggConfig)
local EggModel = require(ReplicatedStorage.Source.Shared.EggModel)
local Fixtures = require(script.Parent.Parent.Fixtures)
local Materials = require(script.Parent.Materials)
local Pace = require(script.Parent.Parent.Pace)
local PropKinds = require(script.Parent.Parent.PropKinds)
local Shell = require(script.Parent.Shell)
local Sizes = require(script.Parent.Parent.Sizes)
local Solids = require(script.Parent.Solids)
local Tags = require(ReplicatedStorage.Source.Tags)
local HANGING: string = (Tags :: any).Hanging or "Hanging" -- (Studio's command bar keeps an older Tags loaded)
local EGG: string = (Tags :: any).Egg or "Egg"
local EGG_ZONE: string = (Tags :: any).EggZone or "EggZone"
local Weather = require(script.Parent.Weather)

type Rooms = (string) -> Instance

local METAL = Enum.Material.Metal
local IRON = Materials.Plain({ 0.15, 0.14, 0.13 }, METAL)
local ROD = Materials.Plain({ 0.3, 0.34, 0.38 }, METAL)
local CAN = Materials.Plain({ 0.2, 0.19, 0.18 }, METAL)
local BRASS = Materials.Plain("#8f7440", METAL)
local BOARD = Materials.Plain("#20282a")
local SILL = Materials.Of("MarbleFloor", "#bfb8ab")
local FARTHEST = 60 -- studs: the most a Roblox light can reach

-- Its bed of sound and its reverb: a room that has its own, any other room, a corridor.
local BEDS: { [string]: { string } } = {
	Lobby = { "Ambience.Lobby", "Room" },
	GreatHall = { "Ambience.GreatHall", "Hall" },
	Atrium = { "Ambience.Atrium", "Hall" },
	HallOfFossils = { "Ambience.Fossils", "Hall" },
	ArmsArmour = { "Ambience.ArmsArmour", "Hall" },
	EastAsianGallery = { "Ambience.EastAsian", "Room" },
	EgyptianHall = { "Ambience.Egypt", "Hall" },
	FlightHall = { "Ambience.Flight", "Hall" },
	Greenhouse = { "Ambience.Greenhouse", "Room" },
	HallOfLegends = { "Ambience.Legends", "Room" },
	AssyrianRooms = { "Ambience.Assyrian", "Hall" },
	GreekRooms = { "Ambience.Greek", "Hall" },
	LoadingDock = { "Ambience.Warehouse", "Warehouse" },
	StorageVault = { "Ambience.Warehouse", "Warehouse" },
}
local ANY_BED, CORRIDOR_BED = { "Ambience.Lobby", "Room" }, { "Ambience.Corridor", "Corridor" }
-- One track to a speaker, so that music never plays twice, out of step. The other speakers are silent.
local MUSIC: { [string]: { string } } = {
	GreatHall = { "Music.GreatHall" },
	Lobby = { "Music.Lobby" },
	Atrium = { "Music.Atrium" },
	ArmsArmour = { "Music.ArmsArmour" },
	EastAsianGallery = { "Music.EastAsian" },
	EgyptianHall = { "Music.Egypt" },
	FlightHall = { "Music.FlightJazz", "Music.Space" },
}

local Fittings = {}

local function group(parent: Instance, name: string): Model
	local model = Instance.new("Model")
	model.Name = name
	model.Parent = parent
	return model
end

local function windows(L: any, room: Rooms)
	local W, half = Sizes.Window.width, Sizes.Window.width / 2
	for _, w in L.windows do
		local model = group(room(w.room), "Window")
		local high = w.high - w.low
		local middle = Vector3.new(w.x, (w.low + w.high) / 2, w.z)
		local into = Vector3.new(w.n[1], 0, w.n[2])
		local facing = CFrame.lookAlong(middle, into)
		local glass = Solids.Box(model, "WindowGlass", facing, Vector3.new(W, high, 0.15), Shell.Glass)
		glass.CastShadow = false
		glass.Reflectance = 0.08
		local function bar(x: number, y: number, wide: number, tall: number, deep: number)
			local p =
				Solids.Box(model, "WindowFrame", facing * CFrame.new(x, y, 0), Vector3.new(wide, tall, deep), IRON)
			p.CanQuery = false
		end
		local rail = 0.35
		bar(0, (high - rail) / 2, W, rail, 0.6)
		bar(0, (rail - high) / 2, W, rail, 0.6)
		bar((W - rail) / 2, 0, rail, high - rail * 2, 0.6)
		bar((rail - W) / 2, 0, rail, high - rail * 2, 0.6)
		bar(0, 0, 0.2, high - rail * 2, 0.32)
		bar(0, high / 6, W - rail * 2, 0.2, 0.3)
		bar(0, -high / 6, W - rail * 2, 0.2, 0.3)
		local sill = Solids.Box(
			model,
			"WindowSill",
			facing * CFrame.new(0, -high / 2 - 0.19, -0.85),
			Vector3.new(W + 1, 0.38, 0.7),
			SILL
		)
		sill.CanQuery = false
		Weather.At(model, w.room, "Window", glass, facing * CFrame.new(0, high * 0.15, half * 2), w.label.rain)
	end
	-- Glass in the roofs.
	for _, g in L.glass do
		if not g.tag or g.type == "WindowGlass" or g.area < 60 then
			continue
		end
		local model = group(room(g.room), "Skylight")
		local at = Vector3.new(g.at[1], g.at[2], g.at[3])
		local across = math.max(4, g.size[1])
		if g.kind == "Roof" then
			local top = at.Y
			for _, pane in g.panes do
				for _, p in pane do
					top = math.max(top, p[2])
				end
			end
			local down = CFrame.lookAlong(Vector3.new(at.X, top + 12, at.Z), -Vector3.yAxis, Vector3.zAxis)
			local sky = Solids.Ghost(Solids.Box(model, "StormSky", down, Vector3.new(1, 1, 0.2), Weather.Hidden))
			Weather.At(model, g.room, "Roof", sky, down, g.rain)
			sky.Rain.WorldPosition = Vector3.new(at.X, top - 1, at.Z)
		else
			local facing = CFrame.lookAlong(at, -Vector3.new(g.out[1], g.out[2], g.out[3]))
			local pane =
				Solids.Ghost(Solids.Box(model, "StormWall", facing, Vector3.new(across, 0.2, 0.2), Weather.Hidden))
			Weather.At(model, g.room, "Window", pane, facing * CFrame.new(0, 0, 6), g.rain)
		end
	end
end

-- What glows, as Shared/FixtureGlow reads it.
local function glow(p: BasePart, color: Color3)
	p.Color = color
	p.Material = Enum.Material.Neon
	p:SetAttribute("Glow", true)
	p:SetAttribute("GlowColor", color)
	p:SetAttribute("OffColor", Color3.fromRGB(58, 56, 52))
	p:SetAttribute("OffMaterial", "SmoothPlastic")
end

-- The part a light is in: LightingController and LightSwitchController go by it.
local function holder(p: BasePart, light: any, of: any)
	p.Name = "LightHolder"
	light.Color = Color3.new(of.color[1], of.color[2], of.color[3])
	light.Brightness = of.brightness
	light.Range = math.min(FARTHEST, of.range)
	light.Shadows = true
	light:SetAttribute("WantsShadow", true) -- the client picks which few cast one
	light.Parent = p
	p:SetAttribute("Room", of.room)
	p:SetAttribute("FlickerStyle", "Steady") -- only flickers near the ball
	CollectionService:AddTag(p, Tags.LightFixture)
	CollectionService:AddTag(p, Tags.FlickerLight)
end

local function lamps(L: any, room: Rooms)
	for _, lamp in L.lights do
		local kind = Fixtures.Kinds[lamp.kind]
		local model = group(room(lamp.room), "Lamp")
		model:SetAttribute("Kind", lamp.kind)
		local lit = Color3.new(lamp.color[1], lamp.color[2], lamp.color[3]):Lerp(Color3.new(1, 1, 1), 0.35)
		local held = false
		for _, piece in kind.parts do
			local size, low, high, color = piece[1], lamp.y + piece[2], lamp.y + piece[3], piece[4]
			local look = if color then Materials.Plain(color, METAL) else Materials.Plain({ lit.R, lit.G, lit.B })
			local made: { BasePart } = {}
			if type(size) == "table" then
				local wide, deep = size[1], size[2]
				if lamp.turned then
					wide, deep = deep, wide
				end
				table.insert(
					made,
					Solids.Box(
						model,
						"Part",
						CFrame.new(lamp.x, (low + high) / 2, lamp.z),
						Vector3.new(wide, high - low, deep),
						look
					)
				)
			else
				local ring = if color then nil else piece[5] or kind.ring
				local many, out = if ring then ring[1] else 1, if ring then ring[2] else 0
				for k = 0, many - 1 do
					local turn = k * 2 * math.pi / many
					table.insert(
						made,
						Solids.Post(
							model,
							"Part",
							lamp.x + out * math.cos(turn),
							lamp.z + out * math.sin(turn),
							low,
							high,
							size,
							look
						)
					)
				end
			end
			for _, p in made do
				p.CastShadow = false -- or it would shade its own light
				p.CanCollide = lamp.tile ~= nil -- it stands on the floor
				p.CanQuery = p.CanCollide
				if not color then
					glow(p, lit)
					if not held then
						held = true
						holder(p, Instance.new("PointLight"), lamp)
					end
				end
			end
		end
		if lamp.roof and lamp.roof > lamp.y + 0.4 then
			Solids.Ghost(
				Solids.Box(
					model,
					"Rod",
					CFrame.new(lamp.x, (lamp.y + 0.3 + lamp.roof) / 2, lamp.z),
					Vector3.new(0.16, lamp.roof - lamp.y - 0.3, 0.16),
					ROD
				)
			)
		end
	end
end

local function spots(L: any, room: Rooms)
	for _, s in L.spots do
		local model = group(room(s.room), if s.flood then "Floodlight" else "Spotlight")
		local at, aim = Vector3.new(s.x, s.y, s.z), Vector3.new(s.aim[1], s.aim[2], s.aim[3])
		local big = if s.flood then 2 else 1
		local up = if math.abs(aim.Y) > 0.99 then Vector3.xAxis else Vector3.yAxis
		local look = CFrame.lookAlong(at, aim, up)
		local can = Solids.Ghost(
			Solids.Box(
				model,
				"Can",
				look * CFrame.new(0, 0, 0.55) * CFrame.Angles(0, math.pi / 2, 0),
				Vector3.new(1.1, 0.8 * big, 0.8 * big),
				CAN
			)
		)
		can.Shape = Enum.PartType.Cylinder
		local color = Color3.new(s.color[1], s.color[2], s.color[3])
		local lens = Solids.Ghost(
			Solids.Box(model, "Lens", look * CFrame.new(0, 0, -0.03), Vector3.new(0.5 * big, 0.5 * big, 0.06), CAN)
		)
		glow(lens, color:Lerp(Color3.new(1, 1, 1), 0.5))
		local light = Instance.new("SpotLight")
		light.Face = Enum.NormalId.Front
		light.Angle = math.deg(math.acos(s.cone)) * 2
		holder(lens, light, s)
		if s.flood then
			Solids.Ghost(Solids.Post(model, "Foot", s.x, s.z, s.y - 1.1, s.y - 0.8, 1.1, CAN))
		end
		if s.roof and s.roof > s.y + 0.4 then
			Solids.Ghost(
				Solids.Box(
					model,
					"Rod",
					CFrame.new(s.x, (s.y + 0.2 + s.roof) / 2, s.z),
					Vector3.new(0.12, s.roof - s.y - 0.2, 0.12),
					ROD
				)
			)
		end
		if s.wall then
			Solids.Ghost(Solids.Wall(model, "Arm", { s.x, s.z }, s.wall, s.y + 0.25, s.y + 0.4, 0.08, ROD))
		end
	end
end

local function speakers(L: any, room: Rooms)
	local dark, grille =
		Materials.Plain({ 0.15, 0.15, 0.17 }, METAL), Materials.Plain({ 0.32, 0.32, 0.35 }, Enum.Material.DiamondPlate)
	local placed: { [string]: number } = {}
	for _, s in L.speakers do
		local model = group(room(s.room), s.name)
		local can = Solids.Ghost(Solids.Post(model, "Speaker", s.x, s.z, s.y - 0.5, s.y, Sizes.Speaker.wide, dark))
		Solids.Ghost(
			Solids.Post(
				model,
				"Grille",
				s.x,
				s.z,
				s.y - Sizes.Speaker.thick,
				s.y - 0.5,
				Sizes.Speaker.wide * 0.85,
				grille
			)
		)
		if s.roof > s.y + 0.1 then
			Solids.Ghost(
				Solids.Box(
					model,
					"Rod",
					CFrame.new(s.x, (s.y + s.roof) / 2, s.z),
					Vector3.new(0.2, s.roof - s.y, 0.2),
					ROD
				)
			)
		end
		local emitter = Instance.new("Attachment")
		emitter.Name = "Emitter"
		emitter.Parent = can
		emitter.WorldPosition = Vector3.new(s.at[1], s.at[2], s.at[3])
		can:SetAttribute("Room", s.room)
		placed[s.room] = (placed[s.room] or 0) + 1
		local track = MUSIC[s.room] and MUSIC[s.room][placed[s.room]]
		if track then
			can:SetAttribute("SoundKey", track)
			CollectionService:AddTag(can, Tags.Speaker)
		end
	end
end

local function signs(L: any, room: Rooms)
	local size = Sizes.Sign
	for _, s in L.signs do
		local model = group(room(s.sides[1].room), "Sign")
		local half = s.wide / 2
		local function on(a: number): { number }
			return { s.x + s.u[1] * a, s.z + s.u[2] * a }
		end
		Solids.Ghost(
			Solids.Wall(
				model,
				"Rim",
				on(-half - size.edge),
				on(half + size.edge),
				s.y0 - size.edge,
				s.y1 + size.edge,
				size.thick / 2,
				BRASS
			)
		)
		for _, a in { -half * 0.7, half * 0.7 } do
			if s.high > s.y1 + size.edge + 0.02 then
				Solids.Ghost(Solids.Wall(model, "Rod", on(a - 0.05), on(a + 0.05), s.y1 + size.edge, s.high, 0.05, ROD))
			end
		end
		local board =
			Solids.Ghost(Solids.Wall(model, "Board", on(-half), on(half), s.y0, s.y1, size.thick / 2 + 0.03, BOARD))
		for _, side in s.sides do
			local gui = Instance.new("SurfaceGui")
			gui.Face = if board.CFrame.LookVector:Dot(Vector3.new(side.n[1], 0, side.n[2])) > 0
				then Enum.NormalId.Front
				else Enum.NormalId.Back
			gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
			gui.PixelsPerStud = 40
			gui.LightInfluence = 0 -- it is lit
			gui.Brightness = 1.4
			for k, name in side.names do
				local label = Instance.new("TextLabel")
				label.BackgroundTransparency = 1
				label.AnchorPoint = Vector2.new(0, 0.5)
				label.Position = UDim2.new(0, 0, 0.5, ((k - 0.5) - #side.names / 2) * s.line * 40)
				label.Size = UDim2.new(1, 0, 0, s.line * 40)
				label.Text = name
				label.TextSize = s.line * 40 * 0.62
				label.TextColor3 = Color3.fromRGB(244, 236, 214)
				label.Font = Enum.Font.GothamMedium
				label.Parent = gui
			end
			gui.Parent = board
		end
	end
end

local function crafts(L: any, room: Rooms)
	local exhibit = PropKinds.Roles.exhibit
	local function lighter(by: number): Materials.Look
		return Materials.Plain({
			exhibit[1] + (1 - exhibit[1]) * by,
			exhibit[2] + (1 - exhibit[2]) * by,
			exhibit[3] + (1 - exhibit[3]) * by,
		})
	end
	local body, wing = lighter(0), lighter(0.25)
	local nose = Materials.Plain({ exhibit[1] * 0.45, exhibit[2] * 0.45, exhibit[3] * 0.45 })
	for _, c in L.crafts do
		local model = group(room(c.room), "Craft")
		model:SetAttribute("Kind", c.kind)
		model:SetAttribute("Role", "exhibit")
		CollectionService:AddTag(model, HANGING)
		local at = CFrame.new(c.x, c.y, c.z) * CFrame.Angles(0, -c.yaw, 0)
		for n, p in Crafts.Kinds[c.kind] do
			local look = if n == 2 and p[2] < 0 then nose elseif n == 1 then body else wing
			Solids.Box(
				model,
				"Block",
				at * CFrame.new(p[1], (p[5] + p[6]) / 2, p[2]),
				Vector3.new(p[3], p[6] - p[5], p[4]),
				look
			)
		end
		for _, w in c.wires do
			Solids.Ghost(
				Solids.Box(
					model,
					"Wire",
					CFrame.new(w[1], (w[3] + w[4]) / 2, w[2]),
					Vector3.new(0.1, w[4] - w[3], 0.1),
					ROD
				)
			)
		end
	end
end

-- A place to hide in a prop, `off` studs along it: its door in the middle, you stand behind it (Shared/HidingSpots).
local hidden = 0
local function hide(model: Model, front: CFrame, off: number, deep: number)
	hidden += 1
	local at = front * CFrame.new(off, 0, 0)
	local anchor = Solids.Ghost(
		Solids.Box(
			model,
			"HideAnchor",
			at * CFrame.new(0, 3, 0),
			Vector3.new(2, 5, math.max(1, deep - 0.6)),
			Weather.Hidden
		)
	)
	anchor:SetAttribute("HideId", `{model:GetAttribute("Kind")} {hidden}`)
	anchor:SetAttribute("HideType", "Cabinet")
	anchor:SetAttribute("Exit", at * CFrame.new(0, 3, -deep / 2 - 2.5))
	anchor:SetAttribute("Eye", at * CFrame.new(0, 5, -deep / 2 - 0.1))
	local prompt = Solids.Ghost(
		Solids.Box(model, "PromptLocation", at * CFrame.new(0, 4, -deep / 2 - 0.4), Vector3.one * 0.5, Weather.Hidden)
	)
	prompt:SetAttribute("ActionText", "Hide")
	CollectionService:AddTag(anchor, Tags.HidingSpot)
end

local function props(L: any, room: Rooms)
	hidden = 0
	for _, prop in L.examples do
		local kind = PropKinds.Named[prop.kind]
		local front = CFrame.lookAlong(Vector3.new(prop.x, prop.y, prop.z), Vector3.new(prop.face[1], 0, prop.face[2]))
		local many = if kind.role == "hide" then kind.tiles[1] else 1
		for k = 1, many do -- a row of stalls is so many places
			local model = group(room(prop.room), "Prop")
			model:SetAttribute("Kind", prop.kind)
			model:SetAttribute("Role", kind.role)
			for _, p in kind.parts do
				local wide = p[1] / many
				local off = (k - (many + 1) / 2) * wide
				local block = Solids.Box(
					model,
					"Block",
					front * CFrame.new(off, (p[3] + p[4]) / 2, 0),
					Vector3.new(wide, p[4] - p[3], p[2]),
					Materials.Plain(p[5])
				)
				model.PrimaryPart = model.PrimaryPart or block
			end
			if kind.role == "hide" then
				model.ModelStreamingMode = Enum.ModelStreamingMode.Atomic
				hide(model, front, (k - (many + 1) / 2) * kind.parts[1][1] / many, kind.parts[1][2])
			end
		end
	end
end

-- The Hatchery's eggs, shut: each a Model tagged Egg. EggService says which have someone near (attribute
-- Near) and every client opens those for itself (EggController). What a client moves only shows: the
-- Collider stops walkers and never moves, so the server and every client agree on what is solid.
local function eggs(L: any, room: Rooms)
	local rooms: { [string]: boolean } = {}
	for n, egg in L.eggs or {} do
		rooms[egg.room] = true
		local model = group(room(egg.room), "Egg")
		model:SetAttribute("At", Vector3.new(egg.x, egg.y, egg.z))
		model:SetAttribute("Size", egg.size)
		model:SetAttribute("Turn", egg.turn)
		model:SetAttribute("Lean", egg.lean)
		model:SetAttribute("LeanTo", egg.leanTo)
		model:SetAttribute("Own", egg.own)
		model:SetAttribute("Near", false)
		for _, p in EggModel.Parts(EggConfig, egg) do
			local part = Solids.Ghost(
				Solids.Box(
					model,
					p.Name,
					CFrame.fromMatrix(Vector3.new(p.At[1], p.At[2], p.At[3]), Vector3.new(p.Right[1], p.Right[2], p.Right[3]), Vector3.new(p.Up[1], p.Up[2], p.Up[3])),
					Vector3.new(p.Size[1], p.Size[2], p.Size[3]),
					Materials.Plain(p.Color)
				)
			)
			part.CastShadow = p.Name == "Body" or p.Name == "Foot"
			local round = Instance.new("SpecialMesh") -- an ellipsoid as big as the part
			round.MeshType = Enum.MeshType.Sphere
			round.Parent = part
		end
		-- The same block that stops a walker in the level viewer.
		local collider = Solids.Box(
			model,
			"Collider",
			CFrame.new(egg.x, egg.y + egg.high / 2, egg.z),
			Vector3.new(egg.solid * 2, egg.high, egg.solid * 2),
			Weather.Hidden
		)
		collider.Transparency = 1
		collider.CastShadow = false
		model.PrimaryPart = collider
		model.ModelStreamingMode = Enum.ModelStreamingMode.Atomic
		CollectionService:AddTag(model, EGG)
		if n % 20 == 0 then
			Pace.Rest()
		end
	end
	-- Where EggService looks for players: the room's box. It grows it by how far eggs feel.
	for _, space in L.spaces do
		if rooms[space.name] then
			local b, T = space.box, L.tile
			local zone = Solids.Ghost(
				Solids.Box(
					room(space.name),
					"EggZone",
					CFrame.new((b[1] + b[2]) / 2 * T, (space.floor + space.top) / 2, (b[3] + b[4]) / 2 * T),
					Vector3.new((b[2] - b[1]) * T, space.top - space.floor, (b[4] - b[3]) * T),
					Weather.Hidden
				)
			)
			zone:SetAttribute("Room", space.name)
			CollectionService:AddTag(zone, EGG_ZONE)
		end
	end
end

local function ambience(L: any, room: Rooms)
	local T = L.tile
	for _, space in L.spaces do
		local b = space.box
		local zone = Solids.Ghost(
			Solids.Box(
				room(space.name),
				"AmbienceZone",
				CFrame.new((b[1] + b[2]) / 2 * T, (space.floor + space.top) / 2, (b[3] + b[4]) / 2 * T),
				Vector3.new((b[2] - b[1]) * T - 2, space.top - space.floor, (b[4] - b[3]) * T - 2),
				Weather.Hidden
			)
		)
		local bed = BEDS[space.name] or if space.kind == "Corridor" then CORRIDOR_BED else ANY_BED
		zone:SetAttribute("Room", space.name)
		zone:SetAttribute("Bed", bed[1])
		zone:SetAttribute("Reverb", bed[2])
		CollectionService:AddTag(zone, Tags.AmbienceZone)
	end
end

function Fittings.Build(L: any, room: Rooms)
	for _, build in { windows, lamps, spots, speakers, signs, crafts, props, eggs, ambience } do
		build(L, room)
		Pace.Rest()
	end
end

return Fittings
