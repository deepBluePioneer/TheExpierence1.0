--!strict
--[[
	Dressing: trim and paintings, with less detail than the viewer draws: a stretch
	of trim is the box round it, a frame two or three flat mouldings; none outdoors.

	  Dressing.Build(L, room)   room(name) -> the Model for a space's parts
	A painting is a Model "Painting" { Canvas, Frame..., } whose PrimaryPart, the
	canvas, looks into the room: the root of what players take down (Tags.Carryable;
	Simulation/Carry), with Title and Artist. The Model has ArtId, Set and Number (its
	place in layout.hung). An artwork that isn't on Roblox hangs as a blank canvas.
	Gives every hung painting its .name: the CarryId of its parts.
]]

local CollectionService = game:GetService("CollectionService")
local PhysicsService = game:GetService("PhysicsService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Frames = require(script.Parent.Parent.Frames)
local Materials = require(script.Parent.Materials)
local Pace = require(script.Parent.Parent.Pace)
local Solids = require(script.Parent.Solids)
local Tags = require(ReplicatedStorage.Source.Tags)

type Rooms = (string) -> Instance

local M = Enum.Material
local MADE: { [string]: Enum.Material } = {
	gilt = M.Metal,
	["aged silver"] = M.Metal,
	["carved walnut"] = M.Wood,
	["raw oak"] = M.Wood,
	["black lacquer"] = M.SmoothPlastic,
}
local CANVAS = Materials.Plain({ 0.8, 0.77, 0.7 }, M.Fabric)
local PLATE = Materials.Plain({ 0.72, 0.59, 0.31 }, M.Metal)
local BROAD = 0.5 -- studs: from this width on, a frame has two mouldings
local GROUP = "Carryable" -- its collision group: never with characters (CarryService)
local TITLE = 50 -- bytes: an attribute's most under Server authority, where a longer one is an error
local THICK = 0.05 -- of what lies on the floor

local Dressing = {}

local function trim(L: any, room: Rooms)
	local corridor: { [string]: boolean }, tops: { [string]: number } = {}, {}
	for _, space in L.spaces do
		corridor[space.name], tops[space.name] = space.kind == "Corridor", space.top
	end
	for n, piece in L.trim do
		if n % 200 == 0 then
			Pace.Rest()
		end
		if not piece.room then
			continue -- outdoors, where nobody comes
		end
		if piece.part == "cornice" and corridor[piece.room] and piece.by[2] > 0 then
			-- A corridor's has one step, not two: the lower one goes.
			local top = tops[piece.room]
			if piece.base[1][2] + piece.by[2] < top - 0.01 then
				continue
			end
		end
		local parent = room(piece.room)
		local tone, base = piece.tone, piece.base
		local look = if type(tone) == "string" then Materials.Plain(tone) else Materials.Of(tone[1], tone[2])
		if not piece.by and #base > 4 then -- a round one
			local x, z, r = 0, 0, 0
			for _, p in base do
				x += p[1] / #base
				z += p[3] / #base
			end
			for _, p in base do
				r = math.max(r, math.sqrt((p[1] - x) ^ 2 + (p[3] - z) ^ 2))
			end
			Solids.Ghost(Solids.Post(parent, piece.part, x, z, base[1][2] - THICK, base[1][2], r, look))
		elseif #base == 3 and not piece.by then
			local function at(p: { number }): Vector3
				return Vector3.new(p[1], p[2], p[3])
			end
			local holder = Instance.new("Model")
			holder.Name = piece.part
			Solids.Triangle(holder, piece.part, at(base[1]), at(base[2]), at(base[3]), THICK, -Vector3.yAxis, look)
			for _, p in holder:GetChildren() do
				Solids.Ghost(p)
				p.Parent = parent
			end
			holder:Destroy()
		else
			local p = Solids.Shape(parent, piece.part, base, piece.by, look)
			if p then
				Solids.Ghost(p)
			end
		end
	end
end

-- As much of a text as its label has room for, in whole letters.
local function short(text: string): string
	return if #text > TITLE then text:sub(1, utf8.offset(text, 0, TITLE + 1) - 1) else text
end

-- One piece to lift: welded to its root, and on the wall until then.
local function carryable(model: Model, root: BasePart, id: string, size: number)
	for _, p in model:GetDescendants() do
		if p:IsA("BasePart") then
			p.CollisionGroup = GROUP
			p:SetAttribute("CarryId", id)
			if p ~= root then
				local weld = Instance.new("WeldConstraint")
				weld.Part0 = root
				weld.Part1 = p
				weld.Parent = p
			end
		end
	end
	root:SetAttribute("CarrySize", math.floor(size * 10 + 0.5) / 10)
	root:SetAttribute("CarryCenter", Vector3.zero)
	root:SetAttribute("CarriedBy", 0)
	root:SetAttribute("Lifted", false)
	CollectionService:AddTag(root, Tags.Carryable)
end

local function painting(parent: Instance, hung: any, number: number)
	local model = Instance.new("Model")
	model.Name = "Painting"
	local art, design = hung.art, hung.frame
	model:SetAttribute("Number", number)
	model:SetAttribute("ArtId", art.id)
	model:SetAttribute("Set", art.set)
	local wide, high = hung.a1 - hung.a0, hung.y1 - hung.y0
	local along = (hung.a0 + hung.a1) / 2
	local n = Vector3.new(hung.n[1], 0, hung.n[2])
	-- On the wall, behind its middle, looking into the room.
	local back = CFrame.lookAlong(
		Vector3.new(hung.o[1] + hung.u[1] * along, (hung.y0 + hung.y1) / 2, hung.o[2] + hung.u[2] * along),
		n
	)
	local material = MADE[design.family] or M.SmoothPlastic
	-- The outer mouldings are four bars each; the innermost, or the liner, a board the canvas lies on.
	local rings = Frames.Rings(hung, if hung.rail >= BROAD then 2 else 1)
	local inner = if #rings > 1 then rings[#rings] else nil
	local off = if inner then inner.out + 0.02 else Frames.Off
	local canvas = Solids.Box(
		model,
		"Canvas",
		back * CFrame.new(0, 0, -off / 2),
		Vector3.new(wide - hung.bar * 2 + 0.04, high - hung.bar * 2 + 0.04, off),
		CANVAS
	)
	if art.picture and art.picture > 0 then
		local decal = Instance.new("Decal")
		decal.Face = Enum.NormalId.Front
		decal.Texture = `rbxassetid://{string.format("%d", art.picture)}`
		decal.Parent = canvas
	end
	for _, ring in rings do
		local w, h, bar = wide - ring.from * 2, high - ring.from * 2, ring.to - ring.from
		local look = Materials.Plain(ring.color, if ring.from >= hung.rail - 0.001 then M.Fabric else material)
		local function side(x: number, y: number, across: number, up: number)
			Solids.Box(model, "Frame", back * CFrame.new(x, y, -ring.out / 2), Vector3.new(across, up, ring.out), look)
		end
		if ring == inner then
			side(0, 0, w, h)
			continue
		end
		side(0, (h - bar) / 2, w, bar)
		side(0, (bar - h) / 2, w, bar)
		side((w - bar) / 2, 0, bar, h - bar * 2)
		side((bar - w) / 2, 0, bar, h - bar * 2)
	end
	local rail, face = hung.rail, design.deep * 1.04 + 0.03
	if design.crest then
		local tall = rail * (0.95 + Frames.Crest)
		Solids.Box(
			model,
			"Crest",
			back * CFrame.new(0, high / 2 + rail * Frames.Crest - tall / 2, -face / 2),
			Vector3.new(rail * (if design.crest == "keystone" then 1.5 else 2.4), tall, face),
			Materials.Plain(rings[1].color, material)
		)
	end
	if design.plate then
		Solids.Box(
			model,
			"NamePlate",
			back * CFrame.new(0, rail / 2 - high / 2, -face / 2),
			Vector3.new(math.min(1.6, wide * 0.3), math.max(0.1, rail * 0.56), face),
			PLATE
		)
	end
	model.PrimaryPart = canvas
	canvas:SetAttribute("Title", short(art.title))
	canvas:SetAttribute("Artist", short(art.artist))
	carryable(model, canvas, hung.name, math.max(wide, high))
	model.Parent = parent
end

function Dressing.Build(L: any, room: Rooms)
	trim(L, room)
	if not PhysicsService:IsCollisionGroupRegistered(GROUP) then
		PhysicsService:RegisterCollisionGroup(GROUP)
	end
	for n, hung in L.hung do
		hung.name = `Art{L.seed}_{n}`
		painting(room(hung.room), hung, n)
		if n % 40 == 0 then
			Pace.Rest()
		end
	end
end

return Dressing
